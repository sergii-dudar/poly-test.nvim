# poly-test.nvim — architecture (developer notes)

## Overview

A test run has three parts:

1. **Run layer** (`lua/poly-test/run.lua`): the language of the buffer builds the test command, Overseer runs it
   as a task (or nvim-dap launches a debug run directly).
2. **Report core** (`lua/poly-test/report/`): parses the report files of the run into a flat
   `container_id#member` map, and shows it as gutter signs + EOL virtual text and error diagnostics in the test
   source buffers, as a Trouble list (`poly_test_<language>`), in a sidebar **tree view**, and in a scratch split
   with stdout / stderr / stacktrace of one test.
3. **Language modules** (`lua/poly-test/lang/<id>/`): one table per language with a report side (parse the
   report, find the test positions) and a run side (build the command, guards, debug).

The core and the run layer know nothing about a language. A language is found by filetype through
`lua/poly-test/lang.lua` and loaded the first time a buffer of that filetype needs it.

**Entry points**: the keys and `:PolyTest` (`lua/poly-test/init.lua`) call `run.run()` or the report actions of the
language of the current buffer. The Overseer component `poly_test.report`
(`lua/overseer/component/poly_test/report.lua`) calls `report.process()` when a test task completes.

---

## File Structure

```
lua/poly-test/
├── init.lua            — setup(), keys, :PolyTest, the public actions
├── config.lua          — options (defaults, merge, lang(id))
├── types.lua           — ---@class annotations (Language, Context, TestCmd, TestResult, Snapshot, ...)
├── test-type.lua       — the test type enum
├── lang.lua            — built-in languages (BUILTIN), filetype -> language, register()
├── run.lua             — run layer: run, task_spec, run_last, toggle_debug, stop, open_output
├── async.lua           — nio wrappers of the pickers (select, input, multi_select)
├── state.lua           — persistent state (stdpath("state")/poly-test.nvim.json)
├── health.lua          — :checkhealth poly-test
├── report/
│   ├── init.lua        — core: process/clear/cancel, signs + diagnostics, output split, snapshot
│   ├── view.lua        — tree view (neotest-style layout), keymaps, running marks
│   └── format.lua      — shared duration formatter (`time(seconds)`) for notifications + view
└── lang/<id>/
    ├── init.lua        — the language table: report.lua + the run fields of the tool module
    ├── report.lua      — report side (the former LangAdapter)
    ├── <tool>.lua      — command builder (junit, cargo, go-test, pytest, bashunit, busted, jest, dotnet)
    └── <parser>.lua    — report parser (junit-xml, nextest-xml, json-parser, jest-json, trx-xml)

lua/overseer/component/poly_test/report.lua      — report component of every test task
lua/overseer/component/poly_test/dap_attach.lua  — DAP console + output-driven debug attach (Java, C#)
lua/trouble/sources/poly_test.lua                — Trouble modes poly_test_<id>
```

The XML parser of the XML-based languages is `reef.xml` (reef.nvim).

---

## Core Types (`lua/poly-test/types.lua`)

```lua
---@class poly_test.TestResult
---@field status "passed"|"failed"|"skipped"
---@field errors? { message: string, line: number|nil }[]
---@field time? number
---@field invocations poly_test.Invocation[]      -- one per XML testcase (parameterized runs)

---@class poly_test.LangAdapter
---@field parse_results       fun(dirs: string[]): table<string, TestResult>
---@field id_to_file          fun(container_id: string, report_dir: string): string|nil
---@field find_test_positions fun(file: string, opts?: FindOpts): table<string, number>, number|nil, table<string, number>|nil
---                          -- member -> line, container line, optional "<container display>#<member>" -> line
---@field extract_error_line  fun(container_id: string, stacktrace: string): number|nil
---@field get_test_report_dir fun(): string|string[]
---@field id_to_display       fun(id: string): { container: string, member: string, group?: string }
---@field group_separator     string    -- "." for java, "::" for rust
---@field diagnostic_source   string    -- vim.diagnostic `source`
---@field trouble_source?     string    -- Trouble mode, e.g. "poly_test_java"
---@field display_name?       string    -- tree-view header label ("JUnit")
---@field clear_cache?        fun()
---@field clear_reports?      fun(dirs: string[])   -- delete the previous run's report files (pre-start)

---@class poly_test.Snapshot   -- what the tree view consumes
---@field results table<string, TestResult>          -- accumulated, keyed "container#member"
---@field qualified_positions? table<string, table<string, number>>  -- file -> "<container>#<member>" -> line
---@field positions table<string, table<string, number>>  -- file -> member key -> 0-based line
---@field container_files table<string, string>      -- container_id -> abs file path
---@field filetype string|nil
```

Result ids are `fully.qualified.ClassName#methodName`. Parameterized invocations
(`method(int)[1]`, `[2]`, …) are merged into one result with several `invocations`; the
result is `failed` if any invocation failed. Nested classes keep the `$`:
`com.foo.OuterTest$Inner#method` — a **container** is a class, not a file.

---

## Core (`lua/poly-test/report/init.lua`)

### State (module-level locals)

| Variable | Purpose |
|---|---|
| `process_generation` | Monotonic counter; an in-flight `process()` aborts if a newer one started |
| `last_results` | **Accumulated** results across runs (`{ [id] = TestResult }`) |
| `last_positions` | `{ [file_path] = { [member_key] = 0-based line } }` from treesitter |
| `last_qualified_positions` | `{ [file_path] = { ["<container display>#<member>"] = line } }` — Java fills it from the enclosing-class chain (`OuterTest$A#same`), so same-named methods of different `@Nested` classes get their own line; preferred over `last_positions` everywhere |
| `last_container_files` | `{ [container_id] = abs file }` |
| `last_filetype` | Filetype of the last processed run (adapter lookup) |
| `last_result_filetypes` | `{ [id] = filetype }`: the language of each accumulated result. The output lookup reads a result through its own adapter; the tree view snapshot holds only the results of `last_filetype` |
| `signed_buffers` | Buffers holding our sign extmarks (for cleanup) |
| `output_bufnr` / `output_method` | Scratch output buffer + identity of the shown test (`file#member_key`) |
| `ns_diag` / `ns_signs` / `ns_output` | Namespaces `poly_test_diag`, `poly_test_signs`, `poly_test_output` |
| `silent_buffers` | Buffers a language loaded silently; a `BufWinEnter` autocmd gives them their filetype when they show in a window |

### `process(report_dir, filetype, task_id, test_type)` — placement grouped by FILE

1. Bump `process_generation`, cancel the spinner; run under `nio.run` + `nio.scheduler()`.
2. `adapter.parse_results(dirs)` → merge into `last_results` (key by key). Empty result set
   → WARN notification, spinner stopped, **tree view running marks cleared**, return. After a run of whole
   containers (`test_type` file, directory, module or all tests), the old results of each reported container
   that the report no longer holds are removed first (renamed or deleted tests); a single-test run keeps them.
3. `affected_containers` = containers present in *this* run. Each is resolved with
   `adapter.id_to_file` and recorded in `last_container_files`; the resolved paths form
   `affected_files`.
4. `by_file` = every accumulated result whose container maps to an affected file, grouped
   `file → container → member`. This is the load-bearing step: **one source file can host
   several containers** (JUnit `@Nested` classes, Rust `mod` blocks), and a partial rerun of
   one container must not erase its siblings' marks. Grouping by container (the previous
   design) cleared the whole buffer once per container, so only the last one survived.
5. Per file: `find_test_positions` once, clear signs + diagnostics once, re-place every
   member of every container (qualified position first, bare member second), then one
   file-level sign on the outermost class line — failed if **any result of the file** failed,
   positioned or not. Error lines from stacktraces are clamped to the buffer; outside → the
   method line. A failed member with **no position** (test inherited from an abstract base
   class, so not declared in this file) still gets its diagnostics, anchored to the class
   line with the member name prefixed — otherwise the failure would be invisible in the
   source and in Trouble.
6. Close the Overseer output, open Trouble if an accumulated result **of this language** failed, stop the
   spinner with the current run's counts, `report-view.refresh_if_open(snapshot)`.

The options `load_buffers` / `load_only_buffers_with_error` decide whether buffers are
loaded silently (`noautocmd bufload`, no language server attach) or fully. A silently loaded buffer gets its
filetype the first time it shows in a window (`silent_buffers`).
The option `open_tree_view_on_finish` (default `true`) opens the tree view after a processed
report through `report-view.open_unfocused()`: the focus stays where it was, an open view is
only refreshed. A run without results does not open it. `<leader>tV` (and `V` in the tree
view) flips it through `toggle_open_tree_view_on_finish()`; the toggle is stored in
`poly-test.state` (`stdpath("state")/poly-test.nvim.json`, key `open_tree_view_on_finish`) and from then on wins
over the option, also in later sessions.

### `cancel()` vs `clear()`

| | `cancel()` | `clear()` |
|---|---|---|
| Called by | Overseer `on_reset` / `on_dispose`, component on `CANCELED` | `load_existing()` (explicit user action) |
| Generation bump + spinner cancel | yes | yes |
| Accumulated state | **kept** | wiped (results, positions, files, adapter caches, output window) |
| Trouble | closed | untouched |
| Tree view | `clear_running()` — drops running marks | `reset_if_open()` — empties the view's copy |

`cancel()` is what makes incremental diagnostics survive reruns; keep component hooks on it.
The view sets its running marks only *after* the previous task is disposed (nio.run executes
synchronously up to the first yield), so the `clear_running()` in `cancel()` never races a
rerun started from the view.

### Output split

`show_test_output()` (source buffer, method above cursor) and `show_output_for(name, result,
{ file_path, member_key })` (tree view) render `Test / Status / Time`, then per invocation the
JUnit metadata block, stdout, stderr, stacktrace, into a scratch split
(`reef.buffer.open_scratch_split`, 10 lines high). Calling `show_test_output()` again for the test
already shown toggles the split closed.

The cursor lookup prefers `last_qualified_positions` (exact container) and resolves the
result only among the **containers hosted by that file**. There is deliberately no
project-wide fallback by bare method name: `shouldReturnNull` exists in many classes and
showing another class's output is worse than "no output".

---

## Tree view (`lua/poly-test/report/view.lua`)

### Layout (neotest summary style)

```
 JUnit   42   40   2   0                              12.34s
 ├╮  com.example.service
 │├╮  UserServiceTest                                    2.10s
 ││├─  testCreate                                       500ms
 ││╰─  testDelete                                       1.20s
 │╰─  OrderServiceTest (2)                               1.11s      <- collapsed: test count
 ╰╮  com.example.api
  ╰╮  HealthCheckTest                                   100ms
   ╰─  testPing                                         100ms
```

- Header: adapter `display_name` (fallback: filetype), then icon+count for total / passed /
  failed / skipped (+ running while a rerun is in flight), total time right-aligned.
- Connectors `├ ╰ │` with a one-column indent per level; `╮` marks an expanded node, `─` a
  collapsed node or a leaf; collapsed nodes show their test count.
- Status icon in a fixed column right after the connector; names: group `PolyTestGroup`
  (→ Directory), container `PolyTestContainer` (→ Type), failed member
  `PolyTestMemberFailed` (→ DiagnosticError). Durations right-aligned in
  `PolyTestTime` (→ Comment); `≥1s` as `1.23s`, else `NNNms`; a recorded 0 (reporters
  round to ms) shows `<1ms`, only a missing time shows nothing.
- All highlight groups are `PolyTest*` **default links** (re-applied on `ColorScheme`), so a
  colorscheme/user can override them and nothing depends on scheme-specific groups.
- Icons are built with `vim.fn.nr2char(<codepoint>)`: passed `U+EAB2`, failed `U+EAB8`,
  skipped `U+EB32`, running `U+EB37`, total `U+EA79` — same as the gutter signs.

### Config

`require("poly-test.report.view").setup({ width = 65, collapse_passed = false })` (no plugin option; these are
the defaults). `width` is the initial split width. The split has `winfixwidth`; a manual resize (`<C-w><`, `:vertical resize`, mouse
drag) is adopted as the session width (`session_width`, kept across close/reopen, reset by
`setup({ width })`) and the tree is re-rendered so the right-aligned durations follow the
new edge. Only layout events (`WinClosed`/`WinNew`/`VimResized`) snap the width back —
e.g. when a dap-ui panel to the right closes and the tree absorbs its columns — using a
`layout_change_pending` flag so the `WinResized` they cause is not mistaken for a manual
resize. `collapse_passed = true` starts containers without failures collapsed.

### State (singleton)

```lua
state = { bufnr, winid, prev_winid, tree, line_map, snapshot, running, adapter, rendered_width }
```

`open()` deep-copies `results` and `container_files`; `refresh_if_open()` merges the core's
snapshot in and rebuilds the tree **preserving expansion state** (keyed `grp:<full_path>` /
`cnt:<container_id>`). `refresh()` re-seats the cursor on the same node (by id) after a
re-render, so failed-first re-sorting doesn't move the cursor to another test.

### Keymaps (buffer-local)

| Key | Action |
|---|---|
| `<CR>` / `o` / `gd` | Go to source (member → its line: the current line of its result sign, `report.sign_line()`, which follows the edits since the report; else the line of the report) |
| `O` | Show test output |
| `<leader>O` | Full Overseer task list (`run.open_output()`) |
| `V` | Toggle auto-open of the view after a run (the `view_on_finish` key) |
| `r` / `R` | Re-run / debug at cursor level (member → `CURRENT_TEST` with the cursor on the test, container → `FILE_TESTS` with the cursor on its first test, so Java runs that `@Nested` class; group → `ALL_DIR_TESTS` with `package_name` for Java and `dir`, the common folder of the files of the group, for the other languages) |
| `<Tab>` / middle mouse | Toggle fold |
| `<leader>G` | Full refresh from the core's live state |
| `]d` / `[d` | Next / previous failed member (visible lines only) |
| `<leader>?` / `g?` | Keybinding help float |
| `q` | Close |

### Cursor on the last run

`process()` records the ids of the report it parsed (`last_run_ids()`: the report files are
cleared before every run, so that is what the run executed). `focus_last_run()` puts the
view's cursor there and centres it: on the test for a single-test run, on the class when the
run stayed within one class (the outermost when nested classes ran too), nowhere for wider
runs; groups and the class on the way are expanded. Used by `open()` (manual and auto-open;
falls back to the first group) and by `refresh_if_open()` unless the cursor is in the view
(a rerun from the tree keeps its node).

A manual open (`open_tree_view()` → `toggle(snapshot, from)`) passes the buffer file and
cursor line; `focus_source()` wins over the last run: the closest test declared at or above
the cursor among the containers of that file, else the file's outermost class; a buffer the
report knows nothing about falls through to the last run. Both go through `reveal()`.

### Running marks

`action_rerun()` sets `state.running` (set of member ids) and re-renders with the running
icon bubbling up to container/group. Cleared by `refresh_if_open()` (results arrived),
`clear_running()` (no report / canceled / processing error / a rerun that did not start) and
`action_full_refresh()`.

**Run in flight.** The core tracks the running Overseer task: the components call
`run_started(task.id, filetype)` from `on_start` and pass `task.id` to `process()` / `cancel()`,
which end the run only when the id is the tracked one (a late event of an older task, e.g. its
dispose, changes nothing). `is_running()` is the single source of truth; the view reads it at
render time (`all_running()`): with no per-test marks of its own (run started outside the
view) every test shows the running icon. `open_tree_view()` during the first run (no results
yet) opens the view with a `tests running` line; `process()` fills it through
`refresh_if_open()`. Direct debug launches without an Overseer task are not tracked.

**Run scope.** A run started outside the view marks only what it covers
(`poly_test.RunScope`, `types.lua`). `run.run()` records a generic scope in
`context.report_scope` from the buffer at key press: `file` for file / current-test runs,
`dir` for directory runs, nil (= whole report) otherwise. A runner may return an exact
`scope` in its `TestCmd`, which wins: the JUnit runner derives `container` (+ `member`) from
`--select-method` / `--select-iteration` / `--select-class`. `run.task_spec()` hands the scope
to the report component as its `scope` param (so a task restart keeps it), the component
passes it to `run_started()`, where the core resolves it once against the accumulated
results (`scope_ids()` → `running_ids()`, which the view reads at render time): nested
containers (`<id>$Inner`) are covered, and a scope that matches nothing marks no test
instead of guessing (the view header still shows the running icon).

**Running signs in source buffers.** The core remembers every result sign it places
(`sign_marks[bufnr][<id> | "#file"] = { id, status, running }`; both the gutter sign and the
end-of-line icon are one extmark, `set_sign()`). `run_started()` restyles the extmarks of the
covered tests to the running icon in place (`mark_signs_running()`; the file-level sign follows
when any test of the buffer is covered), by extmark id, so signs moved by edits are still hit.
`finish_run()` (report processed, canceled, reset, disposed) turns them back to the last result
(`restore_signs()`); `process()` then re-places the signs of the files it has results for.
Tests without a result sign yet (first run, new test) get a temporary running sign
(`mark_new_tests_running()`, tracked in `temp_running_signs`, deleted by `restore_signs()`):
the adapter's `find_test_positions()` of the LOADED source buffers the scope names, since
there are no ids to match: no scope = every loaded buffer of the filetype, `file` / `dir` =
the buffers there, `container` = the file the run was started from (`scope.path`, added to a
language's exact scope by `run_scope()` in `run.lua`), narrowed to `scope.member`. The
class line is marked with them. Files that are not loaded are never opened for this; a
`FileType` autocmd (group `PolyTestRunningSigns`, alive while the run is) marks a covered
buffer that is opened during the run. A scope that matches no known result does not restyle
the result signs of other files; the tree view then marks no test either and only shows the
running icon in its header (everything is marked only for a run without a scope).

---

## `lang/java/junit-xml.lua` — JUnit XML parser

- `list_report_files(dir)` → `TEST-*.xml` (logs when empty; the core notifies).
- `parse_file(path)` → `_process_testsuite`: strips `()` / `[N]` from `name` to form
  `classname#method`, merges parameterized invocations, splits `<system-out>` into JUnit
  metadata (first tag) and real stdout (rest), extracts `<failure>` / `<error>` message +
  stacktrace + error line.
- `_extract_error_line(classname, stacktrace)` matches `<OuterSimpleName>.java:<N>` — the
  `$Inner` part is dropped because stack frames name the outer source file. Shared with the
  adapter (`lang/java.extract_error_line` delegates here).
- `message_from_stacktrace` is a safety net for a missing/empty `message` attribute. It used
  to cover an XML parser bug (raw `>` inside attribute values, e.g. Jupiter's
  `message="expected: &lt;2> but was: &lt;1>"`); that is fixed in
  `reef.xml` (`_ATTRERR1/_ATTRERR2` — Lua patterns have no lazy `+?`).

---

## `lang/java/report.lua` — Java report side

| Function | Description |
|---|---|
| `id_to_file(classname, report_dir)` | Strips `$Inner`, derives the module root from `<root>/<target|build>/junit-report`, looks the `com/foo/Bar.java` suffix up in the class index of the module. Falls back to the same kind of index of the workspace (Neovim's cwd), for a class of another module. |
| class index | One pruned `vim.fs.dir` walk per module root (skips `target build bin out node_modules .git .idea .gradle .mvn`; follows symlinked dirs once). ~8x faster than `glob("**/*.java")` and immune to source copies under `target/` shadowing real files. Duplicate suffixes resolve to the shallowest path. A file outside `src/<set>/java/` (an Ant or Bazel layout) is kept by its file name and is found by the end of its path (`…/com/foo/Bar.java`), with the same shallowest-path rule. A **miss on a new suffix rebuilds the index once** (test class created after the first run), but not while the index is younger than 5 seconds: the lookups of one report come one after the other, so the unknown classes of a report cost one walk for each root. Misses are remembered until the next rebuild or `clear_cache()`. |
| `find_test_positions(file, opts)` | `bufadd` + (silent) `bufload`, cached treesitter query over `@Test @ParameterizedTest @TestFactory @CartesianTest @RepeatedTest @TestTemplate`. Returns `{ method -> 0-based line }` and the **outermost** class line. |
| `id_to_display(id)` | `com.foo.Bar$Inner#m` → group `com.foo`, container `Bar$Inner`, member `m`. |
| `get_test_report_dir()` | `reef.java.common.get_build_layout(module).report_dir` (maven `target/`, gradle `build/`). |

Known limitation: positions are keyed by bare method name, so two `@Nested` classes with a
method of the same name share one line (last treesitter capture wins).

---

## Run layer (`lua/poly-test/run.lua`)

`run.run(context)` runs inside a nio task (languages open pickers and prompts). It returns `true` when a run
started that will give a report (`false`: no language, a guard, a dismissed picker, a failed prepare hook, an abort
command, a direct DAP launch that did not return `true`); a rerun from the tree view drops its running marks on
`false`.

1. The language of `vim.bo.filetype` (`lang.for_filetype`); a toggle of the last test (`TOGGLE_LAST_DEBUG`) uses
   the language of the last run. None → WARN and stop.
2. `language.can_test(context)` (guard before any prompt, e.g. "Cursor is in main method, not in a test").
3. `context.report_scope` from the buffer (see Run scope).
4. `User PolyTestPrepare`, then the plugin disposes its own previous test task (a DAP session of a running task
   is ended first). This happens before anything can yield: the tree view sets the running marks of a rerun at
   the first yield, and a later dispose would wipe them.
5. `language.prepare_test_context(context)` (pickers, e.g. the module picker), then the user hook
   `languages.<id>.prepare`. A failure stops the run (its message is a WARN).
6. `User PolyTestStart`. Then, when the user moved during the prompts (a build), the window goes back to the
   buffer and cursor of the key press (a jumplist entry first, so `<C-o>` returns), because the language builds
   the command from them. Not for a toggle of the last test.
7. A live DAP session is ended and dap-ui is closed (a direct DAP launch has no task to dispose).
8. Debug with `language.dap_launch_test`: a direct DAP launch, no task; `context.env` is the result of the `env`
   hook of the language options. Otherwise `task_spec()` + `overseer.new_task()` + `start()`, and the task list
   opens without focus for a normal run.

`task_spec(language, context, test_cmd, filetype)` is pure: name `RUN_TESTS` / `DEBUG_TESTS`, the command, `cwd`,
`env` (the `env` hook of the language options), and the components: `poly_test.report` (report dir, filetype,
scope, test type), `on_exit_set_status`, and `poly_test.dap_attach` for a debug task. Without a report dir the task gets
`on_output_quickfix` + `on_result_diagnostics`. An abort command `{ "echo", "<reason>" }` (dismissed picker,
unresolved context, missing tool) gets **no report component**, so it neither clears the previous reports nor
parses them.

`run_last()` restarts the stored task (`run_action(task, "restart")`): the same command, no prompt, no prepare,
no event (a dispose in an event handler would kill the task it restarts). A task that still runs is stopped and
started again (also a debug JVM that waits for the debugger). A direct DAP debug run is launched
again through `TOGGLE_LAST_DEBUG`. `toggle_debug()` runs `TOGGLE_LAST_DEBUG` with the inverted debug flag; the
language keeps the selection of its last run for that.

The plugin stops only its own tasks. The events let a user add "one task at a time" across Overseer, a rerun key
shared with a code runner, and so on (the Neovim config of the author does that).

## Language contract (`poly_test.Language`, `types.lua`)

The report side is the former `LangAdapter` (above). The run side:

| Field | Use |
|---|---|
| `id`, `filetypes` | lookup (`lang.BUILTIN` lists the built-in ones without loading them) |
| `build_run_test_cmd(context)` | `poly_test.TestCmd` = `{ cmd, report_dir?, cwd?, scope? }` |
| `prepare_test_context(context)?` | async prompts before the task; `false, msg` stops the run |
| `context.dir` | `ALL_DIR_TESTS` of a tree view group: the folder to run (else the folder of the current buffer) |
| `dap_launch_test(context)?` | direct DAP launch of a debug run; puts `context.env` in the DAP config. Returns `true` only when the session started and the language processes a report at its end (Python, JS, Bash, Lua); no value for a failed launch or when no report follows (Rust, Go) |
| `dap_output_attacher?` | `{ name, match(line), attach(target) }` for a debug task (Java JDWP, C# testhost) |
| `can_test(context)?` | guard before any prompt |
| `get_run_report_dir()?` | report dir of a run when the TestCmd has none; without it `get_test_report_dir` (the one of a loaded report) |
| `trouble_source?` | Trouble mode; the plugin declares `poly_test_<id>` only for the built-in languages (`lua/trouble/sources/poly_test.lua`), a user language names a mode of its own trouble.nvim options or leaves it empty |

A language module returns its `report.lua` table with the run fields added (`lang/<id>/init.lua`).

## Overseer components (`lua/overseer/component/poly_test/`)

`report.lua`:

| Hook | Action |
|---|---|
| `on_pre_start` | `prepare_run(report_dir, filetype)` → `adapter.clear_reports(dirs)` when the adapter has it (java/python/bash/rust/cs delete the files their parser would read). Fires before the process spawns, so a run that dies before writing its own reports (JVM crash, OOM) ends as "No results from parser", not as the previous run's results. Must not return `false` (vetoes the start). |
| `on_complete(status)` | `CANCELED` → `cancel()` and return (stale XML must not be shown as fresh); otherwise `vim.schedule(process(report_dir, filetype, task.id, test_type))` |
| `on_reset` / `on_dispose` | `cancel()` — never `clear()` |

`run.run()` disposes the previous test task before a new run (and a user handler of `PolyTestPrepare` may
dispose other tasks); with `clear()` here, accumulated state would be lost on every rerun.

`dap_attach.lua` clears the nvim-dap-ui console when the task starts, writes each output line into it, and calls
`attach(target)` of the language's `dap_output_attacher` once, for the first output line that matches.

---

## Call flow

```
key / :PolyTest / tree-view rerun
  → run.run(context)                                     [nio task]
    → can_test → PolyTestPrepare → dispose own previous task → on_dispose → report.cancel()
    → prepare_test_context / prepare hook → PolyTestStart
    → task_spec → overseer task runs (e.g. the junit console jar) → on_complete
      → report.process(report_dir, ft)                   [nio.run]
        → language.parse_results → merge into last_results
        → resolve affected containers → files; group ALL accumulated results by file
        → per file: positions, clear once, place signs/diagnostics, file-level sign
        → overseer.close(); Trouble open if any accumulated failure
        → view.refresh_if_open(snapshot)
```

---

## Testing

- Busted specs: run `busted` in the repo root (`vim` is the fake of reef.nvim `reef.spec_helper`, so only logic is
  covered). `tests/poly-test/support.lua` adds what the fake lacks (autocmds and User events, a fake Overseer,
  nvim-dap and `reef.window`, a made-up language `toy`). The run layer, the options, the language table, the keys,
  the components and the parsers of Java, Rust and Go have specs.
- The placement loop and the view need a real Neovim: run `nvim --headless -u NONE -l script.lua` with rtp +=
  this repo, reef.nvim, `nvim-nio`, `overseer.nvim`, `~/.local/share/nvim/site` (treesitter parsers),
  `vim.o.swapfile = false`, stub `Snacks.notifier` and a no-op `:Trouble` command, write a fixture
  `src/test/java/...` + `target/junit-report/TEST-*.xml`, call `require("poly-test.report").process(dir, "java")`
  and inspect the `poly_test_diag` / `poly_test_signs` namespaces.

---

## Gotchas

1. **Group by file, not container** in `process()` — see above; this is what keeps `@Nested`
   classes and partial reruns correct.
2. **`cancel()` vs `clear()`** — component hooks use `cancel()`; only explicit user actions
   call `clear()`.
3. **Snapshot ownership** — the view merges incrementally; `clear()` must call
   `reset_if_open()` or a clear+process shows the union of stale and fresh results.
4. **Positions are keyed by the id's member part**, not the display name (jest uses `L<row>`);
   goto/rerun/output in the view resolve through `member_pos_key()`, qualified map first
   (`member_line(info)`). A member without any position (inherited test) makes `r` rerun
   the whole class instead of `CURRENT_TEST` on whatever is under the cursor.
5. **Nerd-font icons** are codepoints via `nr2char`; don't paste glyph literals.
6. **`poly-test.test-type`** holds the test type enum (the values of the former `_G.task.test_type` of the
   Neovim config).
7. StyLua with the repo `stylua.toml`.
8. **`reef.ui.spinner` (reef.nvim) animates per notification id** (default id `"spinner"` for callers
   that pass none); `stop`/`cancel` only touch their own id, so the report spinner and
   e.g. the MapStruct server spinner never stop or hijack each other.
9. **`reef.log` (reef.nvim) rotates a log file above 2 MB** to `<file>.1` when a logger is
   created; the loggers of the plugin share `poly-test.nvim.log` at DEBUG.

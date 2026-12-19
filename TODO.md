# TODO

Known issues from a code review on 2026-12-19. The line numbers refer to commit `0b7dabf`. The paths are below
`lua/poly-test/`, except `overseer/` (below `lua/`), `scripts/` and `tests/`.

## Run layer

- [x] `run_last` and `toggle_debug` use the language of the current buffer, not the language of the last run
  (`run.lua:252`, `run.lua:281`). The Lua and Go debug toggles do the same for the project root and the package.
- [x] `build_run_test_cmd` reads the cursor after the async prepare hook, so another test can run when the cursor
  moves during the hook, for example during a Java build (`run.lua:230`).

## Rust

- [x] The doctest runnable can be selected, and `--include-ignored` is dropped (`lang/rust/cargo.lua:365`).
- [x] The DAP launch has the wrong working folder, and it blocks Neovim while it builds the test binary
  (`lang/rust/cargo.lua:548`, `lang/rust/cargo.lua:469`).
- [x] `NEXTEST_TOOL_ID` is `"copilot-cli"`, and the header of `lang/rust/cargo.lua` names a file of the old Neovim
  config (`lua/modules/rust/RUST_TESTS.md`).

## Tree view

- [x] goto and rerun use old rows after an edit (`report/view.lua:886`, `report/view.lua:1013`).
- [x] A group rerun ignores `package_name` outside Java (`report/view.lua:1035`).
- [x] A rerun of a `@Nested` container follows the cursor of the source window (`report/view.lua:979`).
- [x] The running marks can stay after the run ends (`report/view.lua:990`).
- [x] A test name with a newline breaks the view (`report/view.lua:701`).
- [ ] An open tree view keeps a result that the core removed, and it mixes the results of two languages
  (`report/view.lua`, `refresh_if_open`): the view only adds the results of the snapshot to its copy, and it keeps
  the adapter of the first language. The key `<leader>G` (full refresh) corrects the view. Possible fix: replace the
  copy with the snapshot and take the adapter of `snapshot.filetype`.

## DAP

- [x] A failed attach shows no error, and the JVM stays suspended (`overseer/component/poly_test/dap_attach.lua:109`).
- [x] `dapui.elements.console` is nil when dap-ui is not set up (`overseer/component/poly_test/dap_attach.lua:47`).
- [ ] `run.run` ends each live DAP session before a run, also a session that is not a test session of the plugin,
  for example a debug session of the application (`run.lua`, the block before the debug launch). A rule from state
  ("the last run was a debug run") is not exact: a Rust debug session starts after its build, so it can stay alive.
  The exact rule: one shared helper starts each direct launch (Rust, Go, Python, JS, Bash, Lua) and records the name
  of its DAP config, and `run.run` ends only a session with a recorded name. Try each debug launch with its real
  debug adapter before the merge.

## Java

- [x] For an abstract test class, jdtls gives only the direct subtypes, and the plugin uses the first client
  (`lang/java/jdtls.lua:20`, `lang/java/jdtls.lua:53`).
- [x] `id_to_file` in a multi-module project can freeze Neovim for seconds (`lang/java/report.lua:243`).
- [x] The order of the `agents` glob matches decides which jar is used (`lang/java/junit.lua:95`).
- [x] `:PolyTest param_num` has no effect (`init.lua:180`).
- [ ] `version_less` selects `1.14` before `1.14.9`: two versions with a different number of parts are not
  compared as versions (`lang/java/junit.lua`). Possible fix: compare a full version as a list of numbers, where a
  shorter list that is the start of a longer list is the older version.

## Go

- [x] The container of a package is only its first test file (`lang/go/report.lua:332`).
- [ ] The report blocks Neovim about 20 ms for each test file: `resolve_module_root` starts `go env GOMOD` at each
  call of `id_to_file`, and a container is now a test file (`lang/go/report.lua`). Possible fix: keep the module root
  of each working folder, and empty that table in `clear_cache`.

## Lua

- [x] A dynamic `it()` hides the literal tests of its block (`lang/lua/report.lua:311`).
- [x] `context`, `insulate` and `expose` are not handled as describe blocks (`lang/lua/busted.lua:253`).
- [x] The "silent" load of a spec file fires all autocmds (`lang/lua/report.lua:222`).
- [x] busted failures have no error line: no core code calls `extract_error_line` (`lang/lua/json-parser.lua:62`).

## Python

- [x] `unittest.TestCase` classes are found by name only (`lang/python/pytest.lua:174`).
- [x] `resolve_file` uses the project root of the current buffer (`lang/python/junit-xml.lua:89`).

## All languages

- [x] Python, Bash and JS: a toggle of the last test (`TOGGLE_LAST_DEBUG`) uses the working folder and the report
  folder of the current buffer, not those of the last test (Lua and Go keep them since the fix above).
- [x] The report folders of a debug run are read only when the DAP session ends (`lang/python/pytest.lua:426`,
  `lang/js/jest.lua:539`, `lang/bash/bashunit.lua:405`).
- [x] Trouble opens after a green run when an older run of another language has failures (`report/init.lua`,
  `has_any_failures`).

## Install script

- [x] `scripts/install_junit_console_launcher.sh` deletes the jar before the download, so a failed download leaves
  no jar (line 6).

## Small points

- [x] `health.lua` requires `trouble_source`, but it is optional (`health.lua:37`).
- [x] The toggle of the tree view open after each run has a new state key and no migration of the old value
  (`report/init.lua:60`). No change: the old and the new state file have the same value, and only the old Neovim
  config had the old key.
- [x] The description of the `debug_file` key says "Run File Tests" (`init.lua:129`).
- [x] `hide_output` works only from a buffer of a test language (`init.lua:65`).
- [x] Two gaps in the specs: `tests/poly-test/run_spec.lua:291` and `tests/poly-test/lang/java/junit_spec.lua:278`.

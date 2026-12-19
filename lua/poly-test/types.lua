-- Shared type annotations of poly-test: the report types, the language contract, the run context.
-- This file is documentation-only; no runtime code is exposed.

---@class poly_test.Invocation
---@field name string
---@field status "passed"|"failed"|"skipped"
---@field metadata? string
---@field stdout? string
---@field stderr? string
---@field stacktrace? string
---@field time? number

---@class poly_test.TestResult
---@field status "passed"|"failed"|"skipped"
---@field errors? { message: string, line: number|nil }[]
---@field time? number
---@field invocations poly_test.Invocation[]

---@class poly_test.FindOpts
---@field silent? boolean If true (default), load buffer without firing autocmds (fast, no LSP/highlight).

---@class poly_test.IdDisplay
---@field container string  Display name of the container (Java class / Rust module).
---@field member string     Display name of the test (method/function).
---@field group? string     Group path above the container (Java package / Rust crate::module path). Nil → default group.

---@class poly_test.LangAdapter
---@field parse_results       fun(dirs: string[]): table<string, poly_test.TestResult>
---@field id_to_file          fun(container_id: string, report_dir: string): string|nil
---@field find_test_positions fun(file: string, opts?: poly_test.FindOpts): table<string, number>, number|nil, table<string, number>|nil
---  Returns member -> 0-indexed line, the container declaration line, and optionally
---  "<id_to_display(id).container>#<member>" -> line, which tells same-named members of different
---  containers in one file apart (Java @Nested). The core prefers the qualified map when present.
---@field extract_error_line  fun(container_id: string, stacktrace: string): number|nil
---@field get_test_report_dir fun(): string|string[]
---@field id_to_display       fun(id: string): poly_test.IdDisplay
---@field group_separator     string   Separator for group hierarchy ("." for java, "::" for rust).
---@field diagnostic_source   string   Value placed in vim.diagnostic entries `source` field.
---@field trouble_source?     string   Trouble mode of the test diagnostics. The built-in languages use `poly_test_<id>`
---                                    (declared by the plugin). A language of the user names a mode of its own
---                                    trouble.nvim `modes` option, or leaves it empty (no Trouble).
---@field display_name?       string   Human label for the tree-view header (e.g. "JUnit"); defaults to the filetype.
---@field clear_cache?        fun()
---@field clear_reports?      fun(dirs: string[]) Delete the previous run's report files (called before a run starts).

--- What a test run covers, for the tree view's running marks. Resolved against the report
--- the view holds; a scope that matches nothing there marks no test (only "a run is in flight").
---@class poly_test.RunScope
---@field kind "file"|"dir"|"container"
---@field path? string       file: source file of the containers; dir: directory they live under (recursive);
---                          container: the source file the run was started from (hint for tests without a result)
---@field container? string  container: container id; containers nested in it (`<id>$Inner`) match too
---@field member? string     container: only this member (the id's member part)

---@class poly_test.Snapshot
---@field results table<string, poly_test.TestResult>
---@field positions table<string, table<string, number>>
---@field qualified_positions? table<string, table<string, number>> file -> "<container>#<member>" -> line
---@field container_files table<string, string>
---@field filetype string|nil

---@class poly_test.Context
---@field test_type? poly_test.TestType|integer
---@field is_debug boolean|nil
---@field report_scope? poly_test.RunScope  What the run covers, taken from the buffer/cursor when the key was
---                                         pressed (`run.run`); the tree view marks only that as running.
---@field package_name? string              ALL_DIR_TESTS of a tree view group: the package to run (Java).
---@field dir? string                       ALL_DIR_TESTS of a tree view group: the folder of all files of the group
---                                         (the other languages; without it, the folder of the current buffer).
---@field env? table<string, string>        The `env` hook of the language options, set by `run.run` for a direct
---                                         DAP launch (`dap_launch_test`): the language puts it in its DAP config.

---@class poly_test.TestCmd
---@field cmd string|string[]  `{ "echo", "<reason>" }` means "nothing to run": the task gets no report component
---                            (no report clearing, no parsing).
---@field report_dir? string|string[]
---@field cwd? string
---@field scope? poly_test.RunScope  Exact scope known to the language (e.g. from the JUnit selector);
---                                  wins over the context's `report_scope`.

---@class poly_test.DapOutputAttacher
---@field name string                          Identifier for logging.
---@field match fun(line:string):any|nil       Scan one output line; return a target (port/pid) or nil.
---@field attach fun(target:any)               Attach the debugger using the matched target.

--- A language module: the report side (`poly_test.LangAdapter`) and the run side in one table.
---@class poly_test.Language: poly_test.LangAdapter
---@field id string                 "java", "rust", ...
---@field filetypes string[]
---@field build_run_test_cmd fun(context: poly_test.Context): poly_test.TestCmd
---@field prepare_test_context? fun(context: poly_test.Context): boolean, string|nil  Async-friendly hook before the
---                                 task (pickers, prompts); false stops the run (the string is shown as WARN).
---@field dap_launch_test? fun(context: poly_test.Context): boolean|nil  Direct DAP launch of a debug test run (no
---                                 task). Returns true only when the session started and the language processes a
---                                 report at its end; no value for a failed launch or when no report follows.
---@field dap_output_attacher? poly_test.DapOutputAttacher  Attach from the output of a debug test task.
---@field can_test? fun(context: poly_test.Context): boolean, string|nil  Guard before any prompt (e.g. "cursor
---                                 is not in a test"); false stops the run (the string is shown as WARN).
---@field get_run_report_dir? fun(): string|string[]|nil  Report dir of a run started in the current buffer
---                                 (when the TestCmd has none); else `get_test_report_dir`.
---@field set_param_num? fun(num: integer)  Java: iteration index of parametrized runs (`:PolyTest param_num N`).

return {}

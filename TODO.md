# TODO

Known issues from a code review on 2026-12-19. The line numbers refer to commit `0b7dabf`. The paths are below
`lua/poly-test/`, except `overseer/` (below `lua/`), `scripts/` and `tests/`.

## Run layer

- [ ] `run_last` and `toggle_debug` use the language of the current buffer, not the language of the last run
  (`run.lua:252`, `run.lua:281`). The Lua and Go debug toggles do the same for the project root and the package.
- [ ] `build_run_test_cmd` reads the cursor after the async prepare hook, so another test can run when the cursor
  moves during the hook, for example during a Java build (`run.lua:230`).

## Rust

- [ ] The doctest runnable can be selected, and `--include-ignored` is dropped (`lang/rust/cargo.lua:365`).
- [ ] The DAP launch has the wrong working folder, and it blocks Neovim while it builds the test binary
  (`lang/rust/cargo.lua:548`, `lang/rust/cargo.lua:469`).
- [ ] `NEXTEST_TOOL_ID` is `"copilot-cli"`, and the header of `lang/rust/cargo.lua` names a file of the old Neovim
  config (`lua/modules/rust/RUST_TESTS.md`).

## Tree view

- [ ] goto and rerun use old rows after an edit (`report/view.lua:886`, `report/view.lua:1013`).
- [ ] A group rerun ignores `package_name` outside Java (`report/view.lua:1035`).
- [ ] A rerun of a `@Nested` container follows the cursor of the source window (`report/view.lua:979`).
- [ ] The running marks can stay after the run ends (`report/view.lua:990`).
- [ ] A test name with a newline breaks the view (`report/view.lua:701`).

## DAP

- [ ] A failed attach shows no error, and the JVM stays suspended (`overseer/component/poly_test/dap_attach.lua:109`).
- [ ] `dapui.elements.console` is nil when dap-ui is not set up (`overseer/component/poly_test/dap_attach.lua:47`).

## Java

- [ ] For an abstract test class, jdtls gives only the direct subtypes, and the plugin uses the first client
  (`lang/java/jdtls.lua:20`, `lang/java/jdtls.lua:53`).
- [ ] `id_to_file` in a multi-module project can freeze Neovim for seconds (`lang/java/report.lua:243`).
- [ ] The order of the `agents` glob matches decides which jar is used (`lang/java/junit.lua:95`).
- [ ] `:PolyTest param_num` has no effect (`init.lua:180`).

## Go

- [ ] The container of a package is only its first test file (`lang/go/report.lua:332`).

## Lua

- [ ] A dynamic `it()` hides the literal tests of its block (`lang/lua/report.lua:311`).
- [ ] `context`, `insulate` and `expose` are not handled as describe blocks (`lang/lua/busted.lua:253`).
- [ ] The "silent" load of a spec file fires all autocmds (`lang/lua/report.lua:222`).
- [ ] busted failures have no error line: no core code calls `extract_error_line` (`lang/lua/json-parser.lua:62`).

## Python

- [ ] `unittest.TestCase` classes are found by name only (`lang/python/pytest.lua:174`).
- [ ] `resolve_file` uses the project root of the current buffer (`lang/python/junit-xml.lua:89`).

## All languages

- [ ] The report folders of a debug run are read only when the DAP session ends (`lang/python/pytest.lua:426`,
  `lang/js/jest.lua:539`, `lang/bash/bashunit.lua:405`).
- [ ] Trouble opens after a green run when an older run of another language has failures (`report/init.lua`,
  `has_any_failures`).

## Install script

- [ ] `scripts/install_junit_console_launcher.sh` deletes the jar before the download, so a failed download leaves
  no jar (line 6).

## Small points

- [ ] `health.lua` requires `trouble_source`, but it is optional (`health.lua:37`).
- [ ] The toggle of the tree view open after each run has a new state key and no migration of the old value
  (`report/init.lua:60`).
- [ ] The description of the `debug_file` key says "Run File Tests" (`init.lua:129`).
- [ ] `hide_output` works only from a buffer of a test language (`init.lua:65`).
- [ ] Two gaps in the specs: `tests/poly-test/run_spec.lua:291` and `tests/poly-test/lang/java/junit_spec.lua:278`.

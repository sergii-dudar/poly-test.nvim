# Bash test integration (bashunit)

Adds Java-parity test run / debug / report capabilities for Bash projects using
[`bashunit`](https://bashunit.typeddevs.com/) as the test framework.

## Keymaps

- `<leader>tt` — run test under cursor (`bashunit <file> --filter <fn>`)
- `<leader>td` — debug test under cursor (bash-debug-adapter)
- `<leader>tf` — run all tests in current file
- `<leader>ta` — run all tests in current file's directory
- `<leader>tm` / `<leader>tM` — run all project tests (aliased to ALL_TESTS)
- `<leader>tl` — re-run last
- `<leader>tD` — toggle last between debug / non-debug (in the project of the last test, also from a buffer
  of another project or language)
- `<leader>to/tO/tL/tv/txx/txd` — show/hide/load output, tree view, Trouble, picker

After a run finishes, pass/fail signs appear at each `test_*` function line and
an aggregated summary sign at the top of the file.

## Required dependencies

| Tool                 | Purpose                                              | Install |
|----------------------|------------------------------------------------------|---------|
| `bashunit`           | Test framework. Emits JUnit XML via `--log-junit`.   | https://bashunit.typeddevs.com/installation — or vendor as `lib/bashunit` in the project |
| `bash-debug-adapter` | DAP adapter for `<leader>td`. Only needed for debug. | `:MasonInstall bash-debug-adapter` |
| Tree-sitter `bash`   | Used to discover `test_*` functions and to reverse bashunit's humanized test names back to function names. | `:TSInstall bash` |

`bashunit` binary resolution order:

1. The option `languages.bash.bashunit_bin` of `setup()` (manual override, not set by default) — if
   executable.
2. `<project_root>/lib/bashunit` or `<project_root>/bashunit`.
3. `bashunit` on `$PATH` (resolved to absolute via `exepath`).

If the configured path exists but is not executable, a warning is shown and the
auto-detect chain is used.

## Project layout assumptions

Project root is detected by walking up from the current file looking for any of:
`.bashunit`, `bashunit.conf`, `lib/bashunit`, a `tests/` directory, or `.git`.

Tests follow bashunit conventions:

- Files named `*_test.sh` or `test_*.sh` (usually under `tests/`).
- Test functions are bash functions whose name starts with `test_`.

Custom titles set via `bashunit::state::set_test_title` are not fully reverse-
mappable to function names; signs/diagnostics in that case fall back to the
humanized title as the test id.

## How it works

1. **Run** — `lua/poly-test/lang/bash/bashunit.lua` builds a `bashunit`
   command tailored to the selected test type (`poly-test.test-type`) and always appends
   `--log-junit <cache>/poly-test/bash/<safe-project-path>/junit.xml`.
2. **Debug** — `dap_launch_test()` configures `bashdb` with the resolved
   absolute `bashunit` binary as the `program`, passes the same args, and
   registers a session-name-scoped `event_terminated` listener that reloads the
   JUnit report after the session ends (does not interfere with non-test
   bash debug sessions). The bash of the session (`pathBash`) is the option
   `languages.bash.bash_bin` of `setup()`, else `bash` on `$PATH`, else `/bin/bash`.
   bash-debug-adapter needs bash 4 or newer, so on macOS not the system `/bin/bash` (3.2).
3. **Report** — the report side (`lua/poly-test/lang/bash/report.lua`) gives the results to the
   shared `poly-test.report` core. `junit-xml.lua` parses bashunit's
   single-`<testsuite>` XML, reverses humanized test names via a per-file
   treesitter walk, aggregates data-provider invocations, and extracts a useful
   failure message from the multi-line `<failure>` body.
4. **Signs / Trouble / tree** — handled by the shared core
   (`poly-test.report`). Diagnostic source: `bashunit`. Trouble source:
   `poly_test_bash`.

## Files

```
lua/poly-test/lang/bash/
├── init.lua       — the language table (report side + run side)
├── bashunit.lua   — command builder + DAP entry point
├── junit-xml.lua  — bashunit XML parser
└── report.lua     — report side (positions, ids, diagnostics)
```

The report component (`lua/overseer/component/poly_test/report.lua`) and the Trouble modes
(`lua/trouble/sources/poly_test.lua`) are the same for all languages.

## Known limitations

- **Test-body breakpoints don't fire during `<leader>td`.** bashunit runs each
  test inside a `$(...)` command-substitution subshell (see
  `bashunit/src/runner.sh:871`). `bashdb`'s FIFO I/O channels are bound to the
  parent process, so breakpoints set inside test functions never trip. This is a
  long-standing bashdb limitation that also affects VSCode. Workarounds:
    - Set breakpoints in `set_up` / `set_up_before_script` /
      `tear_down_after_script` (they run in the parent shell).
    - Add `set -x` to the test for trace output.
    - Extract the logic under test into a standalone script and debug it with
      a plain bash debug session.
- **Stop-on-launch.** `bashdb` with `request: "launch"` always halts at the
  first executable line of `program` (`bashunit` itself). There is no
  `stopOnEntry: false` switch — press Continue once after the session attaches.

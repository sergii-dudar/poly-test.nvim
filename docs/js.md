# JavaScript / TypeScript test integration (jest)

Adds Java-parity test run / debug / report capabilities for jest projects.

**Both JavaScript and TypeScript projects are supported** via a single runner:
jest. TypeScript is transpiled by the project's own jest config (`ts-jest` /
babel), so there is one runner, one parser, and one ID format for every JS/TS
filetype (`javascript`, `typescript`, `javascriptreact`, `typescriptreact`).

The report is jest's **built-in JSON output** (`--json --testLocationInResults
--outputFile=`) — no extra reporter package (`jest-junit`) is required. Each
test carries an authoritative `location.line`, which we use to align report
results with treesitter-discovered source positions.

## Keymaps

- `<leader>tt` — run test under cursor (`jest <file> -t <name>`)
- `<leader>td` — debug test under cursor (node + jest via pwa-node / js-debug)
- `<leader>tf` / `<leader>tF` — run / debug all tests in current file
- `<leader>ta` — run all project tests
- `<leader>tm` / `<leader>tM` — run all project tests (aliased to ALL_TESTS)
- `<leader>tp` / `<leader>tP` — run / debug the `test.each` block under cursor
  (jest expands parameters at runtime, so this runs the whole `.each` block,
  not a single iteration)
- `<leader>tl` — re-run last
- `<leader>tD` — toggle last between debug / non-debug (in the project of the last test, also from a buffer
  of another project or language)
- `<leader>to/tO/tL/tv/txx/txd` — show/hide/load output, tree view, Trouble, picker

After a run finishes, pass/fail signs appear at each `test`/`it` line plus an
aggregated summary sign at the top of the file.

## Plain run / debug (non-test)

The plugin runs tests only. A plain run or debug of a JS/TS file is not part of it.

## Required dependencies

| Tool                       | Purpose                                                   | Install |
|----------------------------|-----------------------------------------------------------|---------|
| `jest`                     | Test runner. Emits JSON via `--json --outputFile=`.       | `npm i -D jest` (project devDependency) |
| `node`                     | Runs jest; runs `jest.js` for `<leader>td` test debug.    | nvm / system node |
| `ts-jest` (TS only)        | TypeScript transpile for jest.                            | `npm i -D ts-jest typescript` |
| `js-debug-adapter`         | DAP adapter (`pwa-node`) for a test debug.                | `:MasonInstall js-debug-adapter` |
| Tree-sitter `javascript`/`typescript`/`tsx` | Discovers `test`/`it`/`describe` calls. | `:TSInstall javascript typescript tsx` |

jest binary resolution order:

1. `<ancestor>/node_modules/.bin/jest` (walked up from the project root).
2. `npx jest`.
3. `jest` on `$PATH`.

## Project layout assumptions

Project root is detected by walking up from the current file looking for any
of: `jest.config.{js,ts,cjs,mjs,json}`, `package.json`, or `.git`.

Tests follow standard jest conventions:

- Files named `*.test.{js,ts,jsx,tsx}` / `*.spec.*` (per the project's jest config).
- `test(...)` / `it(...)` blocks, optionally nested inside `describe(...)`.
- `test.each` / `it.each` / `describe.each` parametrized tests (array, named,
  and tagged-template forms) are aggregated into a single test result whose
  `invocations` list contains one entry per expansion.

## How it works

1. **Run** — `lua/poly-test/lang/js/jest.lua` builds a `jest` command
   tailored to the selected test type (`poly-test.test-type`) and always appends
   `--json --testLocationInResults --outputFile=<cache>/poly-test/js/<safe-project-path>/results.json`.
   The task runs with `cwd = project_root` so jest finds its config.
2. **Debug** — `dap_launch_test()` launches `node <root>/node_modules/jest/bin/jest.js`
   via the `pwa-node` adapter with `--runInBand`, the same target/pattern as a
   normal run, source maps enabled (so `.ts` breakpoints resolve through
   ts-jest). A session-name-scoped (`"Jest: Debug test"`) `event_terminated`
   listener reloads the report afterwards — it does **not** interfere with the
   debug sessions that are not test runs.
3. **Report** — the report side (`lua/poly-test/lang/js/report.lua`) gives the results to the
   shared `poly-test.report` core. `jest-json.lua` parses jest's JSON,
   groups a file's assertions by `location.line` (so each `test.each` block
   collapses to one test with N invocations), and cleans ANSI from failure
   messages.
4. **Signs / Trouble / tree** — handled by the shared core
   (`poly-test.report`). Diagnostic source: `jest`. Trouble source:
   `poly_test_js`.

## Test ID convention

```
<abs_file_path>#L<source_row>
```

Members are keyed by **source line** (`L<0-indexed-row>`) rather than test name.
jest's `location.line` and the treesitter start-line of each `test`/`it` call
always agree on this row — including parametrized `test.each`, where every
expansion shares one source line. This is what makes parametrize aggregation
and single-test reruns robust without parsing runtime-expanded names. The `#`
separator is required by the shared report core. Human-readable names
(`describe › nested › title`) are resolved for display via `id_to_display`.

## Single-test (filtered) runs

`<leader>tt` runs `jest -t <pattern>`. jest still includes the file's
non-matching tests in the JSON, marked `pending` (indistinguishable from a
deliberate `test.skip`). To avoid clobbering sibling results, the runner writes
a `.run-meta` marker for filtered runs and the parser drops `pending` results
only then. Full / file / directory runs keep `pending` so deliberately
skipped tests still show a skipped marker.

## Files

```
lua/poly-test/lang/js/
├── init.lua       — the language table for all JS/TS filetypes (report side + run side)
├── jest.lua       — command builder + DAP entry point + cursor→pattern
├── jest-json.lua  — jest JSON parser (group-by-line, ANSI clean)
└── report.lua     — report side (treesitter positions, ids, diagnostics)
```

The report component (`lua/overseer/component/poly_test/report.lua`) and the Trouble modes
(`lua/trouble/sources/poly_test.lua`) are the same for all languages.

## Known limitations

- **`<leader>tp` single iteration**: jest expands `test.each` parameters at
  runtime, so an individual iteration cannot be targeted by name ahead of time;
  `<leader>tp` runs the whole `.each` block.
- **Two tests on one source line**: members are keyed by line, so two distinct
  `test(...)` calls written on the same physical line would merge into one
  result. Avoid one-liners with multiple tests (extremely rare in practice).
- **Deliberate `test.skip` during a filtered run**: dropped along with the
  pattern-excluded `pending` tests (see "Single-test runs"). Full/file/dir runs
  show skips normally.

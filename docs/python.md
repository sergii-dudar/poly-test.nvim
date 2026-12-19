# Python test integration (pytest)

Adds Java-parity test run / debug / report capabilities for Python projects.

**Both pytest projects and unittest projects are supported** via a single
runner: pytest. pytest natively discovers and runs `unittest.TestCase`
classes, so we avoid a second parser, a second ID format, and the extra
`unittest-xml-reporting` dependency that pure stdlib unittest would require
to emit JUnit XML.

## Keymaps

- `<leader>tt` — run test under cursor (`pytest <file>::<Class>::<test>`)
- `<leader>td` — debug test under cursor (debugpy via nvim-dap-python)
- `<leader>tf` — run all tests in current file
- `<leader>ta` — run all tests in current file's directory
- `<leader>tm` / `<leader>tM` — run all project tests (aliased to ALL_TESTS)
- `<leader>tl` — re-run last
- `<leader>tD` — toggle last between debug / non-debug (in the project of the last test, also from a buffer
  of another project or language)
- `<leader>to/tO/tL/tv/txx/txd` — show/hide/load output, tree view, Trouble, picker

After a run finishes, pass/fail signs appear at each `def test_*` line (and
class-method line) plus an aggregated summary sign at the top of the file.

## Required dependencies

| Tool                 | Purpose                                              | Install |
|----------------------|------------------------------------------------------|---------|
| `pytest`             | Test runner. Emits JUnit XML via `--junit-xml=`.     | `pip install pytest` (into the project venv) |
| `debugpy`            | DAP adapter for `<leader>td`. Only needed for debug. | `:MasonInstall debugpy` (or `pip install debugpy`) |
| `nvim-dap-python`    | Wraps debugpy + auto-detects venv.                   | Auto-installed by LazyVim's `lang.python` extra |
| Tree-sitter `python` | Discovers `def test_*` and `class Test*`.            | `:TSInstall python` (LazyVim default) |

Python interpreter resolution order:

1. The option `languages.python.python_bin` of `setup()` (manual override, not set by default) — if
   executable.
2. `$VIRTUAL_ENV/bin/python`.
3. `<project_root>/.venv/bin/python` or `<project_root>/venv/bin/python`.
4. `python3` / `python` on `$PATH`.

Whichever interpreter is chosen must have `pytest` importable (`<py> -c "import pytest"`).
If not, the runner aborts with a clear `pip install pytest` message instead of
silently breaking.

## Project layout assumptions

Project root is detected by walking up from the current file looking for any
of: `pyproject.toml`, `setup.py`, `setup.cfg`, `pytest.ini`, `tox.ini`,
`.git`, or a `tests/` / `test/` directory.

Tests follow standard pytest conventions:

- Files named `test_*.py` or `*_test.py` (configurable via pytest.ini).
- Test functions: `def test_*` at module level.
- Test methods: `class Test*` (or `*Test`) containing `def test_*` methods.
- unittest-style `class Foo(unittest.TestCase): def test_*` is fully supported, also when the class name has no
  `Test` (a base class named `*TestCase` marks a test class).
- `@pytest.mark.parametrize` invocations are aggregated into a single test
  result whose `invocations` list contains one entry per parametrize case.

## How it works

1. **Run** — `lua/poly-test/lang/python/pytest.lua` builds a `python -m pytest`
   command tailored to the selected test type (`poly-test.test-type`) and always appends
   `--junit-xml=<cache>/poly-test/python/<safe-project-path>/junit.xml`.
2. **Debug** — `dap_launch_test()` configures the LazyVim-registered `python`
   DAP adapter (debugpy) with `module = "pytest"`, the same args as a normal
   run, `cwd = project_root`, and `pythonPath` set to the resolved interpreter.
   A session-name-scoped `event_terminated` listener reloads the JUnit report
   after the session ends (does not interfere with non-test
   python debug sessions).
3. **Report** — the report side (`lua/poly-test/lang/python/report.lua`) gives the results to
   the shared `poly-test.report` core. `junit-xml.lua` parses
   pytest's XML, derives the source file from `classname` (pytest doesn't
   reliably emit `file=` attrs by default), splits class vs module-level
   tests, and aggregates parametrize invocations. The project root for these paths is the root of the run: the
   runner writes it to `.project-root` next to `junit.xml`, because the current buffer can belong to another
   project when the report is read. A collection error becomes a failed `<collection error>` result of its
   module file.
4. **Signs / Trouble / tree** — handled by the shared core
   (`poly-test.report`). Diagnostic source: `pytest`. Trouble
   source: `poly_test_python`.

## Test ID convention

```
<abs_file_path>#<test_function>             (module-level)
<abs_file_path>#<TestClass>.<test_method>   (class-based method)
```

The `#` separator is required by the shared report core (which splits
ids on the first `#`). Member shape (`Class.method` vs `test_fn`) matches
the keys returned by `find_test_positions`.

Parametrize invocations (`test_fizzbuzz[3-Fizz]`, `test_fizzbuzz[5-Buzz]`,
...) share the same id; each invocation lives under `result.invocations`.

## Files

```
lua/poly-test/lang/python/
├── init.lua       — the language table (report side + run side)
├── pytest.lua     — command builder + DAP entry point
├── junit-xml.lua  — pytest XML parser
└── report.lua     — report side (positions, ids, diagnostics)
```

The report component (`lua/overseer/component/poly_test/report.lua`) and the Trouble modes
(`lua/trouble/sources/poly_test.lua`) are the same for all languages.

## Known limitations

- **`unittest.subTest`**: each subTest passes/fails individually at the
  Python level, but pytest reports them as a single `<testcase>` whose
  failure body lists each failing subTest. Signs appear on the parent test
  function — no per-subTest granularity. Same limitation as neotest-python.
- **Pytest without `file=` attr**: by default pytest doesn't include the
  `file` attribute on `<testcase>` elements; the parser falls back to
  deriving the file path from the dotted `classname` (e.g.
  `tests.test_classes.TestBankAccount` → `tests/test_classes.py`). Works for
  standard layouts and `pythonpath = src` style projects (we probe `src/`,
  `lib/`, `app/` and finally `globpath` as a last resort).
- **Collection-phase errors** appear as `<error>` (not `<failure>`); they
  are mapped to `status = "failed"` and shown as diagnostics on the line
  reported in the traceback.
- **debugpy stop-on-entry**: the debugpy adapter does NOT stop on entry by
  default (unlike bashdb). Breakpoints set inside test bodies fire normally.

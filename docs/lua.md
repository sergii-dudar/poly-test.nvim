# Lua test integration (busted)

poly-test runs [busted](https://lunarmodules.github.io/busted/) specs. An output handler of the plugin writes an
NDJSON report to `$XDG_CACHE_HOME/nvim/poly-test/lua/<safe-project-path>/busted.ndjson`, and the report core
shows the results.

## Requirements

- `busted`. The plugin uses the first one that it finds: `vim.g.lua_busted_bin`, `$BUSTED`, then `busted`,
  `busted-5.4`, `busted-5.3`, `busted-5.1` on `$PATH`, in `/opt/homebrew/bin`, `/usr/local/bin`,
  `~/.luarocks/bin` and `/usr/bin`.
- For a debug run: nvim-dap and `local-lua-debugger-vscode` (`:MasonInstall local-lua-debugger-vscode`, or the
  option `languages.lua.debugger_path`). The debugger does not work with Lua 5.5, so the debug run needs a busted
  for Lua 5.4 or lower.
- The Tree-sitter parser `lua`.

## Project layout

The project root is the nearest folder with `.busted`, `.luarc.json`, `.luarc.jsonc`, `.git` or a `*.rockspec`.
A test file is a `*_spec.lua` or `*_test.lua` file, or a `.lua` file under `tests/` or `spec/`.

## Test types

- nearest: the file with `--filter` set to the full name of the `it()` at the cursor. When the name is not a
  plain string, the plugin runs the enclosing `describe()` block. `context`, `insulate` and `expose` blocks count
  as `describe` blocks.
- A dynamic `it()` (a name built at run time) gets one aggregated result on its line; a literal `it()` in the
  same block keeps its own result.
- A failed test gets its error line from the busted message (`<file>:<line>: ...`). An error in a hook
  (`before_each`, `lazy_setup`, ...) or in a `describe` body becomes a failed result such as
  `outer::<before_each error>`.
- file, dir (the folder of the file), all and all_modules (the project root).
- param: not available for busted.
- debug: a direct DAP launch of busted with a helper that starts the debugger before the specs. The report loads
  again when the debug session ends.

## Files

```
lua/poly-test/lang/lua/
├── init.lua            — the language table (report side + run side)
├── busted.lua          — command builder + DAP entry point
├── output_handler.lua  — busted output handler (NDJSON report)
├── json-parser.lua     — NDJSON parser
└── report.lua          — report side (positions, ids, diagnostics)
```

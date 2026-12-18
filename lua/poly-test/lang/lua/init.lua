-- Lua language of poly-test: busted (`busted.lua`), busted NDJSON reports (`report.lua`, `json-parser.lua`), a direct DAP launch (local-lua-debugger-vscode) for a debug run.
--
-- The report adapter table (`report.lua`) is the language table: the run side is added to it here.

local runner = require("poly-test.lang.lua.busted")

---@type poly_test.Language
local M = require("poly-test.lang.lua.report")

M.id = "lua"
M.filetypes = { "lua" }
M.build_run_test_cmd = runner.build_run_test_cmd
M.prepare_test_context = runner.prepare_test_context
M.dap_launch_test = runner.dap_launch_test
M.get_run_report_dir = runner.get_test_report_dir

return M

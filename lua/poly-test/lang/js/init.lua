-- JavaScript / TypeScript language of poly-test: jest (`jest.lua`), jest JSON reports (`report.lua`, `jest-json.lua`), a direct DAP launch (js-debug-adapter) for a debug run.
--
-- The report adapter table (`report.lua`) is the language table: the run side is added to it here.

local runner = require("poly-test.lang.js.jest")

---@type poly_test.Language
local M = require("poly-test.lang.js.report")

M.id = "js"
M.filetypes = { "javascript", "typescript", "javascriptreact", "typescriptreact" }
M.build_run_test_cmd = runner.build_run_test_cmd
M.prepare_test_context = runner.prepare_test_context
M.dap_launch_test = runner.dap_launch_test
M.get_run_report_dir = runner.get_test_report_dir

return M

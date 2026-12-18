-- Go language of poly-test: go test -json (`go-test.lua`), go test JSON reports (`report.lua`, `json-parser.lua`), a direct DAP launch (delve) for a debug run.
--
-- The report adapter table (`report.lua`) is the language table: the run side is added to it here.

local runner = require("poly-test.lang.go.go-test")

---@type poly_test.Language
local M = require("poly-test.lang.go.report")

M.id = "go"
M.filetypes = { "go" }
M.build_run_test_cmd = runner.build_run_test_cmd
M.prepare_test_context = runner.prepare_test_context
M.dap_launch_test = runner.dap_launch_test
M.get_run_report_dir = runner.get_test_report_dir

return M

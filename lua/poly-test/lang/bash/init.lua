-- Bash language of poly-test: bashunit (`bashunit.lua`), bashunit JUnit XML reports (`report.lua`, `junit-xml.lua`), a direct DAP launch (bash-debug-adapter) for a debug run.
--
-- The report adapter table (`report.lua`) is the language table: the run side is added to it here.

local runner = require("poly-test.lang.bash.bashunit")

---@type poly_test.Language
local M = require("poly-test.lang.bash.report")

M.id = "bash"
M.filetypes = { "sh", "bash" }
M.build_run_test_cmd = runner.build_run_test_cmd
M.prepare_test_context = runner.prepare_test_context
M.dap_launch_test = runner.dap_launch_test
M.get_run_report_dir = runner.get_test_report_dir

return M

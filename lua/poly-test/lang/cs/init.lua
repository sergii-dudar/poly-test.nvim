-- C# language of poly-test: `dotnet test` (`dotnet.lua`), TRX reports (`report.lua`, `trx-xml.lua`), Tree-sitter
-- test discovery (`ts.lua`), the debug attach of netcoredbg to the VSTest testhost.
--
-- The report adapter table (`report.lua`) is the language table: the run side is added to it here.
-- NOTE: intentionally no dap_launch_test, so debug runs go through the overseer
-- DEBUG_TESTS task + the poly_test.dap_attach component (VSTEST_HOST_DEBUG + netcoredbg attach),
-- giving a rerun in debug and a debug toggle like Java.

local dotnet = require("poly-test.lang.cs.dotnet")

---@type poly_test.Language
local M = require("poly-test.lang.cs.report")

M.id = "cs"
M.filetypes = { "cs" }
M.build_run_test_cmd = dotnet.build_run_test_cmd
M.prepare_test_context = dotnet.prepare_test_context
M.get_run_report_dir = dotnet.get_test_report_dir

--- Output-driven DAP attach for the overseer debug-task flow. Tests run under
--- VSTEST_HOST_DEBUG=1, so the testhost prints "Process Id: N, Name: testhost" and
--- waits; the poly_test.dap_attach component scans output and calls this once it appears.
---@type poly_test.DapOutputAttacher
M.dap_output_attacher = {
    name = "netcoredbg-testhost",
    -- VSTEST_HOST_DEBUG banner: "Process Id: <pid>, Name: <dotnet|testhost>".
    -- The process name varies by SDK version, so match any name, anchored by the
    -- unique "Process Id: N, Name:" shape to avoid false positives.
    match = function(line)
        return line:match("Process Id:%s*(%d+),%s*Name:")
    end,
    attach = function(pid)
        vim.notify("Attaching netcoredbg to testhost pid: " .. pid)
        dotnet.dap_attach_testhost(tonumber(pid))
    end,
}

return M

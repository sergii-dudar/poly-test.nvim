-- Java language of poly-test: JUnit 5 through junit-platform-console-standalone (`junit.lua`), JUnit XML reports
-- (`report.lua`, `junit-xml.lua`), the debug attach to the JDWP port of the test JVM.
--
-- The report adapter table (`report.lua`) is the language table: the run side is added to it here.

local test_types = require("poly-test.test-type")
local junit = require("poly-test.lang.java.junit")

---@type poly_test.Language
local M = require("poly-test.lang.java.report")

M.id = "java"
M.filetypes = { "java" }
M.build_run_test_cmd = junit.build_run_test_cmd
M.set_param_num = junit.set_param_num
-- Report dir of a run in the current buffer = the report dir of its module (the same as for a loaded report).
M.get_run_report_dir = M.get_test_report_dir

-- Test types whose target is the method under the cursor. Only these require the
-- cursor to be inside a JUnit method; file-wide/project-wide test commands have a
-- wider target.
local CURSOR_BOUND_TEST_TYPES = {
    [test_types.CURRENT_TEST] = true,
    [test_types.CURRENT_PARAMETRIZED_NUM_TEST] = true,
}

--- Whether the current Java file/class should be treated as a JUnit test target.
---@return boolean
local function is_test_file_context()
    local java_ts = require("reef.java.ts")
    -- src/test path is the strongest signal; treesitter annotations cover the
    -- (rare) test class kept outside a test source root.
    return require("reef.java.common").is_test_file() or java_ts.class_has_test_methods()
end

--- Decide whether the current Java method can be run through the test runner.
---@return boolean, string|nil
local function can_test_current_method()
    local java_ts = require("reef.java.ts")
    if java_ts.is_test_method_at_cursor() then
        return true
    end
    if java_ts.is_main_method_at_cursor() then
        return false, "✋ Cursor is in main method, not in a test"
    end
    if is_test_file_context() then
        return false, "✋ Cursor is not in a test method"
    end
    if java_ts.has_main_method() then
        return false, "✋ This is a main class, not a test"
    end
    return false, "✋ Current file is not a test"
end

--- Decide whether the current Java file can be run through the test runner.
---@return boolean, string|nil
local function can_test_current_file()
    local java_ts = require("reef.java.ts")
    if java_ts.is_main_method_at_cursor() then
        return false, "✋ Cursor is in main method, not in a test"
    end
    if is_test_file_context() then
        return true
    end
    if java_ts.has_main_method() then
        return false, "✋ This is a main class, not a test"
    end
    return false, "✋ Current file is not a test"
end

-- Guard against a run of a main class as a test. Test classes can also contain ad-hoc `main` methods, so mixed
-- files are resolved by cursor position: JUnit methods go through the test runner, `main` does not.
--- Decide whether the selected Java test command is valid at the cursor.
---@param context poly_test.Context
---@return boolean, string|nil
function M.can_test(context)
    if CURSOR_BOUND_TEST_TYPES[context.test_type] then
        return can_test_current_method()
    end
    if context.test_type == test_types.FILE_TESTS then
        return can_test_current_file()
    end
    return true
end

--- Default debug attach: a `java` attach config of nvim-dap (the adapter comes from nvim-jdtls) to the JDWP port.
---@param port integer
local function default_dap_attach(port)
    require("dap").run({
        type = "java",
        request = "attach",
        name = "poly-test: attach to the test JVM",
        hostName = "127.0.0.1",
        port = port,
    })
end

--- Output-driven DAP attach for the overseer debug-task flow. The JVM is launched
--- with `-agentlib:jdwp=...,suspend=y` and prints a "Listening for transport..."
--- banner; the poly_test.dap_attach component scans output and calls this once it appears.
---@type poly_test.DapOutputAttacher
M.dap_output_attacher = {
    name = "jdwp",
    match = function(line)
        return line:match("Listening for transport dt_socket at address: (%d+)")
    end,
    attach = function(port)
        vim.notify("Connecting to java dap port: " .. port)
        local opts = require("poly-test.config").lang("java") or {}
        local attach = opts.dap_attach or default_dap_attach
        attach(tonumber(port))
    end,
}

return M

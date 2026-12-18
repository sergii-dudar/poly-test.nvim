-- Rust language of poly-test: `cargo nextest run` (`cargo.lua`), nextest JUnit XML reports (`report.lua`,
-- `nextest-xml.lua`), a direct DAP launch of the test binary for a debug run.
--
-- The report adapter table (`report.lua`) is the language table: the run side is added to it here.

local test_types = require("poly-test.test-type")
local cargo = require("poly-test.lang.rust.cargo")

---@type poly_test.Language
local M = require("poly-test.lang.rust.report")

M.id = "rust"
M.filetypes = { "rust" }
M.build_run_test_cmd = cargo.build_run_test_cmd
M.prepare_test_context = cargo.prepare_test_context
M.dap_launch_test = cargo.dap_launch_test
M.get_run_report_dir = cargo.get_test_report_dir

-- Test types whose target is the cursor/file (guarded against a run of a binary as a test).
-- Project-wide types are not tied to the current buffer.
local CURSOR_BOUND_TEST_TYPES = {
    [test_types.CURRENT_TEST] = true,
    [test_types.CURRENT_PARAMETRIZED_NUM_TEST] = true,
}

-- Rust has no `src/test` convention and a binary's `main.rs` often holds both `fn main` and a
-- `#[cfg(test)]` module, so detection is cursor-scoped: it asks where the cursor
-- actually is rather than what the file contains.
--- Decide whether the selected Rust test command is valid at/around the cursor.
---@param context poly_test.Context
---@return boolean, string|nil
function M.can_test(context)
    local rust_ts = require("reef.rust.ts")
    local t = context.test_type
    if CURSOR_BOUND_TEST_TYPES[t] then
        if rust_ts.is_test_context_at_cursor() then
            return true
        end
        if rust_ts.has_main_function() then
            return false, "✋ Cursor is not in a test (main/binary)"
        end
        return false, "✋ Cursor is not in a test"
    end
    if t == test_types.FILE_TESTS then
        if not rust_ts.file_has_tests() then
            return false, "✋ This file has no tests"
        end
    end
    return true
end

return M

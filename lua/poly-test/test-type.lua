-- What a test run covers. The values are those of the former `_G.task.test_type` of the Neovim config.

---@enum poly_test.TestType
return {
    ALL_TESTS = 0,
    FILE_TESTS = 1,
    CURRENT_TEST = 2,
    CURRENT_PARAMETRIZED_NUM_TEST = 3,
    ALL_DIR_TESTS = 4,
    ALL_MODULES_TESTS = 5,
    SELECTED_MODULES_TESTS = 6,
    TOGGLE_LAST_DEBUG = 7, -- toggle last test cmd between debug and regular run. very useful in case I'm investigation some issue deep inside stack, and want rerun, but in debug mode.
}

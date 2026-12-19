-- poly-test.nvim: run the tests of the current buffer through Overseer (many languages), and show the results as
-- signs, diagnostics, a tree view, the test output and Trouble.
--
-- • setup — options, keys, the `:PolyTest` command
-- • run — start a run: `run({ type = require("poly-test").test_type.FILE_TESTS, debug = true })`
-- • run_last / toggle_debug / stop — the last run again, the last run with the other debug flag, stop a run
-- • show_output / hide_output / load_report / open_view / toggle_view_on_finish — the report of the current language
-- • trouble / diagnostics — the test diagnostics in Trouble / in the Snacks diagnostics picker

local M = {}

M.test_type = require("poly-test.test-type")

local tt = M.test_type

--- Start a test run of the current buffer.
---@param opts { type: poly_test.TestType|integer, debug?: boolean }
function M.run(opts)
    opts = opts or {}
    require("poly-test.async").run(function()
        require("poly-test.run").run({ test_type = opts.type, is_debug = opts.debug })
    end)
end

--- Rerun the last test run (the same command).
function M.run_last()
    require("poly-test.run").run_last()
end

--- Run the last test again with the other debug flag.
function M.toggle_debug()
    require("poly-test.run").toggle_debug()
end

--- Stop the running test task, else the DAP session.
function M.stop()
    require("poly-test.run").stop()
end

--- The report core and the language of the current buffer; nil (and a warning when `action` is given) for a
--- filetype without an enabled language.
---@param action? string
---@return table|nil core, poly_test.Language|nil language
local function current(action)
    local ft = vim.bo.filetype
    local language = require("poly-test.lang").for_filetype(ft)
    if not language then
        if action then
            vim.notify("poly-test: " .. action .. " not supported for filetype: " .. tostring(ft), vim.log.levels.WARN)
        end
        return nil, nil
    end
    return require("poly-test.report"), language
end

--- Show (or hide again) the output of the test under the cursor.
function M.show_output()
    local core = current("show output")
    if core then
        core.show_test_output()
    end
end

--- Hide the test output window (from any buffer, also from the output window itself).
function M.hide_output()
    require("poly-test.report").hide_test_output()
end

--- Load the last report of the project from disk.
function M.load_report()
    local core = current("load existing report")
    if core then
        core.load_existing()
    end
end

--- Open (or close) the tree view of the report.
function M.open_view()
    local core = current("tree view")
    if core then
        core.open_tree_view()
    end
end

--- Switch "open the tree view when a run finishes" (stored in the state file of the plugin).
function M.toggle_view_on_finish()
    require("poly-test.report").toggle_open_tree_view_on_finish()
end

--- Toggle the Trouble view of the test diagnostics of the current language.
function M.trouble()
    local _, language = current("trouble diagnostics")
    if not language or not language.trouble_source then
        return
    end
    if vim.fn.exists(":Trouble") ~= 2 then
        vim.notify("poly-test: trouble.nvim is not installed", vim.log.levels.WARN)
        return
    end
    vim.cmd("Trouble " .. language.trouble_source .. " toggle")
end

--- Open the test diagnostics of the current language in the Snacks diagnostics picker.
function M.diagnostics()
    local _, language = current("diagnostics picker")
    if not language then
        return
    end
    local source = language.diagnostic_source
    Snacks.picker.diagnostics({
        filter = {
            filter = function(item)
                return item.item.source == source
            end,
        },
    })
end

-- Key actions: the option `keys.<action>` gives the key (today's keys of the Neovim config are the defaults).
-- stylua: ignore
local ACTIONS = {
    { "run_nearest", "Run Current Test", function() M.run({ type = tt.CURRENT_TEST }) end },
    { "debug_nearest", "Debug Current Test", function() M.run({ type = tt.CURRENT_TEST, debug = true }) end },
    { "toggle_debug", "Toggle Debug of Last Test Cmd", function() M.toggle_debug() end },
    { "run_file", "Run File Tests", function() M.run({ type = tt.FILE_TESTS }) end },
    { "debug_file", "Debug File Tests", function() M.run({ type = tt.FILE_TESTS, debug = true }) end },
    { "run_all", "Run All Tests", function() M.run({ type = tt.ALL_TESTS }) end },
    { "run_param", "Run Current Parametrized Single Test", function() M.run({ type = tt.CURRENT_PARAMETRIZED_NUM_TEST }) end },
    { "debug_param", "Debug Current Parametrized Single Test", function() M.run({ type = tt.CURRENT_PARAMETRIZED_NUM_TEST, debug = true }) end },
    { "run_modules", "Run All Tests in Selected Modules", function() M.run({ type = tt.SELECTED_MODULES_TESTS }) end },
    { "run_all_modules", "Run All Tests in All Modules", function() M.run({ type = tt.ALL_MODULES_TESTS }) end },
    { "run_last", "Re-Run Last", function() M.run_last() end },
    { "stop", "Stop All", function() M.stop() end },
    { "output", "Toggle Test Output", function() M.show_output() end },
    { "hide_output", "Hide Test Output", function() M.hide_output() end },
    { "load_report", "Load Last Test Report", function() M.load_report() end },
    { "view", "Test Report Tree View", function() M.open_view() end },
    { "view_on_finish", "Toggle Tree View Auto-Open After Run", function() M.toggle_view_on_finish() end },
    { "trouble", "Tests diagnostics trouble", function() M.trouble() end },
    { "diagnostics", "Tests diagnostics picker", function() M.diagnostics() end },
}

--- Set the keys of the option `keys` (false = no keys; `<action> = false` = no key for one action).
---@param keys false|table<string, string|false>
local function set_keys(keys)
    if type(keys) ~= "table" then
        return
    end
    for _, action in ipairs(ACTIONS) do
        local lhs = keys[action[1]]
        if type(lhs) == "string" and lhs ~= "" then
            vim.keymap.set("n", lhs, action[3], { desc = action[2], silent = true })
        end
    end
end

-- `:PolyTest <subcommand>`; `:PolyTest! <run subcommand>` debugs.
-- stylua: ignore
local SUBCOMMANDS = {
    nearest = function(bang) M.run({ type = tt.CURRENT_TEST, debug = bang or nil }) end,
    param = function(bang) M.run({ type = tt.CURRENT_PARAMETRIZED_NUM_TEST, debug = bang or nil }) end,
    file = function(bang) M.run({ type = tt.FILE_TESTS, debug = bang or nil }) end,
    dir = function(bang) M.run({ type = tt.ALL_DIR_TESTS, debug = bang or nil }) end,
    all = function(bang) M.run({ type = tt.ALL_TESTS, debug = bang or nil }) end,
    modules = function(bang) M.run({ type = tt.SELECTED_MODULES_TESTS, debug = bang or nil }) end,
    all_modules = function(bang) M.run({ type = tt.ALL_MODULES_TESTS, debug = bang or nil }) end,
    last = function() M.run_last() end,
    toggle_debug = function() M.toggle_debug() end,
    stop = function() M.stop() end,
    output = function() M.show_output() end,
    hide_output = function() M.hide_output() end,
    load = function() M.load_report() end,
    view = function() M.open_view() end,
    view_on_finish = function() M.toggle_view_on_finish() end,
    trouble = function() M.trouble() end,
    diagnostics = function() M.diagnostics() end,
    param_num = function(_, arg)
        local java = require("poly-test.lang").get("java")
        if java and java.set_param_num then
            java.set_param_num(arg)
        end
    end,
}

--- Create the `:PolyTest` command.
local function create_command()
    vim.api.nvim_create_user_command("PolyTest", function(cmd)
        local name, arg = cmd.fargs[1], cmd.fargs[2]
        local fn = SUBCOMMANDS[name or ""]
        if not fn then
            vim.notify("poly-test: unknown subcommand: " .. tostring(name), vim.log.levels.WARN)
            return
        end
        fn(cmd.bang, arg)
    end, {
        nargs = "+",
        bang = true,
        desc = "poly-test: run tests and show their report",
        complete = function(arglead, line)
            if #vim.split(line, "%s+", { trimempty = true }) > (arglead == "" and 1 or 2) then
                return {}
            end
            local names = vim.tbl_keys(SUBCOMMANDS)
            table.sort(names)
            return vim.tbl_filter(function(n)
                return vim.startswith(n, arglead)
            end, names)
        end,
    })
end

--- Set the options (see `poly-test.config`), the keys and the `:PolyTest` command. Loads no other module.
---@param opts? table
function M.setup(opts)
    local options = require("poly-test.config").setup(opts)
    create_command()
    set_keys(options.keys)
end

return M

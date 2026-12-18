--- Options of poly-test.nvim: `require("poly-test").setup(opts)`.
---
--- • defaults — the default options
--- • setup — merge the user options over the defaults (a list option replaces the default list)
--- • get — the options in effect
--- • lang — the options of one language (`{}` when not set, `false` when the language is off)

local M = {}

---@class poly_test.JavaOptions
---@field junit_jar? string path of junit-platform-console-standalone.jar (required for Java)
---@field java_cmd? string|fun(): string java binary (a function is called at each run); default `$JAVA_HOME/bin/java`,
---                 else `java` on PATH
---@field jvm_args? string[] JVM arguments of the test JVM
---@field agents? string[] Java agent jars or globs (the last match wins); a missing jar is skipped with a warning
---@field prepare? fun(ctx: poly_test.Context): boolean, string|nil runs before each Java test run
---@field env? fun(ctx: poly_test.Context): table<string, string>|nil environment of the test task
---@field dap_attach? fun(port: integer) attach the debugger to the test JVM (default: a `java` attach config)

---@class poly_test.Options
---@field open_tree_view_on_finish boolean Open the tree view (without focusing it) when a report was processed.
---@field load_buffers boolean Load every test container buffer with full autocmds.
---@field load_only_buffers_with_error boolean Load only buffers containing failed tests with full autocmds.
---@field keys false|table<string, string|false> Key of each action; `false` turns one key or all keys off.
---@field languages table<string, table|false> Options of each language; `false` turns a language off.

---@type poly_test.Options
M.defaults = {
    open_tree_view_on_finish = true,
    load_buffers = false,
    load_only_buffers_with_error = false,
    keys = {
        run_nearest = "<leader>tt",
        debug_nearest = "<leader>td",
        toggle_debug = "<leader>tD",
        run_file = "<leader>tf",
        debug_file = "<leader>tF",
        run_all = "<leader>ta",
        run_param = "<leader>tp",
        debug_param = "<leader>tP",
        run_modules = "<leader>tm",
        run_all_modules = "<leader>tM",
        run_last = "<leader>tl",
        stop = "<leader>ts",
        output = "<leader>to",
        hide_output = "<leader>tO",
        load_report = "<leader>tL",
        view = "<leader>tv",
        view_on_finish = "<leader>tV",
        trouble = "<leader>txx",
        diagnostics = "<leader>txd",
    },
    languages = {
        java = {
            jvm_args = {
                "--enable-native-access=ALL-UNNAMED",
                "-Dspring.output.ansi.enabled=NEVER",
            },
            agents = {},
        },
        rust = {},
        go = {},
        python = {},
        bash = {},
        lua = {},
        js = {},
        cs = {},
    },
}

local options = vim.deepcopy(M.defaults)

--- Merge a user value over a default value: maps merge key by key; a default list (`jvm_args`) or any other value
--- is replaced by the user value, also by an empty list (also on Neovim versions whose `vim.tbl_deep_extend`
--- merges lists by index). An empty user table keeps a default map (`keys = {}` keeps the default keys).
---@param default any
---@param user any
---@return any
local function merge(default, user)
    if type(default) ~= "table" or type(user) ~= "table" or #default > 0 then
        return vim.deepcopy(user)
    end
    local result = vim.deepcopy(default)
    for key, value in pairs(user) do
        result[key] = merge(default[key], value)
    end
    return result
end

--- Warn about option values of a wrong type (the value is still used as given).
---@param opts table
local function validate(opts)
    local keys = opts.keys
    if keys ~= nil and keys ~= false and type(keys) ~= "table" then
        vim.notify("poly-test: option `keys` must be false or a table", vim.log.levels.WARN)
    elseif type(keys) == "table" then
        for action, lhs in pairs(keys) do
            if M.defaults.keys[action] == nil then
                vim.notify("poly-test: unknown key action `" .. tostring(action) .. "`", vim.log.levels.WARN)
            elseif lhs ~= false and type(lhs) ~= "string" then
                vim.notify("poly-test: key `" .. action .. "` must be a string or false", vim.log.levels.WARN)
            end
        end
    end
    local languages = opts.languages
    if languages ~= nil and type(languages) ~= "table" then
        vim.notify("poly-test: option `languages` must be a table", vim.log.levels.WARN)
    elseif type(languages) == "table" then
        for id, value in pairs(languages) do
            if value ~= false and type(value) ~= "table" then
                vim.notify(
                    "poly-test: option `languages." .. tostring(id) .. "` must be false or a table",
                    vim.log.levels.WARN
                )
            end
        end
    end
end

--- Merge the user options over the defaults. A later call replaces the options of an earlier one.
---@param opts? table
---@return poly_test.Options
function M.setup(opts)
    opts = opts or {}
    validate(opts)
    options = merge(M.defaults, opts)
    return options
end

--- The options in effect. Callers must not change the returned table.
---@return poly_test.Options
function M.get()
    return options
end

--- The options of one language: `false` when the language is off, else its table (`{}` when not set).
---@param id string language id ("java", "rust", ...)
---@return table|false
function M.lang(id)
    local languages = options.languages
    local value = nil
    if type(languages) == "table" then
        value = languages[id]
    end
    if value == false then
        return false
    end
    return type(value) == "table" and value or {}
end

return M

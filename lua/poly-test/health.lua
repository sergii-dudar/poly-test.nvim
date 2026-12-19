-- `:checkhealth poly-test`: the required and optional plugins, and the contract of each enabled language (the
-- former adapter check of `:LangRegistryCheck` in the Neovim config).

local M = {}

local REQUIRED = {
    { "overseer", "stevearc/overseer.nvim" },
    { "nio", "nvim-neotest/nvim-nio" },
    { "reef.log", "sergii-dudar/reef.nvim" },
    { "snacks", "folke/snacks.nvim" },
}
local OPTIONAL = {
    { "dap", "mfussenegger/nvim-dap", "debug runs" },
    { "dapui", "rcarriga/nvim-dap-ui", "test output in the DAP console" },
    { "trouble", "folke/trouble.nvim", "the Trouble view of the test diagnostics" },
}

-- Shape of the language contract (`poly_test.Language` in types.lua).
local REQUIRED_FUNCTIONS = {
    "parse_results",
    "id_to_file",
    "find_test_positions",
    "extract_error_line",
    "get_test_report_dir",
    "id_to_display",
    "build_run_test_cmd",
}
local OPTIONAL_FUNCTIONS = {
    "clear_cache",
    "clear_reports",
    "prepare_test_context",
    "dap_launch_test",
    "can_test",
    "get_run_report_dir",
    "set_param_num",
}
-- trouble_source is optional (trouble.nvim is optional): a language without it opens no Trouble view.
local REQUIRED_STRINGS = { "group_separator", "diagnostic_source", "id" }
local OPTIONAL_STRINGS = { "trouble_source" }

--- Check one loaded language against the contract.
---@param id string
---@param language table
local function check_language(id, language)
    local errors = {}
    for _, name in ipairs(REQUIRED_FUNCTIONS) do
        if type(language[name]) ~= "function" then
            table.insert(errors, name .. " is " .. type(language[name]) .. ", expected a function")
        end
    end
    for _, name in ipairs(OPTIONAL_FUNCTIONS) do
        if language[name] ~= nil and type(language[name]) ~= "function" then
            table.insert(errors, name .. " is " .. type(language[name]) .. ", expected a function")
        end
    end
    for _, name in ipairs(REQUIRED_STRINGS) do
        if type(language[name]) ~= "string" or language[name] == "" then
            table.insert(errors, name .. " is missing")
        end
    end
    for _, name in ipairs(OPTIONAL_STRINGS) do
        if language[name] ~= nil and (type(language[name]) ~= "string" or language[name] == "") then
            table.insert(errors, name .. " is " .. type(language[name]) .. ", expected a non-empty string")
        end
    end
    if language.dap_output_attacher ~= nil and type(language.dap_output_attacher) ~= "table" then
        table.insert(errors, "dap_output_attacher is " .. type(language.dap_output_attacher) .. ", expected a table")
    end
    local builtin = require("poly-test.lang").BUILTIN[id]
    if builtin and language.diagnostic_source ~= builtin.diagnostic_source then
        table.insert(
            errors,
            "diagnostic_source differs from lang.BUILTIN (" .. tostring(language.diagnostic_source) .. ")"
        )
    end
    if #errors == 0 then
        vim.health.ok(id .. ": " .. table.concat(language.filetypes or {}, ", "))
    else
        for _, err in ipairs(errors) do
            vim.health.error(id .. ": " .. err)
        end
    end
end

function M.check()
    vim.health.start("poly-test: plugins")
    for _, dep in ipairs(REQUIRED) do
        if pcall(require, dep[1]) then
            vim.health.ok(dep[2])
        else
            vim.health.error(dep[2] .. " is missing (required)")
        end
    end
    for _, dep in ipairs(OPTIONAL) do
        if pcall(require, dep[1]) then
            vim.health.ok(dep[2])
        else
            vim.health.warn(dep[2] .. " is missing (optional: " .. dep[3] .. ")")
        end
    end

    vim.health.start("poly-test: languages")
    local lang = require("poly-test.lang")
    for _, id in ipairs(lang.ORDER) do
        if require("poly-test.config").lang(id) == false then
            vim.health.info(id .. ": off")
        else
            local language = lang.get(id)
            if language then
                check_language(id, language)
            else
                vim.health.error(id .. ": the module does not load (" .. lang.BUILTIN[id].module .. ")")
            end
        end
    end
    for id, language in pairs(lang.loaded()) do
        if not lang.BUILTIN[id] then
            check_language(id, language)
        end
    end

    local java = require("poly-test.config").lang("java")
    if java ~= false then
        vim.health.start("poly-test: Java")
        local jar = java.junit_jar
        if type(jar) ~= "string" or jar == "" then
            vim.health.warn("option languages.java.junit_jar is not set (Java tests cannot run)")
        elseif vim.fn.filereadable(vim.fs.normalize(jar)) == 0 then -- the same expansion as the runner
            vim.health.error("junit_jar not found: " .. jar .. " (run scripts/install_junit_console_launcher.sh)")
        else
            vim.health.ok("junit_jar: " .. jar)
        end
    end
end

return M

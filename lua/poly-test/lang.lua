--- The languages of poly-test: filetype -> language module, loaded the first time a buffer needs it.
---
--- • BUILTIN — the built-in languages (filetypes, diagnostic source, module), readable without loading a module
--- • for_filetype — the language of a filetype (nil when unknown or off)
--- • get — the language of an id
--- • register — add a language of the user (or replace a built-in one)
--- • loaded — the languages loaded so far
--- • trouble_mode — the Trouble mode of a language id

local M = {}

---@class poly_test.BuiltinLanguage
---@field filetypes string[]
---@field diagnostic_source string `source` of the test diagnostics (vim.diagnostic)
---@field module string

---@type table<string, poly_test.BuiltinLanguage>
M.BUILTIN = {
    java = { filetypes = { "java" }, diagnostic_source = "junit", module = "poly-test.lang.java" },
    rust = { filetypes = { "rust" }, diagnostic_source = "cargo-test", module = "poly-test.lang.rust" },
    go = { filetypes = { "go" }, diagnostic_source = "go-test", module = "poly-test.lang.go" },
    python = { filetypes = { "python" }, diagnostic_source = "pytest", module = "poly-test.lang.python" },
    bash = { filetypes = { "sh", "bash" }, diagnostic_source = "bashunit", module = "poly-test.lang.bash" },
    lua = { filetypes = { "lua" }, diagnostic_source = "busted", module = "poly-test.lang.lua" },
    js = {
        filetypes = { "javascript", "typescript", "javascriptreact", "typescriptreact" },
        diagnostic_source = "jest",
        module = "poly-test.lang.js",
    },
    cs = { filetypes = { "cs" }, diagnostic_source = "dotnet-test", module = "poly-test.lang.cs" },
}

-- Order of the filetype lookup.
M.ORDER = { "java", "rust", "go", "python", "bash", "lua", "js", "cs" }

---@type table<string, poly_test.Language>
local loaded = {}
---@type table<string, poly_test.Language>
local registered = {}
-- Ids of the registered languages in the order of registration (the filetype lookup takes the last one first).
---@type string[]
local registered_order = {}

--- The Trouble mode of a language (`lua/trouble/sources/poly_test.lua` declares one for each built-in language).
---@param id string
---@return string
function M.trouble_mode(id)
    return "poly_test_" .. id
end

--- The id of the language of a filetype: a registered language first (the last registered wins), then the built-in
--- ones. A language that is off (`languages.<id> = false`) is skipped, so the next one can take the filetype. A
--- built-in id that a registered language replaced has only the filetypes of the registered language.
---@param ft string
---@return string|nil
local function id_for_filetype(ft)
    local config = require("poly-test.config")
    for i = #registered_order, 1, -1 do
        local id = registered_order[i]
        if config.lang(id) ~= false and vim.tbl_contains(registered[id].filetypes or {}, ft) then
            return id
        end
    end
    for _, id in ipairs(M.ORDER) do
        if not registered[id] and config.lang(id) ~= false and vim.tbl_contains(M.BUILTIN[id].filetypes, ft) then
            return id
        end
    end
    return nil
end

--- The language of an id, loaded on first use. Nil when the id is unknown, off (`languages.<id> = false`) or
--- its module fails to load (one ERROR notification).
---@param id string
---@return poly_test.Language|nil
function M.get(id)
    if require("poly-test.config").lang(id) == false then
        return nil
    end
    if loaded[id] then
        return loaded[id]
    end
    if registered[id] then
        loaded[id] = registered[id]
        return loaded[id]
    end
    local builtin = M.BUILTIN[id]
    if not builtin then
        return nil
    end
    local ok, language = pcall(require, builtin.module)
    if not ok then
        vim.notify("poly-test: failed to load " .. builtin.module .. ": " .. tostring(language), vim.log.levels.ERROR)
        return nil
    end
    loaded[id] = language
    return language
end

--- The language of a filetype (nil for nil, "", an unknown filetype or a language that is off).
---@param ft string|nil
---@return poly_test.Language|nil
function M.for_filetype(ft)
    if not ft or ft == "" then
        return nil
    end
    local id = id_for_filetype(ft)
    return id and M.get(id) or nil
end

--- Add a language of the user, or replace a built-in one with the same id (it then has only its own filetypes).
--- When two registered languages share a filetype, the last registered wins.
---@param language poly_test.Language
function M.register(language)
    assert(type(language) == "table" and type(language.id) == "string", "poly-test: a language needs an `id`")
    assert(type(language.filetypes) == "table", "poly-test: a language needs `filetypes`")
    registered[language.id] = language
    loaded[language.id] = nil
    -- A language registered again moves to the end of the order.
    for i, id in ipairs(registered_order) do
        if id == language.id then
            table.remove(registered_order, i)
            break
        end
    end
    table.insert(registered_order, language.id)
end

--- The languages loaded so far, by id.
---@return table<string, poly_test.Language>
function M.loaded()
    return loaded
end

return M

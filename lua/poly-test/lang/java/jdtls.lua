-- jdtls lookup for the JUnit runner: the implementations of an abstract test class (workspace/symbol, then the
-- type hierarchy). The former `utils.java.jdtls-util.jdt_find_implementations_nio` of the Neovim config.
--
-- • jdt_find_implementations_nio — implementation FQNs of an abstract class (inside a nio task)

local nio = require("nio")
local reef_list = require("reef.list")
local reef_jdtls = require("reef.java.jdtls")

local M = {}

local function last_segment(str)
    return str:match("([^.]+)$")
end

--- Find all implementation FQNs for an abstract class (nio version, must be called inside nio.run)
---@param abstract_class_fqn string fully qualified name
---@return string[] list of fully qualified implementation class names
function M.jdt_find_implementations_nio(abstract_class_fqn)
    -- The client of the current buffer first: with several projects open, another jdtls knows other classes.
    local jdtls_client = nio.lsp.get_clients({ name = "jdtls", bufnr = vim.api.nvim_get_current_buf() })[1]
        or nio.lsp.get_clients({ name = "jdtls" })[1]
    if not jdtls_client then
        vim.notify("⚠️ JDTLS is not connected to current buffer")
        return {}
    end

    -- 1. Resolve the abstract class location via workspace/symbol
    local simple_name = last_segment(abstract_class_fqn)
    local err, symbols = jdtls_client.request.workspace_symbol({ query = simple_name })
    if err or not symbols or vim.tbl_isempty(symbols) then
        vim.notify("⚠️ Could not find symbol: " .. abstract_class_fqn, vim.log.levels.WARN)
        return {}
    end

    -- Find the exact match by FQN
    local target = reef_list.findFirst(symbols, function(s)
        return reef_jdtls.symbol_fqn(s) == abstract_class_fqn
    end) or symbols[1]

    local uri = target.location.uri
    local range = target.location.range

    -- 2. Prepare type hierarchy at the class position
    local th_err, th_items = jdtls_client.request.textDocument_prepareTypeHierarchy({
        textDocument = { uri = uri },
        position = range.start,
    })
    if th_err or not th_items or vim.tbl_isempty(th_items) then
        vim.notify("⚠️ Could not prepare type hierarchy for: " .. abstract_class_fqn, vim.log.levels.WARN)
        return {}
    end

    -- 3. Get all subtypes (implementations), not only the direct ones: an implementation can extend an abstract
    -- subclass of the class. FQNs from TypeHierarchyItem (detail = package, name = class).
    local results, seen, queue = {}, {}, { th_items[1] }
    while #queue > 0 do
        local sub_err, subtypes = jdtls_client.request.typeHierarchy_subtypes({ item = table.remove(queue, 1) })
        if not sub_err and subtypes then
            for _, item in ipairs(subtypes) do
                local fqn = item.detail and item.detail ~= "" and (item.detail .. "." .. item.name) or item.name
                if not seen[fqn] then
                    seen[fqn] = true
                    table.insert(results, fqn)
                    table.insert(queue, item)
                end
            end
        end
    end
    return results
end

return M

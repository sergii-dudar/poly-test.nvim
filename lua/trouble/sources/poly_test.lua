-- Trouble modes of poly-test: one `diagnostics` mode for each built-in language (`poly_test_<id>`), filtered on the
-- diagnostic source of its test results. Trouble loads every `lua/trouble/sources/*.lua` on the runtime path and
-- merges `config.modes`; this source has no items of its own.

local lang = require("poly-test.lang")

local modes = {}
for id, builtin in pairs(lang.BUILTIN) do
    local source = builtin.diagnostic_source
    modes[lang.trouble_mode(id)] = {
        mode = "diagnostics",
        filter = function(items)
            return vim.tbl_filter(function(item)
                return item.item.source == source
            end, items)
        end,
    }
end

---@type trouble.Source
return {
    config = { modes = modes },
    get = function(cb)
        cb({})
    end,
}

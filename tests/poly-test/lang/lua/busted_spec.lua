local helper = require("reef.spec_helper")

describe("poly-test.lang.lua.busted", function()
    local busted

    --- The local function `lua_local_ext` of the module (an upvalue of dap_launch_test).
    local function lua_local_ext()
        for i = 1, 255 do
            local name, value = debug.getupvalue(busted.dap_launch_test, i)
            if not name then
                return nil
            end
            if name == "lua_local_ext" then
                return value
            end
        end
    end

    before_each(function()
        helper.reset_vim()
        vim.fs.normalize = function(path)
            return (path:gsub("^~", "/home/me"):gsub("%$HOME", "/home/me"))
        end
        vim.fs.dirname = function(path)
            return path:match("^(.*)/[^/]*$")
        end
        helper.stub_module("reef.dap.lua", {
            default_extension_path = function()
                return "/mason/packages/local-lua-debugger-vscode/extension"
            end,
        })
        helper.reload("poly-test.config").setup({})
        busted = helper.reload("poly-test.lang.lua.busted")
    end)

    after_each(function()
        helper.clear_stub_modules({ "reef.dap.lua", "poly-test.config", "poly-test.lang.lua.busted" })
    end)

    it("uses the Mason folder of the debugger without the option debugger_path", function()
        -- then
        assert.are.equal("/mason/packages/local-lua-debugger-vscode/extension", lua_local_ext()())
    end)

    it("expands the option debugger_path and reads it again at each debug run", function()
        -- given
        require("poly-test.config").setup({ languages = { lua = { debugger_path = "~/dbg/extension" } } })
        local first = lua_local_ext()()

        -- when: a later setup() changes the option
        require("poly-test.config").setup({ languages = { lua = { debugger_path = "$HOME/other/extension" } } })
        local second = lua_local_ext()()

        -- then
        assert.are.equal("/home/me/dbg/extension", first)
        assert.are.equal("/home/me/other/extension", second)
    end)
end)

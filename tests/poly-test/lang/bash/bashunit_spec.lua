local helper = require("reef.spec_helper")

describe("poly-test.lang.bash.bashunit", function()
    local bashunit

    --- The local function `bash_path` of the module (an upvalue of dap_launch_test).
    local function bash_path()
        for i = 1, 255 do
            local name, value = debug.getupvalue(bashunit.dap_launch_test, i)
            if not name then
                return nil
            end
            if name == "bash_path" then
                return value
            end
        end
    end

    before_each(function()
        helper.reset_vim()
        vim.fs.normalize = function(path)
            return (path:gsub("^~", "/home/me"):gsub("%$HOME", "/home/me"))
        end
        helper.reload("poly-test.config")
        bashunit = helper.reload("poly-test.lang.bash.bashunit")
    end)

    after_each(function()
        helper.clear_stub_modules({ "poly-test.config", "poly-test.lang.bash.bashunit" })
    end)

    it("expands ~ in the option bashunit_bin before it checks the binary", function()
        -- given
        require("poly-test.config").setup({ languages = { bash = { bashunit_bin = "~/bin/bashunit" } } })
        vim.fn.executable = function(path)
            return path == "/home/me/bin/bashunit" and 1 or 0
        end

        -- when
        local bin = bashunit.find_bashunit_bin()

        -- then
        assert.are.equal("/home/me/bin/bashunit", bin)
    end)

    describe("the bash of a debug run", function()
        it("takes the option bash_bin, expanded", function()
            -- given
            require("poly-test.config").setup({ languages = { bash = { bash_bin = "$HOME/nix/bin/bash" } } })

            -- then
            assert.are.equal("/home/me/nix/bin/bash", bash_path()())
        end)

        it("takes the bash on PATH without the option", function()
            -- given
            require("poly-test.config").setup({})
            vim.fn.exepath = function(name)
                return name == "bash" and "/usr/local/bin/bash" or ""
            end

            -- then
            assert.are.equal("/usr/local/bin/bash", bash_path()())
        end)

        it("takes /bin/bash without the option and without bash on PATH", function()
            -- given
            require("poly-test.config").setup({})
            vim.fn.exepath = function()
                return ""
            end

            -- then
            assert.are.equal("/bin/bash", bash_path()())
        end)
    end)
end)

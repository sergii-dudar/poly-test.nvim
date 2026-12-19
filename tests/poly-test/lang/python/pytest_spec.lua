local helper = require("reef.spec_helper")

describe("poly-test.lang.python.pytest", function()
    local pytest

    before_each(function()
        helper.reset_vim()
        vim.fs.normalize = function(path)
            return (path:gsub("^~", "/home/me"):gsub("%$HOME", "/home/me"))
        end
        helper.reload("poly-test.config")
        pytest = helper.reload("poly-test.lang.python.pytest")
    end)

    after_each(function()
        helper.clear_stub_modules({ "poly-test.config", "poly-test.lang.python.pytest" })
    end)

    it("expands ~ and $HOME in the option python_bin before it checks the binary", function()
        -- given
        vim.fn.executable = function(path)
            return path == "/home/me/.venvs/app/bin/python" and 1 or 0
        end

        for _, value in ipairs({ "~/.venvs/app/bin/python", "$HOME/.venvs/app/bin/python" }) do
            require("poly-test.config").setup({ languages = { python = { python_bin = value } } })

            -- when
            local python = pytest.find_python_bin()

            -- then
            assert.are.equal("/home/me/.venvs/app/bin/python", python)
        end
    end)
end)

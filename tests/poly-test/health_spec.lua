local helper = require("reef.spec_helper")
local support = require("poly-test.support")

describe("poly-test.health", function()
    local health
    local messages

    --- The health messages about junit_jar.
    local function junit_jar_messages()
        return vim.tbl_filter(function(m)
            return m:find("junit_jar", 1, true) ~= nil
        end, messages)
    end

    --- Run the check with the given junit_jar and every other language off.
    local function check(junit_jar)
        require("poly-test.config").setup({
            languages = {
                java = { junit_jar = junit_jar },
                rust = false,
                go = false,
                python = false,
                bash = false,
                lua = false,
                js = false,
                cs = false,
            },
        })
        health.check()
    end

    before_each(function()
        helper.reset_vim()
        support.extend_vim()
        messages = {}
        vim.health = setmetatable({}, {
            __index = function(_, kind)
                return function(message)
                    table.insert(messages, kind .. " " .. tostring(message))
                end
            end,
        })
        vim.fs.normalize = function(path)
            return (path:gsub("^~", "/home/me"):gsub("%$HOME", "/home/me"))
        end
        vim.fn.filereadable = function(path)
            return path == "/home/me/tools/junit.jar" and 1 or 0
        end
        package.loaded["poly-test.lang.java"] = nil
        package.preload["poly-test.lang.java"] = function()
            return support.toy({ id = "java", filetypes = { "java" } })
        end
        helper.reload("poly-test.config")
        helper.reload("poly-test.lang")
        health = helper.reload("poly-test.health")
    end)

    after_each(function()
        package.preload["poly-test.lang.java"] = nil
        package.loaded["poly-test.lang.java"] = nil
        helper.clear_stub_modules({ "poly-test.config", "poly-test.lang", "poly-test.health" })
    end)

    it("expands junit_jar in the same way as the runner: a $HOME jar that exists is OK", function()
        -- when
        check("$HOME/tools/junit.jar")

        -- then
        assert.are.same({ "ok junit_jar: $HOME/tools/junit.jar" }, junit_jar_messages())
    end)

    it("reports an error for a $HOME jar that does not exist", function()
        -- when
        check("$HOME/missing.jar")

        -- then
        assert.are.equal(1, #junit_jar_messages())
        assert.matches("^error junit_jar not found: %$HOME/missing%.jar", junit_jar_messages()[1])
    end)

    it("accepts a language without trouble_source (trouble.nvim is optional)", function()
        -- given
        package.loaded["poly-test.lang.java"] = nil
        package.preload["poly-test.lang.java"] = function()
            local language = support.toy({ id = "java", filetypes = { "java" }, diagnostic_source = "junit" })
            language.trouble_source = nil
            return language
        end
        helper.reload("poly-test.lang")

        -- when
        check("$HOME/tools/junit.jar")

        -- then
        assert.are.same(
            {},
            vim.tbl_filter(function(m)
                return m:find("trouble_source", 1, true) ~= nil
            end, messages)
        )
        assert.is_truthy(vim.tbl_contains(messages, "ok java: java"))
    end)
end)

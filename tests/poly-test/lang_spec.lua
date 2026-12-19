local helper = require("reef.spec_helper")
local support = require("poly-test.support")

describe("poly-test.lang", function()
    local lang
    local state
    local required

    --- Stub a built-in language module and record when it is required.
    local function stub_builtin(id, language)
        package.loaded["poly-test.lang." .. id] = nil
        package.preload["poly-test.lang." .. id] = function()
            table.insert(required, id)
            return language
        end
    end

    before_each(function()
        _, state = helper.reset_vim()
        support.extend_vim()
        required = {}
        for _, id in ipairs({ "java", "bash", "go", "js" }) do
            stub_builtin(id, support.toy({ id = id }))
        end
        helper.reload("poly-test.config").setup({})
        lang = helper.reload("poly-test.lang")
    end)

    after_each(function()
        for _, id in ipairs({ "java", "bash", "go", "js", "cs" }) do
            package.preload["poly-test.lang." .. id] = nil
            package.loaded["poly-test.lang." .. id] = nil
        end
        helper.clear_stub_modules({ "poly-test.lang", "poly-test.config" })
    end)

    it("knows the eight built-in languages with their filetypes and diagnostic sources", function()
        -- then
        assert.are.same({ "java", "rust", "go", "python", "bash", "lua", "js", "cs" }, lang.ORDER)
        assert.are.same({ "sh", "bash" }, lang.BUILTIN.bash.filetypes)
        assert.are.equal("junit", lang.BUILTIN.java.diagnostic_source)
        assert.are.equal("cargo-test", lang.BUILTIN.rust.diagnostic_source)
        assert.are.equal("dotnet-test", lang.BUILTIN.cs.diagnostic_source)
        for _, id in ipairs(lang.ORDER) do
            assert.are.equal("poly-test.lang." .. id, lang.BUILTIN[id].module)
        end
    end)

    it("loads a language module on its first use only", function()
        -- when
        local first = lang.for_filetype("java")
        local second = lang.get("java")

        -- then
        assert.are.equal(first, second)
        assert.are.same({ "java" }, required)
        assert.are.equal(first, lang.loaded().java)
    end)

    it("resolves every filetype of a language", function()
        -- when
        local sh = lang.for_filetype("sh")
        local bash = lang.for_filetype("bash")
        local ts = lang.for_filetype("typescriptreact")

        -- then
        assert.are.equal("bash", sh.id)
        assert.are.equal(sh, bash)
        assert.are.equal("js", ts.id)
    end)

    it("returns nil for an unknown or empty filetype and loads nothing", function()
        -- when
        local help = lang.for_filetype("help")
        local empty = lang.for_filetype("")
        local none = lang.for_filetype(nil)

        -- then
        assert.is_nil(help)
        assert.is_nil(empty)
        assert.is_nil(none)
        assert.are.same({}, required)
    end)

    it("does not load a language that is off", function()
        -- given
        require("poly-test.config").setup({ languages = { go = false } })

        -- when
        local go = lang.for_filetype("go")

        -- then
        assert.is_nil(go)
        assert.are.same({}, required)
    end)

    it("reports a language module that does not load, once per use, and returns nil", function()
        -- given
        package.preload["poly-test.lang.cs"] = function()
            error("broken module")
        end

        -- when
        local cs = lang.for_filetype("cs")

        -- then
        assert.is_nil(cs)
        assert.are.equal(1, #state.notifications)
        assert.are.equal(vim.log.levels.ERROR, state.notifications[1].level)
        assert.matches("poly%-test: failed to load poly%-test%.lang%.cs", state.notifications[1].message)
    end)

    it("uses a registered language of the user for its filetypes", function()
        -- given
        local toy = support.toy()

        -- when
        lang.register(toy)

        -- then
        assert.are.equal(toy, lang.for_filetype("toy"))
        assert.are.equal(toy, lang.get("toy"))
    end)

    it("lets a registered language replace a built-in one with the same id", function()
        -- given
        local own_java = support.toy({ id = "java", filetypes = { "java" } })
        lang.get("java")

        -- when
        lang.register(own_java)

        -- then
        assert.are.equal(own_java, lang.for_filetype("java"))
    end)

    it("gives the filetype of a registered language that is off back to the built-in language", function()
        -- given
        lang.register(support.toy({ id = "vitest", filetypes = { "typescript" } }))
        require("poly-test.config").setup({ languages = { vitest = false } })

        -- when
        local language = lang.for_filetype("typescript")

        -- then
        assert.are.equal("js", language.id)
    end)

    it("takes the last registered language for a filetype that two languages share", function()
        -- given
        lang.register(support.toy({ id = "a", filetypes = { "foo" } }))
        lang.register(support.toy({ id = "b", filetypes = { "foo" } }))

        -- when
        local first = lang.for_filetype("foo").id
        lang.register(support.toy({ id = "a", filetypes = { "foo" } }))
        local after_new_register = lang.for_filetype("foo").id

        -- then
        assert.are.equal("b", first)
        assert.are.equal("a", after_new_register)
    end)

    it("gives a replaced built-in id only the filetypes of the registered language", function()
        -- given
        lang.register(support.toy({ id = "js", filetypes = { "javascript" } }))

        -- when
        local javascript = lang.for_filetype("javascript")
        local typescript = lang.for_filetype("typescript")

        -- then
        assert.are.equal("js", javascript.id)
        assert.is_nil(typescript)
        assert.are.same({}, required)
    end)

    it("refuses a language without id or filetypes", function()
        -- then
        assert.has_error(function()
            lang.register({ filetypes = { "x" } })
        end)
        assert.has_error(function()
            lang.register({ id = "x" })
        end)
    end)

    it("names the Trouble mode of a language", function()
        -- then
        assert.are.equal("poly_test_java", lang.trouble_mode("java"))
    end)
end)

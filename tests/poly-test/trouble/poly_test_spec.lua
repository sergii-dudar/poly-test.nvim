local helper = require("reef.spec_helper")

describe("trouble.sources.poly_test", function()
    local source

    before_each(function()
        helper.reset_vim()
        helper.reload("poly-test.lang")
        source = helper.reload("trouble.sources.poly_test")
    end)

    after_each(function()
        helper.clear_stub_modules({ "trouble.sources.poly_test", "poly-test.lang" })
    end)

    it("declares one diagnostics mode for each built-in language", function()
        -- when
        local names = {}
        for name, mode in pairs(source.config.modes) do
            table.insert(names, name)
            assert.are.equal("diagnostics", mode.mode)
        end
        table.sort(names)

        -- then
        assert.are.same({
            "poly_test_bash",
            "poly_test_cs",
            "poly_test_go",
            "poly_test_java",
            "poly_test_js",
            "poly_test_lua",
            "poly_test_python",
            "poly_test_rust",
        }, names)
    end)

    it("keeps only the diagnostics of the test source of its language", function()
        -- given
        local items = {
            { item = { source = "junit" } },
            { item = { source = "jdtls" } },
            { item = { source = "cargo-test" } },
            { item = { source = "junit" } },
        }

        -- when
        local java = source.config.modes.poly_test_java.filter(items)
        local rust = source.config.modes.poly_test_rust.filter(items)

        -- then
        assert.are.same({ items[1], items[4] }, java)
        assert.are.same({ items[3] }, rust)
    end)

    it("has no items of its own", function()
        -- given
        local got

        -- when
        source.get(function(items)
            got = items
        end)

        -- then
        assert.are.same({}, got)
    end)
end)

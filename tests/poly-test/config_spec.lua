local helper = require("reef.spec_helper")

describe("poly-test.config", function()
    local config
    local state

    before_each(function()
        _, state = helper.reset_vim()
        config = helper.reload("poly-test.config")
    end)

    after_each(function()
        helper.clear_stub_modules({ "poly-test.config" })
    end)

    it("uses the defaults without options", function()
        -- when
        local options = config.setup()

        -- then
        assert.are.same(config.defaults, options)
        assert.is_true(options.open_tree_view_on_finish)
        assert.is_false(options.load_buffers)
        assert.are.equal("<leader>tt", options.keys.run_nearest)
        assert.are.equal("<leader>txd", options.keys.diagnostics)
        assert.are.same(
            { "--enable-native-access=ALL-UNNAMED", "-Dspring.output.ansi.enabled=NEVER" },
            options.languages.java.jvm_args
        )
        assert.are.same({}, options.languages.java.agents)
    end)

    it("has a default key for each of the 19 actions", function()
        -- when
        local count = 0
        for _, lhs in pairs(config.defaults.keys) do
            assert.are.equal("string", type(lhs))
            count = count + 1
        end

        -- then
        assert.are.equal(19, count)
    end)

    it("turns all keys off with keys = false", function()
        -- when
        local options = config.setup({ keys = false })

        -- then
        assert.is_false(options.keys)
    end)

    it("turns one key off and changes another one, the rest keep their defaults", function()
        -- when
        local options = config.setup({ keys = { stop = false, run_file = "<leader>xf" } })

        -- then
        assert.is_false(options.keys.stop)
        assert.are.equal("<leader>xf", options.keys.run_file)
        assert.are.equal("<leader>tt", options.keys.run_nearest)
        assert.are.same({}, state.notifications)
    end)

    it("keeps the default keys for an empty keys table", function()
        -- when
        local options = config.setup({ keys = {} })

        -- then
        assert.are.same(config.defaults.keys, options.keys)
    end)

    it("replaces a default list with the user list instead of merging it", function()
        -- when
        local options = config.setup({ languages = { java = { jvm_args = { "-Xmx1g" }, agents = { "/a.jar" } } } })

        -- then
        assert.are.same({ "-Xmx1g" }, options.languages.java.jvm_args)
        assert.are.same({ "/a.jar" }, options.languages.java.agents)
    end)

    it("replaces a default list with an empty user list", function()
        -- when
        local options = config.setup({ languages = { java = { jvm_args = {} } } })

        -- then
        assert.are.same({}, options.languages.java.jvm_args)
    end)

    it("keeps function options", function()
        -- given
        local prepare = function()
            return true
        end

        -- when
        local options = config.setup({ languages = { java = { prepare = prepare } } })

        -- then
        assert.are.equal(prepare, options.languages.java.prepare)
    end)

    it("returns false for a language that is off and a table for the others", function()
        -- when
        config.setup({ languages = { go = false, python = { python_bin = "/py" } } })

        -- then
        assert.is_false(config.lang("go"))
        assert.are.same({ python_bin = "/py" }, config.lang("python"))
        assert.are.same({}, config.lang("rust"))
        assert.are.same({}, config.lang("zig"))
    end)

    it("replaces the options of an earlier setup", function()
        -- given
        config.setup({ languages = { go = false } })

        -- when
        config.setup({})

        -- then
        assert.are.same({}, config.lang("go"))
    end)

    it("does not change the defaults", function()
        -- when
        config.setup({ keys = { run_nearest = "x" }, languages = { java = { jvm_args = { "-Xmx1g" } } } })

        local untouched = config.setup()
        untouched.languages.java.jvm_args[1] = "-changed"
        untouched.languages.rust.extra = true

        -- then
        assert.are.equal("<leader>tt", config.defaults.keys.run_nearest)
        assert.are.equal(2, #config.defaults.languages.java.jvm_args)
        assert.are.equal("--enable-native-access=ALL-UNNAMED", config.defaults.languages.java.jvm_args[1])
        assert.is_nil(config.defaults.languages.rust.extra)
    end)

    it("warns about option values of a wrong type", function()
        -- when
        config.setup({ keys = "no" })
        config.setup({ keys = { nope = "x", stop = 1 } })
        config.setup({ languages = { java = 1 } })

        -- then
        local messages = vim.tbl_map(function(n)
            return n.message
        end, state.notifications)
        table.sort(messages)
        assert.are.same({
            "poly-test: key `stop` must be a string or false",
            "poly-test: option `keys` must be false or a table",
            "poly-test: option `languages.java` must be false or a table",
            "poly-test: unknown key action `nope`",
        }, messages)
    end)
end)

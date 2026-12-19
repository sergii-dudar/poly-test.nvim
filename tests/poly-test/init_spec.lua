local helper = require("reef.spec_helper")
local support = require("poly-test.support")
local test_types = require("poly-test.test-type")

describe("poly-test", function()
    local poly
    local state
    local runs
    local calls

    --- The keymap of a lhs, set by setup().
    local function key(lhs)
        for _, k in ipairs(state.keymaps) do
            if k.lhs == lhs then
                return k
            end
        end
    end

    --- Run `:PolyTest` with the given arguments.
    local function command(args, bang)
        state.user_commands.PolyTest.callback({ fargs = vim.split(args, " "), bang = bang == true })
    end

    before_each(function()
        _, state = helper.reset_vim()
        support.extend_vim()
        runs, calls = {}, {}
        helper.stub_module("poly-test.async", {
            run = function(fn)
                fn()
            end,
        })
        helper.stub_module("poly-test.run", {
            run = function(ctx)
                table.insert(runs, ctx)
            end,
            run_last = function()
                table.insert(calls, "run_last")
            end,
            toggle_debug = function()
                table.insert(calls, "toggle_debug")
            end,
            stop = function()
                table.insert(calls, "stop")
            end,
        })
        local core = {}
        for _, name in ipairs({
            "show_test_output",
            "hide_test_output",
            "load_existing",
            "open_tree_view",
            "toggle_open_tree_view_on_finish",
        }) do
            core[name] = function()
                table.insert(calls, name)
            end
        end
        helper.stub_module("poly-test.report", core)
        helper.reload("poly-test.config")
        helper.reload("poly-test.lang").register(support.toy())
        vim.bo.filetype = "toy"
        poly = helper.reload("poly-test")
    end)

    after_each(function()
        _G.Snacks = nil
        helper.clear_stub_modules({
            "poly-test",
            "poly-test.async",
            "poly-test.run",
            "poly-test.report",
            "poly-test.config",
            "poly-test.lang",
        })
    end)

    describe("setup", function()
        it("sets the 19 default keys in normal mode with the descriptions of the Neovim config", function()
            -- when
            poly.setup()

            -- then
            assert.are.equal(19, #state.keymaps)
            assert.are.equal("Run Current Test", key("<leader>tt").opts.desc)
            assert.are.equal("Debug Current Test", key("<leader>td").opts.desc)
            assert.are.equal("Toggle Debug of Last Test Cmd", key("<leader>tD").opts.desc)
            assert.are.equal("Debug File Tests", key("<leader>tF").opts.desc)
            assert.are.equal("Re-Run Last", key("<leader>tl").opts.desc)
            assert.are.equal("Tests diagnostics picker", key("<leader>txd").opts.desc)
            for _, k in ipairs(state.keymaps) do
                assert.are.equal("n", k.mode)
                assert.is_true(k.opts.silent)
            end
        end)

        it("sets no key with keys = false and skips a key that is false", function()
            -- when
            poly.setup({ keys = false })
            local none = #state.keymaps
            state.keymaps = {}
            poly.setup({ keys = { stop = false, run_file = "<leader>xf" } })

            -- then
            assert.are.equal(0, none)
            assert.are.equal(18, #state.keymaps)
            assert.is_nil(key("<leader>ts"))
            assert.are.equal("Run File Tests", key("<leader>xf").opts.desc)
        end)

        it("sets no key for an empty key string", function()
            -- when
            poly.setup({ keys = { run_nearest = "" } })

            -- then
            assert.are.equal(18, #state.keymaps)
            assert.is_nil(key(""))
        end)

        it("creates :PolyTest and loads no run or report module", function()
            -- given
            package.loaded["poly-test.run"] = nil
            package.loaded["poly-test.report"] = nil
            package.preload["poly-test.run"] = function()
                error("loaded at setup")
            end

            -- when
            poly.setup()
            package.preload["poly-test.run"] = nil

            -- then
            assert.is_truthy(state.user_commands.PolyTest)
            assert.is_true(state.user_commands.PolyTest.opts.bang)
            assert.is_nil(package.loaded["poly-test.run"])
            assert.is_nil(package.loaded["poly-test.report"])
        end)
    end)

    describe("keys", function()
        before_each(function()
            poly.setup()
        end)

        it("start runs with the test type and debug flag of the action", function()
            -- when
            key("<leader>tt").rhs()
            key("<leader>tF").rhs()
            key("<leader>tP").rhs()
            key("<leader>tm").rhs()
            key("<leader>tM").rhs()
            key("<leader>ta").rhs()

            -- then
            assert.are.same({
                { test_type = test_types.CURRENT_TEST },
                { test_type = test_types.FILE_TESTS, is_debug = true },
                { test_type = test_types.CURRENT_PARAMETRIZED_NUM_TEST, is_debug = true },
                { test_type = test_types.SELECTED_MODULES_TESTS },
                { test_type = test_types.ALL_MODULES_TESTS },
                { test_type = test_types.ALL_TESTS },
            }, runs)
        end)

        it("call the rerun, the debug toggle, the stop and the report actions", function()
            -- when
            for _, lhs in ipairs({
                "<leader>tl",
                "<leader>tD",
                "<leader>ts",
                "<leader>to",
                "<leader>tO",
                "<leader>tL",
                "<leader>tv",
                "<leader>tV",
            }) do
                key(lhs).rhs()
            end

            -- then
            assert.are.same({
                "run_last",
                "toggle_debug",
                "stop",
                "show_test_output",
                "hide_test_output",
                "load_existing",
                "open_tree_view",
                "toggle_open_tree_view_on_finish",
            }, calls)
        end)
    end)

    describe(":PolyTest", function()
        before_each(function()
            poly.setup()
        end)

        it("runs a test type, and debugs it with a bang", function()
            -- when
            command("nearest")
            command("file", true)
            command("dir")
            command("all_modules")

            -- then
            assert.are.same({
                { test_type = test_types.CURRENT_TEST },
                { test_type = test_types.FILE_TESTS, is_debug = true },
                { test_type = test_types.ALL_DIR_TESTS },
                { test_type = test_types.ALL_MODULES_TESTS },
            }, runs)
        end)

        it("gives the iteration index to the Java language", function()
            -- given
            local nums = {}
            require("poly-test.lang").register(support.toy({
                id = "java",
                filetypes = { "java" },
                set_param_num = function(n)
                    table.insert(nums, n)
                end,
            }))

            -- when
            command("param_num 3")

            -- then
            assert.are.same({ "3" }, nums)
        end)

        it("warns about an unknown subcommand", function()
            -- when
            command("nope")

            -- then
            assert.are.equal("poly-test: unknown subcommand: nope", state.notifications[1].message)
            assert.are.same({}, runs)
        end)

        it("completes the subcommands only as the first argument", function()
            -- given
            local complete = state.user_commands.PolyTest.opts.complete

            -- when
            local all = complete("al", "PolyTest al")
            local second = complete("", "PolyTest file ")

            -- then
            assert.are.same({ "all", "all_modules" }, all)
            assert.are.same({}, second)
        end)
    end)

    describe("a filetype without an enabled language", function()
        before_each(function()
            poly.setup()
            vim.bo.filetype = "help"
        end)

        it("warns once for each report action and calls nothing, but hides the output from any buffer", function()
            -- when
            poly.show_output()
            poly.load_report()
            poly.open_view()
            poly.trouble()
            poly.diagnostics()
            poly.hide_output()

            -- then
            local messages = vim.tbl_map(function(n)
                return n.message
            end, state.notifications)
            assert.are.same({
                "poly-test: show output not supported for filetype: help",
                "poly-test: load existing report not supported for filetype: help",
                "poly-test: tree view not supported for filetype: help",
                "poly-test: trouble diagnostics not supported for filetype: help",
                "poly-test: diagnostics picker not supported for filetype: help",
            }, messages)
            assert.are.same({ "hide_test_output" }, calls)
            assert.are.same({}, state.commands)
        end)
    end)

    it("toggles the Trouble mode of the language of the buffer", function()
        -- given
        vim.fn.exists = function(name)
            return name == ":Trouble" and 2 or 0
        end

        -- when
        poly.trouble()

        -- then
        assert.are.same({ "Trouble poly_test_toy toggle" }, state.commands)
    end)

    it("warns without trouble.nvim and runs no command", function()
        -- given
        vim.fn.exists = function()
            return 0
        end

        -- when
        poly.trouble()

        -- then
        assert.are.same({}, state.commands)
        assert.are.equal("poly-test: trouble.nvim is not installed", state.notifications[1].message)
        assert.are.equal(vim.log.levels.WARN, state.notifications[1].level)
    end)

    it("opens the diagnostics picker filtered on the diagnostic source of the language", function()
        -- given
        local opts
        _G.Snacks = {
            picker = {
                diagnostics = function(o)
                    opts = o
                end,
            },
        }

        -- when
        poly.diagnostics()

        -- then
        assert.is_true(opts.filter.filter({ item = { source = "toy" } }))
        assert.is_false(opts.filter.filter({ item = { source = "junit" } }))
    end)
end)

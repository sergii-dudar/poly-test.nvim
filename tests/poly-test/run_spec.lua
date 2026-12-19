local helper = require("reef.spec_helper")
local support = require("poly-test.support")
local test_types = require("poly-test.test-type")

describe("poly-test.run", function()
    local run
    local state
    local overseer
    local dap
    local toy

    --- The component names of a task spec.
    local function names(spec)
        return vim.tbl_map(function(c)
            return type(c) == "table" and c[1] or c
        end, spec.components)
    end

    before_each(function()
        _, state = helper.reset_vim()
        support.extend_vim()
        overseer = support.overseer()
        dap = support.dap()
        helper.stub_module("overseer", overseer)
        helper.stub_module("dap", dap)
        helper.stub_module("dapui", {
            close = function()
                table.insert(state.dap_calls, "dapui.close")
            end,
        })
        helper.stub_module("reef.window", support.window())
        helper.stub_module("reef.log", support.log())
        helper.stub_module("poly-test.async", {
            run = function(fn)
                fn()
            end,
        })
        helper.reload("poly-test.config").setup({})
        helper.reload("poly-test.lang")
        toy = support.toy()
        require("poly-test.lang").register(toy)
        vim.bo.filetype = "toy"
        state.buffer_names[0] = "/repo/src/calc_test.toy"
        run = helper.reload("poly-test.run")
    end)

    after_each(function()
        helper.clear_stub_modules({
            "overseer",
            "dap",
            "dapui",
            "reef.window",
            "reef.log",
            "poly-test.async",
            "poly-test.config",
            "poly-test.lang",
            "poly-test.run",
        })
    end)

    describe("task_spec", function()
        it("builds a run task with the report component first", function()
            -- given
            local context =
                { test_type = test_types.FILE_TESTS, report_scope = { kind = "file", path = "/repo/a.toy" } }

            -- when
            local spec = run.task_spec(toy, context, { cmd = { "toy" }, report_dir = "/r" }, "toy")

            -- then
            assert.are.equal("RUN_TESTS", spec.name)
            assert.are.same({ "toy" }, spec.cmd)
            assert.are.same({
                {
                    "poly_test.report",
                    report_dir = "/r",
                    filetype = "toy",
                    scope = { kind = "file", path = "/repo/a.toy" },
                    test_type = test_types.FILE_TESTS,
                },
                "on_exit_set_status",
            }, spec.components)
            assert.is_nil(spec.env)
            assert.is_nil(spec.cwd)
        end)

        it("adds the debug attach component to a debug task", function()
            -- when
            local spec = run.task_spec(
                toy,
                { test_type = 2, is_debug = true },
                { cmd = { "x" }, report_dir = "/r" },
                "toy"
            )

            -- then
            assert.are.equal("DEBUG_TESTS", spec.name)
            assert.are.same({ "poly_test.report", "on_exit_set_status", "poly_test.dap_attach" }, names(spec))
            assert.are.equal("toy", spec.components[3].filetype)
        end)

        it("gives an abort command no report component", function()
            -- when
            local spec = run.task_spec(
                toy,
                { test_type = 2 },
                { cmd = { "echo", "nothing to run" }, report_dir = "/r" },
                "toy"
            )

            -- then
            assert.are.same({ "on_exit_set_status" }, names(spec))
        end)

        it("uses the quickfix components without any report dir", function()
            -- given
            toy.get_test_report_dir = nil

            -- when
            local spec = run.task_spec(toy, { test_type = 2 }, { cmd = { "x" } }, "toy")

            -- then
            assert.are.same({ "on_output_quickfix", "on_result_diagnostics", "on_exit_set_status" }, names(spec))
            assert.is_true(spec.components[1].set_diagnostics)
        end)

        it("falls back to the report dir of a loaded report without get_run_report_dir", function()
            -- when
            local spec = run.task_spec(toy, { test_type = 2 }, { cmd = { "x" } }, "toy")

            -- then
            assert.are.equal("poly_test.report", spec.components[1][1])
            assert.are.equal("/toy/report-loaded", spec.components[1].report_dir)
        end)

        it("takes the report dir of the language when the command has none", function()
            -- given
            toy.get_run_report_dir = function()
                return "/toy/run-dir"
            end

            -- when
            local spec = run.task_spec(toy, { test_type = 2 }, { cmd = { "x" } }, "toy")

            -- then
            assert.are.equal("/toy/run-dir", spec.components[1].report_dir)
        end)

        it("keeps the exact scope of the language and adds the file of the key press", function()
            -- given
            local context = { test_type = 2, report_scope = { kind = "file", path = "/repo/a.toy" } }
            local exact = { kind = "container", container = "Calc", member = "adds" }

            -- when
            local spec = run.task_spec(toy, context, { cmd = { "x" }, report_dir = "/r", scope = exact }, "toy")

            -- then
            assert.are.same(
                { kind = "container", container = "Calc", member = "adds", path = "/repo/a.toy" },
                spec.components[1].scope
            )
        end)

        it("sets the cwd of the command and the env of the option, but no empty env", function()
            -- given
            require("poly-test.config").setup({
                languages = {
                    toy = {
                        env = function(ctx)
                            return { A = tostring(ctx.test_type) }
                        end,
                    },
                },
            })

            -- when
            local spec = run.task_spec(toy, { test_type = 2 }, { cmd = { "x" }, cwd = "/work" }, "toy")
            require("poly-test.config").setup({
                languages = {
                    toy = {
                        env = function()
                            return {}
                        end,
                    },
                },
            })
            local without = run.task_spec(toy, { test_type = 2 }, { cmd = { "x" } }, "toy")

            -- then
            assert.are.equal("/work", spec.cwd)
            assert.are.same({ A = "2" }, spec.env)
            assert.is_nil(without.env)
        end)
    end)

    describe("run", function()
        it("warns for a filetype without a language and does nothing else", function()
            -- given
            vim.bo.filetype = "help"

            -- when
            run.run({ test_type = test_types.FILE_TESTS })

            -- then
            assert.are.equal("poly-test: test runner is not configured for: help", state.notifications[1].message)
            assert.are.same({}, state.events)
            assert.are.same({}, state.tasks)
        end)

        it("stops at the guard of the language before any event", function()
            -- given
            toy.can_test = function()
                return false, "✋ not a test"
            end

            -- when
            run.run({ test_type = test_types.CURRENT_TEST })

            -- then
            assert.are.equal("✋ not a test", state.notifications[1].message)
            assert.are.same({}, state.events)
            assert.are.same({}, state.tasks)
        end)

        it("fires Prepare, then Start, then starts the task and opens the output without focus", function()
            -- when
            run.run({ test_type = test_types.FILE_TESTS })

            -- then
            assert.are.same({ "PolyTestPrepare", "PolyTestStart" }, support.event_names())
            assert.are.same(
                { test_type = test_types.FILE_TESTS, is_debug = false, filetype = "toy" },
                state.events[1].data
            )
            assert.are.equal(1, #state.tasks)
            assert.are.same({ "start" }, state.tasks[1].calls)
            assert.are.equal("RUN_TESTS", state.tasks[1].spec.name)
            assert.are.same({ { "open", { enter = false } } }, state.overseer_calls)
            assert.are.same({ "save_position", "preserve_cursor" }, state.window_calls)
        end)

        it("gives the language the file scope of the key press", function()
            -- when
            run.run({ test_type = test_types.CURRENT_TEST })
            run.run({ test_type = test_types.ALL_DIR_TESTS })
            run.run({ test_type = test_types.ALL_DIR_TESTS, package_name = "com.acme" })
            run.run({ test_type = test_types.ALL_TESTS })

            -- then
            assert.are.same({ kind = "file", path = "/repo/src/calc_test.toy" }, state.toy_builds[1].report_scope)
            assert.are.same({ kind = "dir", path = "/repo/src" }, state.toy_builds[2].report_scope)
            assert.is_nil(state.toy_builds[3].report_scope)
            assert.is_nil(state.toy_builds[4].report_scope)
        end)

        it("stops after a failed prepare of the language: no Start event and no task", function()
            -- given
            toy.prepare_test_context = function()
                return false, "picker cancelled"
            end

            -- when
            run.run({ test_type = test_types.SELECTED_MODULES_TESTS })

            -- then
            assert.are.same({ "PolyTestPrepare" }, support.event_names())
            assert.are.same({}, state.tasks)
            assert.are.equal("picker cancelled", state.notifications[1].message)
        end)

        it("stops after a failed prepare option of the user", function()
            -- given
            require("poly-test.config").setup({
                languages = {
                    toy = {
                        prepare = function()
                            return false
                        end,
                    },
                },
            })

            -- when
            run.run({ test_type = test_types.FILE_TESTS })

            -- then
            assert.are.same({ "PolyTestPrepare" }, support.event_names())
            assert.are.same({}, state.tasks)
            assert.are.same({}, state.notifications)
        end)

        it("disposes only its own previous task before the prompts", function()
            -- given
            local other = overseer.new_task({ name = "other" })
            other:start()
            run.run({ test_type = test_types.FILE_TESTS })
            local first = state.tasks[2]
            vim.api.nvim_exec_autocmds("User", { pattern = "marker" })

            -- when
            run.run({ test_type = test_types.FILE_TESTS })

            -- then
            assert.are.same({ "start", "dispose:true" }, first.calls)
            assert.are.same({ "start" }, other.calls)
            assert.are.equal(3, #state.tasks)
        end)

        it("keeps one task when a second run starts during the prepare of the first", function()
            -- given: the prompts of the first run end after the whole second run
            local nested = false
            toy.prepare_test_context = function()
                if not nested then
                    nested = true
                    run.run({ test_type = test_types.FILE_TESTS })
                end
                return true
            end

            -- when
            run.run({ test_type = test_types.FILE_TESTS })

            -- then
            local running = vim.tbl_filter(function(t)
                return t:is_running()
            end, state.tasks)
            assert.are.equal(2, #state.tasks)
            assert.are.same({ "start", "dispose:true" }, state.tasks[1].calls)
            assert.are.same({ state.tasks[2] }, running)
            assert.are.equal(state.tasks[2], run.last().task)
        end)

        it("ends the DAP session of a running own task before it disposes the task", function()
            -- given
            run.run({ test_type = test_types.FILE_TESTS })
            dap.session_value = {}

            -- when
            run.run({ test_type = test_types.FILE_TESTS, is_debug = true })

            -- then
            assert.are.same("terminate", state.dap_calls[1])
            assert.are.same({ "start", "dispose:true" }, state.tasks[1].calls)
        end)

        it("launches a direct DAP debug run without a task and closes the task list", function()
            -- given
            local launched
            toy.dap_launch_test = function(ctx)
                launched = ctx
            end

            -- when
            run.run({ test_type = test_types.CURRENT_TEST, is_debug = true })

            -- then
            assert.are.equal(test_types.CURRENT_TEST, launched.test_type)
            assert.are.same({}, state.tasks)
            assert.are.same({ "close" }, state.overseer_calls)
            assert.is_nil(run.last().task)
            assert.is_true(run.last().is_debug)
        end)

        it("runs a debug task without a direct launch and does not open the output", function()
            -- when
            run.run({ test_type = test_types.CURRENT_TEST, is_debug = true })

            -- then
            assert.are.equal("DEBUG_TESTS", state.tasks[1].spec.name)
            assert.are.same({ "close" }, state.overseer_calls)
        end)

        it("ends the previous own task before the prompts of the next run", function()
            -- given
            run.run({ test_type = test_types.FILE_TESTS })
            local first = state.tasks[1]
            local disposed_at_prompt
            toy.prepare_test_context = function()
                disposed_at_prompt = first:is_disposed()
                return true
            end

            -- when
            run.run({ test_type = test_types.FILE_TESTS })

            -- then
            assert.is_true(disposed_at_prompt)
        end)

        it("tells whether a run started that will give a report", function()
            -- when / then: no language for the filetype
            vim.bo.filetype = "none"
            assert.is_false(run.run({ test_type = test_types.FILE_TESTS }))

            -- a guard of the language
            vim.bo.filetype = "toy"
            toy.can_test = function()
                return false, "no test here"
            end
            assert.is_false(run.run({ test_type = test_types.CURRENT_TEST }))

            -- an abort command
            toy.can_test = nil
            toy.build_run_test_cmd = function()
                return { cmd = { "echo", "nothing to run" } }
            end
            assert.is_false(run.run({ test_type = test_types.FILE_TESTS }))

            -- a task that starts
            toy.build_run_test_cmd = function()
                return { cmd = { "toy" }, report_dir = "/toy/report" }
            end
            assert.is_true(run.run({ test_type = test_types.FILE_TESTS }))
        end)

        it("tells that a direct DAP debug run started only when the language returns true", function()
            -- given: a launch that gives a report at the end of its session
            toy.dap_launch_test = function()
                return true
            end

            -- when / then
            assert.is_true(run.run({ test_type = test_types.CURRENT_TEST, is_debug = true }))

            -- a failed launch, or a language with no report after a debug session, returns no value
            toy.dap_launch_test = function() end
            assert.is_false(run.run({ test_type = test_types.CURRENT_TEST, is_debug = true }))

            -- and: the run is the last run in the two cases (a toggle or a rerun of it stays possible)
            assert.is_true(run.last().is_debug)
            assert.is_nil(run.last().task)
        end)

        it("goes back to the place of the key press when the user moved during the prompts", function()
            -- given: the cursor is on line 5 at the key press, the prompts (a build) take a while
            state.valid_windows = { [100] = true }
            state.buffer_lines[1] = vim.split(string.rep("x\n", 29), "\n")
            state.cursor = { 5, 0 }
            vim.deep_equal = function(a, b)
                return a[1] == b[1] and a[2] == b[2]
            end
            local built_on
            toy.prepare_test_context = function()
                state.cursor = { 20, 0 } -- the user moves
                return true
            end
            toy.build_run_test_cmd = function()
                built_on = vim.api.nvim_win_get_cursor(0)[1]
                return { cmd = { "toy" }, report_dir = "/toy/report" }
            end

            -- when
            run.run({ test_type = test_types.CURRENT_TEST })

            -- then
            assert.are.equal(5, built_on)
            assert.are.same({ 5, 0 }, state.cursor)
            assert.is_truthy(vim.tbl_contains(state.commands, "normal! m'"))
        end)

        it("leaves the cursor alone for a toggle of the last test", function()
            -- given
            state.valid_windows = { [100] = true }
            state.cursor = { 5, 0 }
            vim.deep_equal = function(a, b)
                return a[1] == b[1] and a[2] == b[2]
            end
            run.run({ test_type = test_types.FILE_TESTS })
            toy.prepare_test_context = function()
                state.cursor = { 20, 0 }
                return true
            end

            -- when
            run.run({ test_type = test_types.TOGGLE_LAST_DEBUG })

            -- then
            assert.are.same({ 20, 0 }, state.cursor)
        end)

        it(
            "runs a toggle of the last test in the language of the last run, from a buffer of another filetype",
            function()
                -- given
                run.run({ test_type = test_types.CURRENT_TEST })
                vim.bo.filetype = "markdown"

                -- when
                run.toggle_debug()

                -- then
                assert.are.equal(2, #state.toy_builds)
                assert.are.equal(test_types.TOGGLE_LAST_DEBUG, state.toy_builds[2].test_type)
                assert.are.same({}, state.notifications)
            end
        )

        it("ends a live DAP session before a direct DAP debug run", function()
            -- given
            dap.session_value = {}
            toy.dap_launch_test = function()
                table.insert(state.dap_calls, "launch")
            end

            -- when
            run.run({ test_type = test_types.CURRENT_TEST, is_debug = true })

            -- then
            assert.are.same({ "terminate", "dapui.close", "launch" }, state.dap_calls)
        end)

        it("gives the env hook of the language options to a direct DAP debug run", function()
            -- given
            local launched
            toy.dap_launch_test = function(ctx)
                launched = ctx
            end
            require("poly-test.config").setup({
                languages = {
                    toy = {
                        env = function(ctx)
                            return { DB_URL = "x", TYPE = tostring(ctx.test_type) }
                        end,
                    },
                },
            })

            -- when
            run.run({ test_type = test_types.CURRENT_TEST, is_debug = true })

            -- then
            assert.are.same({ DB_URL = "x", TYPE = tostring(test_types.CURRENT_TEST) }, launched.env)
        end)

        it("gives no env to a direct DAP debug run when the hook returns an empty table", function()
            -- given
            local launched
            toy.dap_launch_test = function(ctx)
                launched = ctx
            end
            require("poly-test.config").setup({
                languages = {
                    toy = {
                        env = function()
                            return {}
                        end,
                    },
                },
            })

            -- when
            run.run({ test_type = test_types.CURRENT_TEST, is_debug = true })

            -- then
            assert.is_nil(launched.env)
        end)

        it("ends a live DAP session before a normal run", function()
            -- given
            dap.session_value = {}

            -- when
            run.run({ test_type = test_types.FILE_TESTS })

            -- then
            assert.are.same({ "terminate", "dapui.close" }, state.dap_calls)
        end)
    end)

    describe("run_last", function()
        it("warns when there is no test run yet", function()
            -- when
            run.run_last()

            -- then
            assert.are.equal("poly-test: No last test run", state.notifications[1].message)
        end)

        it("restarts the same task with no prompt, no event and opens the output", function()
            -- given
            run.run({ test_type = test_types.FILE_TESTS })
            state.events, state.overseer_calls, state.toy_builds = {}, {}, {}

            -- when
            run.run_last()

            -- then
            assert.are.same({ "run_action 1 restart", { "open", { enter = false } } }, state.overseer_calls)
            assert.are.same({}, state.events)
            assert.are.same({}, state.toy_builds)
            assert.are.equal(1, #state.tasks)
        end)

        it("ends the DAP session before it restarts a debug task, and opens no output", function()
            -- given
            run.run({ test_type = test_types.CURRENT_TEST, is_debug = true })
            state.overseer_calls = {}

            -- when
            run.run_last()

            -- then
            assert.are.same({ "terminate" }, state.dap_calls)
            assert.are.same({ "run_action 1 restart" }, state.overseer_calls)
        end)

        it("warns when the last task is gone and restarts nothing", function()
            -- given
            run.run({ test_type = test_types.FILE_TESTS })
            state.tasks[1]:dispose(true)
            state.overseer_calls = {}

            -- when
            run.run_last()

            -- then
            assert.are.equal("poly-test: No last test task", state.notifications[1].message)
            assert.are.same({}, state.overseer_calls)
        end)

        it("launches the last direct DAP debug run again through TOGGLE_LAST_DEBUG", function()
            -- given
            local launched = {}
            toy.dap_launch_test = function(ctx)
                table.insert(launched, ctx)
            end
            run.run({ test_type = test_types.CURRENT_TEST, is_debug = true })

            -- when
            run.run_last()

            -- then
            assert.are.equal(2, #launched)
            assert.are.equal(test_types.TOGGLE_LAST_DEBUG, launched[2].test_type)
            assert.is_true(launched[2].is_debug)
        end)
    end)

    describe("toggle_debug", function()
        it("warns when there is no test run yet", function()
            -- when
            run.toggle_debug()

            -- then
            assert.are.equal("No previous test run to toggle debug for", state.notifications[1].message)
        end)

        it("runs the last test again with the inverted debug flag", function()
            -- given
            run.run({ test_type = test_types.CURRENT_TEST })

            -- when
            run.toggle_debug()
            run.toggle_debug()

            -- then
            assert.are.equal(test_types.TOGGLE_LAST_DEBUG, state.toy_builds[2].test_type)
            assert.is_true(state.toy_builds[2].is_debug)
            assert.are.equal(test_types.TOGGLE_LAST_DEBUG, state.toy_builds[3].test_type)
            assert.is_false(state.toy_builds[3].is_debug)
        end)
    end)

    describe("stop", function()
        it("stops the running own task first", function()
            -- given
            run.run({ test_type = test_types.FILE_TESTS })
            dap.session_value = {}

            -- when
            run.stop()

            -- then
            assert.are.same({ "start", "stop" }, state.tasks[1].calls)
            assert.are.same({}, state.dap_calls)
        end)

        it("ends the DAP session when the own task has finished", function()
            -- given
            run.run({ test_type = test_types.FILE_TESTS })
            state.tasks[1].status = "SUCCESS"
            dap.session_value = {}

            -- when
            run.stop()

            -- then
            assert.are.same({ "start" }, state.tasks[1].calls)
            assert.are.same({ "terminate" }, state.dap_calls)
        end)

        it("ends the DAP session when no own task runs", function()
            -- given
            dap.session_value = {}

            -- when
            run.stop()

            -- then
            assert.are.same({ "terminate" }, state.dap_calls)
        end)

        it("warns when nothing runs", function()
            -- when
            run.stop()

            -- then
            assert.are.equal("poly-test: No running test", state.notifications[1].message)
        end)
    end)

    it("opens the task list between a save and a restore of the cursor view", function()
        -- when
        run.open_output()

        -- then
        assert.are.same({ { "open", nil } }, state.overseer_calls)
        assert.are.same({ "save_position", "preserve_cursor" }, state.window_calls)
    end)
end)

local test_types = require("poly-test.test-type")
local helper = require("reef.spec_helper")
local support = require("poly-test.support")

describe("poly-test.lang.rust.cargo", function()
    local cargo_test
    local original_execute
    local original_popen
    local old_task
    local nextest_exit_code
    local metadata

    local function popen_with_metadata()
        return function()
            return {
                read = function()
                    return metadata
                end,
                close = function() end,
            }
        end
    end

    before_each(function()
        helper.reset_vim()
        original_execute = os.execute
        original_popen = io.popen
        old_task = _G.task
        nextest_exit_code = 0
        metadata = '{"workspace_root":"/repo/rust","packages":[],"workspace_members":[]}'

        _G.task = {
            test_type = {
                ALL_TESTS = "ALL_TESTS",
                ALL_MODULES_TESTS = "ALL_MODULES_TESTS",
                SELECTED_MODULES_TESTS = "SELECTED_MODULES_TESTS",
                ALL_DIR_TESTS = "ALL_DIR_TESTS",
                FILE_TESTS = "FILE_TESTS",
                CURRENT_TEST = "CURRENT_TEST",
                CURRENT_PARAMETRIZED_NUM_TEST = "CURRENT_PARAMETRIZED_NUM_TEST",
                TOGGLE_LAST_DEBUG = "TOGGLE_LAST_DEBUG",
            },
        }

        os.execute = function()
            return nextest_exit_code
        end
        io.popen = popen_with_metadata()
        vim.fn.json_decode = function()
            return {
                workspace_root = "/repo/rust",
                packages = {},
                workspace_members = {},
            }
        end
        vim.fn.filereadable = function()
            return 1
        end

        helper.stub_module("poly-test.async", {
            multi_select = function(items)
                return items
            end,
            run = function(callback)
                callback()
            end,
        })
        helper.stub_module("reef.lsp", {
            get_client_by_name = function()
                return nil
            end,
        })

        cargo_test = helper.reload("poly-test.lang.rust.cargo")
    end)

    after_each(function()
        os.execute = original_execute
        io.popen = original_popen
        _G.task = old_task
        helper.clear_stub_modules({
            "poly-test.lang.rust.cargo",
            "reef.lsp",
            "poly-test.async",
        })
    end)

    it("builds a workspace nextest command for all Rust tests", function()
        -- given
        local context = { test_type = test_types.ALL_TESTS }

        -- when
        local result = cargo_test.build_run_test_cmd(context)

        -- then
        assert.are.same({
            "cargo",
            "nextest",
            "run",
            "--tool-config-file",
            "poly-test:/tmp/nvim-test-cache/poly-test/nextest.toml",
            "--no-fail-fast",
            "--workspace",
        }, result.cmd)
        assert.are.equal("/repo/rust/target/nextest/default", result.report_dir)
    end)

    it("returns an abort command when cargo-nextest is unavailable", function()
        -- given
        nextest_exit_code = 1
        cargo_test = helper.reload("poly-test.lang.rust.cargo")

        -- when
        local result = cargo_test.build_run_test_cmd({ test_type = test_types.ALL_TESTS })

        -- then
        assert.are.same({ "echo", "cargo-nextest not installed; aborting." }, result.cmd)
    end)

    it("runs the preselected packages in one nextest command with the report dir of the workspace", function()
        -- given
        local context = {
            test_type = test_types.SELECTED_MODULES_TESTS,
            selected_packages = {
                { name = "crate-a", path = "/repo/rust/crate-a" },
                { name = "crate-b", path = "/repo/rust/crate-b" },
            },
        }

        -- when
        local result = cargo_test.build_run_test_cmd(context)

        -- then
        assert.are.same({
            "cargo",
            "nextest",
            "run",
            "--tool-config-file",
            "poly-test:/tmp/nvim-test-cache/poly-test/nextest.toml",
            "--no-fail-fast",
            "-p",
            "crate-a",
            "-p",
            "crate-b",
        }, result.cmd)
        assert.are.equal("/repo/rust/target/nextest/default", result.report_dir)
    end)

    it("reads the report of a member crate in the target dir of the workspace", function()
        -- given: the current file is in the member crate crates/my-crate
        vim.fn.expand = function()
            return "/repo/rust/crates/my-crate/src/lib.rs"
        end
        vim.fs.find = function()
            return { "/repo/rust/crates/my-crate/Cargo.toml" }
        end

        -- when
        local result = cargo_test.build_run_test_cmd({ test_type = test_types.ALL_DIR_TESTS })

        -- then
        assert.are.same({ "-p", "my-crate" }, { result.cmd[#result.cmd - 1], result.cmd[#result.cmd] })
        assert.are.equal("/repo/rust/target/nextest/default", result.report_dir)
    end)

    describe("runnables of rust-analyzer", function()
        local function runnable(cargo_args, executable_args)
            return {
                kind = "cargo",
                args = { cargoArgs = cargo_args, executableArgs = executable_args, cwd = "/repo/rust/crate-a" },
            }
        end

        it("never selects a doctest runnable, which nextest cannot run", function()
            -- given
            local pick_runnable = support.local_value(cargo_test, "pick_runnable")
            local doctest = runnable({ "test", "--doc", "--package", "crate-a" }, { "add", "--exact" })
            local test = runnable({ "test", "--package", "crate-a", "--lib" }, { "tests::adds", "--exact" })

            -- when
            local picked = pick_runnable({ doctest, test }, function()
                return true
            end)

            -- then
            assert.are.equal(test, picked)
        end)

        it("runs an ignored test: --include-ignored becomes --run-ignored all, --ignored becomes only", function()
            -- given
            local to_cmd = support.local_value(cargo_test, "runnable_to_nextest_cmd")

            -- when
            local all = to_cmd(runnable({ "test", "--lib" }, { "tests::slow", "--exact", "--include-ignored" }))
            local only = to_cmd(runnable({ "test", "--lib" }, { "tests::slow", "--ignored" }))

            -- then
            assert.are.same({ "--run-ignored", "all" }, { all[8], all[9] })
            assert.are.same({ "-E", "test(=tests::slow)" }, { all[10], all[11] })
            assert.are.same({ "--run-ignored", "only" }, { only[8], only[9] })
        end)

        it("debugs in the package folder and builds the test binary without blocking Neovim", function()
            -- given: a toggle of the last test (its runnable is kept)
            local calls = {}
            helper.stub_module("poly-test.async", {
                run = function(fn)
                    fn()
                end,
                system = function(cmd, opts)
                    table.insert(calls, { cmd = cmd, cwd = opts.cwd })
                    return { stdout = "artifact" }
                end,
            })
            helper.stub_module("nio", { scheduler = function() end })
            local launched
            helper.stub_module("dap", {
                run = function(config)
                    launched = config
                end,
            })
            cargo_test = helper.reload("poly-test.lang.rust.cargo")
            vim.fn.json_decode = function()
                return {
                    reason = "compiler-artifact",
                    executable = "/repo/rust/target/debug/deps/t-1",
                    profile = { test = true },
                }
            end
            local r = runnable({ "test", "--package", "crate-a", "--lib" }, { "tests::adds", "--exact" })
            r.args.workspaceRoot = "/repo/rust"
            support.local_value(cargo_test, "state").last = { kind = "runnable", runnable = r }

            -- when
            cargo_test.dap_launch_test({ test_type = test_types.TOGGLE_LAST_DEBUG })

            -- then
            assert.are.equal(1, #calls)
            assert.are.equal("/repo/rust", calls[1].cwd)
            assert.are.same(
                { "cargo", "test", "--package", "crate-a", "--lib", "--no-run", "--message-format=json" },
                calls[1].cmd
            )
            assert.are.equal("/repo/rust/target/debug/deps/t-1", launched.program)
            assert.are.equal("/repo/rust/crate-a", launched.cwd)
            helper.clear_stub_modules({ "nio", "dap" })
        end)
    end)
end)

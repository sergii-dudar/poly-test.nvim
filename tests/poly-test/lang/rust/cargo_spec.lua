local test_types = require("poly-test.test-type")
local helper = require("reef.spec_helper")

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
            "copilot-cli:/tmp/nvim-test-cache/poly-test/nextest.toml",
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
            "copilot-cli:/tmp/nvim-test-cache/poly-test/nextest.toml",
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
end)

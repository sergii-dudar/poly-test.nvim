local test_types = require("poly-test.test-type")
local helper = require("reef.spec_helper")
local support = require("poly-test.support")

describe("poly-test.lang.go.go-test", function()
    local go_test
    local original_execute
    local original_popen
    local old_task
    local go_exit_code
    local gomod_path

    local function popen_with_gomod()
        return function()
            return {
                read = function()
                    return gomod_path .. "\n"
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
        go_exit_code = 0
        gomod_path = "/repo/go-service/go.mod"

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
            return go_exit_code
        end
        io.popen = popen_with_gomod()

        helper.stub_module("poly-test.async", {
            multi_select = function(items)
                return items
            end,
        })

        go_test = helper.reload("poly-test.lang.go.go-test")
    end)

    after_each(function()
        os.execute = original_execute
        io.popen = original_popen
        _G.task = old_task
        helper.clear_stub_modules({
            "poly-test.lang.go.go-test",
            "poly-test.async",
        })
    end)

    it("builds a go test JSON command for all packages in the module", function()
        -- given
        local context = { test_type = test_types.ALL_TESTS }

        -- when
        local result = go_test.build_run_test_cmd(context)

        -- then
        assert.are.equal("/tmp/nvim-test-cache/poly-test/go/repo_go-service", result.report_dir)
        assert.are.equal("bash", result.cmd[1])
        assert.are.equal("-c", result.cmd[2])
        assert.matches("go' 'test' '%-json", result.cmd[3])
        assert.matches("'%.%/%.%.%.", result.cmd[3])
        assert.matches("go%-test%.json", result.cmd[3])
    end)

    it("returns an abort command when the Go binary is unavailable", function()
        -- given
        go_exit_code = 1
        go_test = helper.reload("poly-test.lang.go.go-test")

        -- when
        local result = go_test.build_run_test_cmd({ test_type = test_types.ALL_TESTS })

        -- then
        assert.are.same({ "echo", "go binary not found; aborting." }, result.cmd)
    end)

    it("returns nil report directory outside a Go module", function()
        -- given
        gomod_path = "/dev/null"
        go_test = helper.reload("poly-test.lang.go.go-test")

        -- when
        local report_dir = go_test.get_test_report_dir()

        -- then
        assert.is_nil(report_dir)
    end)

    it("runs a toggle of the last test in the module of that test, not of the current buffer", function()
        -- given: the last test is in the module /m1; the current buffer is in another module
        support.local_value(go_test, "state").last = {
            kind = "single",
            pkg_pattern = "./calc",
            run_regex = "^TestAdd$",
            module_root = "/m1",
            pkg_dir = "/m1/calc",
        }
        local resolve_cmd = support.local_value(go_test, "resolve_cmd")
        local report_dir_for = support.local_value(go_test, "report_dir_for")

        -- when
        local cmd, report_dir = resolve_cmd({ test_type = test_types.TOGGLE_LAST_DEBUG })

        -- then
        assert.are.equal(report_dir_for("/m1"), report_dir)
        assert.matches("^cd '?/m1'? ", cmd[3])
        assert.matches("TestAdd", cmd[3])
    end)
end)

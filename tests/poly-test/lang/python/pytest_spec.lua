local helper = require("reef.spec_helper")
local support = require("poly-test.support")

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

    it("gives the project root of the last test while a toggle of it builds", function()
        -- given: the last test is in /p1
        support.local_value(pytest, "state").last = { paths = { "/p1/tests/test_a.py" }, root = "/p1" }
        local with_toggle_root = support.local_value(pytest, "with_toggle_root")
        local toggle = require("poly-test.test-type").TOGGLE_LAST_DEBUG

        -- when
        local during = with_toggle_root({ test_type = toggle }, function()
            return pytest.project_root()
        end)
        local other = with_toggle_root({ test_type = require("poly-test.test-type").FILE_TESTS }, function()
            return pytest.project_root()
        end)

        -- then
        assert.are.equal("/p1", during)
        assert.are_not.equal("/p1", other)
        assert.are_not.equal("/p1", pytest.project_root())
    end)

    it("runs the folder of a tree view group (context.dir) for a directory run", function()
        -- when
        local selection = support.local_value(pytest, "resolve_test_paths")({
            test_type = require("poly-test.test-type").ALL_DIR_TESTS,
            dir = "/p/tests/unit",
        }, {})

        -- then
        assert.are.same({ "/p/tests/unit" }, selection)
    end)

    describe("a debug launch", function()
        local dap
        local toggle = require("poly-test.test-type").TOGGLE_LAST_DEBUG

        before_each(function()
            dap = support.dap()
            dap.listeners = { after = { event_terminated = {} } }
            helper.stub_module("dap", dap)
            -- the last test, so the launch needs no buffer and no Tree-sitter
            support.local_value(pytest, "state").last = { paths = { "/p1/tests/test_a.py" }, root = "/p1" }
        end)

        after_each(function()
            helper.clear_stub_modules({ "dap" })
        end)

        it("returns true after the launch, because its listener processes the report", function()
            -- given: python and pytest are present
            require("poly-test.config").setup({ languages = { python = { python_bin = "/venv/bin/python" } } })
            vim.fn.executable = function(path)
                return path == "/venv/bin/python" and 1 or 0
            end
            vim.fn.systemlist = function()
                return {}
            end
            vim.v = vim.v or {}
            vim.v.shell_error = 0

            -- when
            local launched = pytest.dap_launch_test({ test_type = toggle })

            -- then
            assert.is_true(launched)
            assert.are.equal("Pytest: Debug test", vim._test_state.dap_calls[1].run.name)
            assert.is_function(dap.listeners.after.event_terminated["python-test-report-reload"])
        end)

        it("returns no value when the launch does not start", function()
            -- given: no python interpreter
            vim.fn.executable = function()
                return 0
            end

            -- when
            local launched = pytest.dap_launch_test({ test_type = toggle })

            -- then
            assert.is_nil(launched)
            assert.are.same({}, vim._test_state.dap_calls)
        end)
    end)
end)

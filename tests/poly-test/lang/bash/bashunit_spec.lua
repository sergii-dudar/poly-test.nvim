local helper = require("reef.spec_helper")
local support = require("poly-test.support")

describe("poly-test.lang.bash.bashunit", function()
    local bashunit

    --- The local function `bash_path` of the module (an upvalue of dap_launch_test, at any depth).
    local function bash_path()
        local function find(fn, seen)
            if seen[fn] then
                return nil
            end
            seen[fn] = true
            for i = 1, 255 do
                local name, value = debug.getupvalue(fn, i)
                if not name then
                    return nil
                end
                if name == "bash_path" then
                    return value
                end
                if type(value) == "function" then
                    local found = find(value, seen)
                    if found then
                        return found
                    end
                end
            end
        end
        return find(bashunit.dap_launch_test, {})
    end

    before_each(function()
        helper.reset_vim()
        vim.fs.normalize = function(path)
            return (path:gsub("^~", "/home/me"):gsub("%$HOME", "/home/me"))
        end
        helper.reload("poly-test.config")
        bashunit = helper.reload("poly-test.lang.bash.bashunit")
    end)

    after_each(function()
        helper.clear_stub_modules({ "poly-test.config", "poly-test.lang.bash.bashunit" })
    end)

    it("expands ~ in the option bashunit_bin before it checks the binary", function()
        -- given
        require("poly-test.config").setup({ languages = { bash = { bashunit_bin = "~/bin/bashunit" } } })
        vim.fn.executable = function(path)
            return path == "/home/me/bin/bashunit" and 1 or 0
        end

        -- when
        local bin = bashunit.find_bashunit_bin()

        -- then
        assert.are.equal("/home/me/bin/bashunit", bin)
    end)

    describe("the bash of a debug run", function()
        it("takes the option bash_bin, expanded", function()
            -- given
            require("poly-test.config").setup({ languages = { bash = { bash_bin = "$HOME/nix/bin/bash" } } })

            -- then
            assert.are.equal("/home/me/nix/bin/bash", bash_path()())
        end)

        it("takes the bash on PATH without the option", function()
            -- given
            require("poly-test.config").setup({})
            vim.fn.exepath = function(name)
                return name == "bash" and "/usr/local/bin/bash" or ""
            end

            -- then
            assert.are.equal("/usr/local/bin/bash", bash_path()())
        end)

        it("takes /bin/bash without the option and without bash on PATH", function()
            -- given
            require("poly-test.config").setup({})
            vim.fn.exepath = function()
                return ""
            end

            -- then
            assert.are.equal("/bin/bash", bash_path()())
        end)
    end)

    it("gives the project root of the last test while a toggle of it builds", function()
        -- given: the last test is in /p1
        support.local_value(bashunit, "state").last = { paths = "/p1/tests/a_test.sh", root = "/p1" }
        local with_toggle_root = support.local_value(bashunit, "with_toggle_root")
        local toggle = require("poly-test.test-type").TOGGLE_LAST_DEBUG

        -- when
        local during = with_toggle_root({ test_type = toggle }, function()
            return bashunit.project_root()
        end)
        local other = with_toggle_root({ test_type = require("poly-test.test-type").FILE_TESTS }, function()
            return bashunit.project_root()
        end)

        -- then
        assert.are.equal("/p1", during)
        assert.are_not.equal("/p1", other)
        assert.are_not.equal("/p1", bashunit.project_root())
    end)

    it("runs the folder of a tree view group (context.dir) for a directory run", function()
        -- when
        local selection = support.local_value(bashunit, "resolve_test_selection")({
            test_type = require("poly-test.test-type").ALL_DIR_TESTS,
            dir = "/p/tests/unit",
        }, {})

        -- then
        assert.are.same({ paths = "/p/tests/unit" }, selection)
    end)

    describe("a debug launch", function()
        local dap
        local toggle = require("poly-test.test-type").TOGGLE_LAST_DEBUG

        before_each(function()
            dap = support.dap()
            dap.listeners = { after = { event_terminated = {} } }
            helper.stub_module("dap", dap)
            vim.fn.exepath = function()
                return ""
            end
            -- the last test, so the launch needs no buffer and no Tree-sitter
            support.local_value(bashunit, "state").last =
                { paths = { "/p1/tests/a_test.sh" }, filetype = "sh", root = "/p1" }
        end)

        after_each(function()
            helper.clear_stub_modules({ "dap" })
        end)

        it("returns true after the launch, because its listener processes the report", function()
            -- given: bashunit is present
            require("poly-test.config").setup({ languages = { bash = { bashunit_bin = "/opt/bashunit" } } })
            vim.fn.executable = function(path)
                return path == "/opt/bashunit" and 1 or 0
            end

            -- when
            local launched = bashunit.dap_launch_test({ test_type = toggle })

            -- then
            assert.is_true(launched)
            local config = vim._test_state.dap_calls[1].run
            assert.are.equal("Bashunit: Debug test", config.name)
            assert.are.equal("/opt/bashunit", config.program)
            assert.is_function(dap.listeners.after.event_terminated["bash-test-report-reload"])
        end)

        it("returns no value when the launch does not start", function()
            -- given: no bashunit
            require("poly-test.config").setup({})
            vim.fn.executable = function()
                return 0
            end

            -- when
            local launched = bashunit.dap_launch_test({ test_type = toggle })

            -- then
            assert.is_nil(launched)
            assert.are.same({}, vim._test_state.dap_calls)
        end)
    end)
end)

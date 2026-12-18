local helper = require("reef.spec_helper")
local support = require("poly-test.support")
local test_types = require("poly-test.test-type")

-- The language modules join the report adapter (`report.lua`) and the test command builder of their tool.
describe("poly-test.lang.<id>", function()
    local TOOLS = {
        java = "poly-test.lang.java.junit",
        rust = "poly-test.lang.rust.cargo",
        go = "poly-test.lang.go.go-test",
        python = "poly-test.lang.python.pytest",
        bash = "poly-test.lang.bash.bashunit",
        lua = "poly-test.lang.lua.busted",
        js = "poly-test.lang.js.jest",
        cs = "poly-test.lang.cs.dotnet",
    }
    local DIRECT_DEBUG = { rust = true, go = true, python = true, bash = true, lua = true, js = true }
    local state
    local dap

    --- A fake tool module: one function for each run-side field.
    local function tool(id)
        local t = { name = id .. "-tool" }
        for _, name in ipairs({ "build_run_test_cmd", "prepare_test_context", "dap_launch_test", "get_test_report_dir" }) do
            t[name] = function() end
        end
        t.set_param_num = function() end
        t.dap_attach_testhost = function(pid)
            table.insert(state.attached, pid)
        end
        return t
    end

    local function load(id)
        for _, module in pairs(TOOLS) do
            package.loaded[module] = nil
        end
        helper.stub_module(TOOLS[id], tool(id))
        package.loaded["poly-test.lang." .. id] = nil
        package.loaded["poly-test.lang." .. id .. ".report"] = nil
        return require("poly-test.lang." .. id), package.loaded[TOOLS[id]]
    end

    before_each(function()
        _, state = helper.reset_vim()
        support.extend_vim()
        state.attached = {}
        dap = support.dap()
        helper.stub_module("dap", dap)
        helper.stub_module("reef.log", support.log())
        helper.stub_module("poly-test.async", {
            run = function(fn)
                fn()
            end,
        })
        helper.reload("poly-test.config").setup({})
    end)

    after_each(function()
        local modules = {
            "dap",
            "reef.log",
            "poly-test.async",
            "poly-test.config",
            "reef.java.ts",
            "reef.java.common",
            "reef.rust.ts",
        }
        for id, module in pairs(TOOLS) do
            table.insert(modules, module)
            table.insert(modules, "poly-test.lang." .. id)
            table.insert(modules, "poly-test.lang." .. id .. ".report")
        end
        helper.clear_stub_modules(modules)
    end)

    for _, id in ipairs({ "java", "rust", "go", "python", "bash", "lua", "js", "cs" }) do
        it(id .. " has the id, filetypes, sources and run functions of the contract", function()
            -- when
            local language, runner = load(id)
            local builtin = require("poly-test.lang").BUILTIN[id]

            -- then
            assert.are.equal(id, language.id)
            assert.are.same(builtin.filetypes, language.filetypes)
            assert.are.equal(builtin.diagnostic_source, language.diagnostic_source)
            assert.are.equal("poly_test_" .. id, language.trouble_source)
            assert.are.equal(runner.build_run_test_cmd, language.build_run_test_cmd)
            for _, name in ipairs({
                "parse_results",
                "id_to_file",
                "find_test_positions",
                "extract_error_line",
                "id_to_display",
                "get_test_report_dir",
            }) do
                assert.are.equal("function", type(language[name]), name)
            end
            assert.are.equal("string", type(language.group_separator))
            if id == "java" then
                assert.are.equal(language.get_test_report_dir, language.get_run_report_dir)
            else
                assert.are.equal(runner.get_test_report_dir, language.get_run_report_dir)
                assert.are.equal(runner.prepare_test_context, language.prepare_test_context)
            end
            if DIRECT_DEBUG[id] then
                assert.are.equal(runner.dap_launch_test, language.dap_launch_test)
            else
                assert.is_nil(language.dap_launch_test)
            end
        end)
    end

    it("java attaches the debugger with the dap_attach option when the JDWP banner shows", function()
        -- given
        local ports = {}
        require("poly-test.config").setup({
            languages = { java = {
                dap_attach = function(port)
                    table.insert(ports, port)
                end,
            } },
        })
        local java = load("java")

        -- when
        local none = java.dap_output_attacher.match("[INFO] building")
        local port = java.dap_output_attacher.match("Listening for transport dt_socket at address: 5005")
        java.dap_output_attacher.attach(port)

        -- then
        assert.is_nil(none)
        assert.are.equal("5005", port)
        assert.are.same({ 5005 }, ports)
        assert.are.same({}, state.dap_calls)
    end)

    it("java attaches with a plain java attach config of nvim-dap without the option", function()
        -- given
        local java = load("java")

        -- when
        java.dap_output_attacher.attach("5005")

        -- then
        assert.are.same({
            type = "java",
            request = "attach",
            name = "poly-test: attach to the test JVM",
            hostName = "127.0.0.1",
            port = 5005,
        }, state.dap_calls[1].run)
    end)

    it("cs attaches netcoredbg to the testhost process of the banner", function()
        -- given
        local cs = load("cs")

        -- when
        local pid = cs.dap_output_attacher.match("Process Id: 4242, Name: testhost")
        cs.dap_output_attacher.attach(pid)

        -- then
        assert.are.equal("4242", pid)
        assert.are.same({ 4242 }, state.attached)
    end)

    describe("java can_test", function()
        local ts
        local java

        before_each(function()
            ts = {
                test_method = false,
                main_method = false,
                has_main = false,
                test_methods = false,
            }
            helper.stub_module("reef.java.ts", {
                is_test_method_at_cursor = function()
                    return ts.test_method
                end,
                is_main_method_at_cursor = function()
                    return ts.main_method
                end,
                has_main_method = function()
                    return ts.has_main
                end,
                class_has_test_methods = function()
                    return ts.test_methods
                end,
            })
            helper.stub_module("reef.java.common", {
                is_test_file = function()
                    return ts.test_file == true
                end,
                get_buffer_project_path = function()
                    return "/repo"
                end,
                get_build_layout = function(path)
                    return { report_dir = path .. "/target/junit-report" }
                end,
            })
            java = load("java")
        end)

        it("allows a test method and the run types that are not tied to the cursor", function()
            -- given
            ts.test_method = true

            -- then
            assert.is_true(java.can_test({ test_type = test_types.CURRENT_TEST }))
            assert.is_true(java.can_test({ test_type = test_types.ALL_TESTS }))
            assert.is_true(java.can_test({ test_type = test_types.TOGGLE_LAST_DEBUG }))
        end)

        it("blocks a main method, a main class and a file that is no test, without key names", function()
            -- given
            ts.main_method = true

            -- when
            local _, in_main = java.can_test({ test_type = test_types.CURRENT_TEST })
            ts.main_method, ts.has_main = false, true
            local _, main_class = java.can_test({ test_type = test_types.FILE_TESTS })
            ts.has_main = false
            local _, no_test = java.can_test({ test_type = test_types.CURRENT_PARAMETRIZED_NUM_TEST })
            ts.test_file = true
            local _, not_in_method = java.can_test({ test_type = test_types.CURRENT_TEST })
            local file_ok = java.can_test({ test_type = test_types.FILE_TESTS })

            -- then
            assert.are.equal("✋ Cursor is in main method, not in a test", in_main)
            assert.are.equal("✋ This is a main class, not a test", main_class)
            assert.are.equal("✋ Current file is not a test", no_test)
            assert.are.equal("✋ Cursor is not in a test method", not_in_method)
            assert.is_true(file_ok)
        end)
    end)

    describe("rust can_test", function()
        local ts
        local rust

        before_each(function()
            ts = { in_test = false, has_main = false, file_tests = false }
            helper.stub_module("reef.rust.ts", {
                is_test_context_at_cursor = function()
                    return ts.in_test
                end,
                has_main_function = function()
                    return ts.has_main
                end,
                file_has_tests = function()
                    return ts.file_tests
                end,
            })
            rust = load("rust")
        end)

        it("allows the cursor in a test and a file with tests", function()
            -- given
            ts.in_test, ts.file_tests = true, true

            -- then
            assert.is_true(rust.can_test({ test_type = test_types.CURRENT_TEST }))
            assert.is_true(rust.can_test({ test_type = test_types.FILE_TESTS }))
            assert.is_true(rust.can_test({ test_type = test_types.ALL_TESTS }))
        end)

        it("blocks the cursor outside a test and a file without tests, without key names", function()
            -- when
            local _, outside = rust.can_test({ test_type = test_types.CURRENT_TEST })
            ts.has_main = true
            local _, in_binary = rust.can_test({ test_type = test_types.CURRENT_PARAMETRIZED_NUM_TEST })
            local _, no_tests = rust.can_test({ test_type = test_types.FILE_TESTS })

            -- then
            assert.are.equal("✋ Cursor is not in a test", outside)
            assert.are.equal("✋ Cursor is not in a test (main/binary)", in_binary)
            assert.are.equal("✋ This file has no tests", no_tests)
        end)
    end)
end)

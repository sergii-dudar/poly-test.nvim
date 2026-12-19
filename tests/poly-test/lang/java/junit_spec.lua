local test_types = require("poly-test.test-type")
local helper = require("reef.spec_helper")

describe("poly-test.lang.java.junit", function()
    local junit
    local current_class
    local current_method

    before_each(function()
        helper.reset_vim()
        current_class = nil
        current_method = nil

        -- The launcher jar, the java binary and the agents come from the options (the Neovim config gives them).
        require("poly-test.config").setup({
            languages = {
                java = {
                    junit_jar = "/tools/junit-platform-console-standalone.jar",
                    java_cmd = "/sdk/java/current/bin/java",
                    agents = {
                        "/tools/jmockit/jmockit.jar",
                        "/m2/net/bytebuddy/byte-buddy-agent/*/byte-buddy-agent-*.jar",
                    },
                },
            },
        })
        vim.fn.glob = function(pattern, _, list)
            if list then
                return pattern:match("jmockit%.jar$") and { pattern } or {}
            end
            return ""
        end
        -- The launcher jar and the JMockit agent are checked per build; both present by default.
        vim.fn.filereadable = function(path)
            if path:match("junit%-platform%-console%-standalone%.jar$") or path:match("jmockit%.jar$") then
                return 1
            end
            return 0
        end

        helper.stub_module("reef.java.common", {
            get_buffer_project_path = function()
                return "/repo/module"
            end,
            get_build_layout = function(module_path)
                return {
                    test_classes_dir = module_path .. "/target/test-classes",
                    report_dir = module_path .. "/target/junit-report",
                }
            end,
        })
        helper.stub_module("reef.java.ts", {
            get_class_package = function()
                return "com.acme"
            end,
            get_class_name_with_abstract = function()
                return current_class
            end,
            get_root_class_with_abstract = function()
                return nil
            end,
            get_full_method_with_params_and_abstract = function()
                return current_method
            end,
            get_full_method_with_params = function()
                return current_method and current_method.fsignature or nil
            end,
        })
        helper.stub_module("poly-test.lang.java.javap", {
            resolve_parametrized_method_signature = function(signature)
                return signature
            end,
        })
        helper.stub_module("poly-test.lang.java.jdtls", {
            jdt_find_implementations_nio = function()
                return {}
            end,
        })
        helper.stub_module("poly-test.async", {
            input = function()
                return "1"
            end,
            multi_select = function(items)
                return items
            end,
            select = function(items)
                return items[1]
            end,
        })
        helper.stub_module("reef.java.classpath", {
            get_classpath_for_main_method = function(opts)
                assert.are.equal("test", opts.scope)
                return "/repo/module/target/test-classes:/repo/module/target/classes"
            end,
            get_all_project_modules = function()
                return nil
            end,
        })

        junit = helper.reload("poly-test.lang.java.junit")
    end)

    after_each(function()
        require("poly-test.config").setup({})
        helper.clear_stub_modules({
            "poly-test.lang.java.junit",
            "reef.java.common",
            "reef.java.ts",
            "poly-test.lang.java.javap",
            "poly-test.lang.java.jdtls",
            "poly-test.async",
            "reef.java.classpath",
        })
    end)

    it("builds a command that scans the current module test classes", function()
        -- given
        local context = { test_type = test_types.ALL_TESTS }

        -- when
        local result = junit.build_run_test_cmd(context)

        -- then
        assert.are.equal("/repo/module/target/junit-report", result.report_dir)
        assert.is_true(vim.tbl_contains(result.cmd, "--scan-class-path=/repo/module/target/test-classes"))
        assert.is_true(
            vim.tbl_contains(result.cmd, "--classpath=/repo/module/target/test-classes:/repo/module/target/classes")
        )
        -- the run is no single test, so a later debug toggle has nothing to run again
        local toggled = junit.build_run_test_cmd({ test_type = test_types.TOGGLE_LAST_DEBUG, is_debug = true })
        assert.are.equal("echo", toggled.cmd[1])
        assert.is_truthy(toggled.cmd[2]:match("is not supported to toggle last run cmd$"))
    end)

    it("builds a command for the current concrete test class", function()
        -- given
        current_class = { fqn = "com.acme.FooTest", is_abstract = false }
        local context = { test_type = test_types.FILE_TESTS }

        -- when
        local result = junit.build_run_test_cmd(context)

        -- then
        assert.is_true(vim.tbl_contains(result.cmd, "--select-class=com.acme.FooTest"))
        -- the run is no single test, so a later debug toggle has nothing to run again
        local toggled = junit.build_run_test_cmd({ test_type = test_types.TOGGLE_LAST_DEBUG, is_debug = true })
        assert.are.equal("echo", toggled.cmd[1])
        assert.is_truthy(toggled.cmd[2]:match("is not supported to toggle last run cmd$"))
    end)

    it("builds a command for the current concrete test method", function()
        -- given
        current_method = {
            fsignature = "com.acme.FooTest#works(java.lang.String)",
            is_abstract = false,
        }
        local context = { test_type = test_types.CURRENT_TEST }

        -- when
        local result = junit.build_run_test_cmd(context)

        -- then
        assert.is_true(vim.tbl_contains(result.cmd, "--select-method=com.acme.FooTest#works(java.lang.String)"))
        -- a debug toggle runs the same test again, with the JDWP agent
        local toggled = junit.build_run_test_cmd({ test_type = test_types.TOGGLE_LAST_DEBUG, is_debug = true })
        assert.is_true(vim.tbl_contains(toggled.cmd, "--select-method=com.acme.FooTest#works(java.lang.String)"))
        assert.is_true(
            vim.tbl_contains(toggled.cmd, "-agentlib:jdwp=transport=dt_socket,server=y,suspend=y,address=5005")
        )
    end)

    it("returns an echo command when the current test selector cannot be resolved", function()
        -- given
        current_method = nil
        local context = { test_type = test_types.CURRENT_TEST }

        -- when
        local result = junit.build_run_test_cmd(context)

        -- then
        assert.are.same({ "echo", "Wrong test selector context!" }, result.cmd)
    end)

    it("selects the 0-based iteration for a 1-based parametrized test number", function()
        -- given
        current_method = { fsignature = "com.acme.FooTest#works(int)", is_abstract = false }
        require("poly-test.async").input = function()
            return "3"
        end
        local context = { test_type = test_types.CURRENT_PARAMETRIZED_NUM_TEST }

        -- when
        local result = junit.build_run_test_cmd(context)

        -- then
        assert.is_true(vim.tbl_contains(result.cmd, "--select-iteration=method:com.acme.FooTest#works(int)[2]"))
    end)

    it("returns an echo command when the parametrized test number prompt is cancelled", function()
        -- given
        current_method = { fsignature = "com.acme.FooTest#works(int)", is_abstract = false }
        require("poly-test.async").input = function()
            return nil
        end
        local context = { test_type = test_types.CURRENT_PARAMETRIZED_NUM_TEST }

        -- when
        local result = junit.build_run_test_cmd(context)

        -- then
        assert.are.same({ "echo", "Wrong test selector context!" }, result.cmd)
    end)

    it("returns an echo command for an unsupported test type", function()
        -- when
        local result = junit.build_run_test_cmd({ test_type = "NOPE" })

        -- then
        assert.are.same({ "echo", "Unsupported junit test type: NOPE" }, result.cmd)
    end)

    it("returns an echo command when jdtls cannot provide a test classpath", function()
        -- given
        require("reef.java.classpath").get_classpath_for_main_method = function()
            return nil
        end
        local context = { test_type = test_types.ALL_TESTS }

        -- when
        local result = junit.build_run_test_cmd(context)

        -- then
        assert.are.same({ "echo", "Could not resolve test classpath from jdtls" }, result.cmd)
    end)

    it("runs the picked implementation of an abstract test class", function()
        -- given
        current_class = { fqn = "com.acme.AbstractFooIT", is_abstract = true }
        require("poly-test.lang.java.jdtls").jdt_find_implementations_nio = function()
            return { "com.acme.FooOneIT", "com.acme.FooTwoIT" }
        end
        require("poly-test.async").select = function(items)
            return items[2]
        end

        -- when
        local result = junit.build_run_test_cmd({ test_type = test_types.FILE_TESTS })

        -- then
        assert.is_true(vim.tbl_contains(result.cmd, "--select-class=com.acme.FooTwoIT"))
    end)

    it("returns an echo command when the implementation picker of an abstract class is dismissed", function()
        -- given
        current_class = { fqn = "com.acme.AbstractFooIT", is_abstract = true }
        current_method = { fsignature = "com.acme.AbstractFooIT#works(int)", is_abstract = true }
        require("poly-test.lang.java.jdtls").jdt_find_implementations_nio = function()
            return { "com.acme.FooOneIT", "com.acme.FooTwoIT" }
        end
        require("poly-test.async").select = function()
            return nil
        end

        -- when
        local file_result = junit.build_run_test_cmd({ test_type = test_types.FILE_TESTS })
        local method_result = junit.build_run_test_cmd({ test_type = test_types.CURRENT_TEST })

        -- then
        local expected = { "echo", "Test run cancelled: no implementation selected" }
        assert.are.same(expected, file_result.cmd)
        assert.are.same(expected, method_result.cmd)
        local infos = vim.tbl_filter(function(n)
            return n.message:match("no implementation selected") ~= nil
        end, vim._test_state.notifications)
        assert.are.equal(2, #infos)
    end)

    it("loads the JMockit agent before byte-buddy when the jar is present", function()
        -- given
        local context = { test_type = test_types.ALL_TESTS }

        -- when
        local result = junit.build_run_test_cmd(context)

        -- then
        local agents = vim.tbl_filter(function(arg)
            return arg:match("^%-javaagent:") ~= nil
        end, result.cmd)
        assert.are.equal(1, #agents)
        assert.is_truthy(agents[1]:match("jmockit%.jar$"))
    end)

    it("runs without the JMockit agent and warns once when its jar is missing", function()
        -- given
        vim.fn.filereadable = function(path)
            return path:match("junit%-platform%-console%-standalone%.jar$") and 1 or 0
        end
        local context = { test_type = test_types.ALL_TESTS }

        -- when
        local first = junit.build_run_test_cmd(context)
        local second = junit.build_run_test_cmd(context)

        -- then
        for _, result in ipairs({ first, second }) do
            assert.is_true(vim.tbl_contains(result.cmd, "-jar"))
            for _, arg in ipairs(result.cmd) do
                assert.is_nil(arg:match("jmockit"))
            end
        end
        local warnings = vim.tbl_filter(function(n)
            return n.message:match("java agent not found at .*jmockit%.jar") ~= nil
        end, vim._test_state.notifications)
        assert.are.equal(1, #warnings)
    end)

    it("returns an echo command with an install hint when the console launcher jar is missing", function()
        -- given
        vim.fn.filereadable = function()
            return 0
        end
        local context = { test_type = test_types.ALL_TESTS }

        -- when
        local result = junit.build_run_test_cmd(context)

        -- then
        assert.are.equal("echo", result.cmd[1])
        assert.is_truthy(
            result.cmd[2]:match("^JUnit console launcher not found at .*junit%-platform%-console%-standalone%.jar")
        )
        assert.is_truthy(result.cmd[2]:match("install_junit_console_launcher%.sh"))
    end)

    it("returns an echo command naming the option and the install script when junit_jar is not set", function()
        -- given
        require("poly-test.config").setup({ languages = { java = { java_cmd = "/sdk/java/current/bin/java" } } })
        local context = { test_type = test_types.ALL_TESTS }

        -- when
        local result = junit.build_run_test_cmd(context)

        -- then
        assert.are.equal("echo", result.cmd[1])
        assert.is_truthy(result.cmd[2]:match("languages%.java%.junit_jar"))
        assert.is_truthy(result.cmd[2]:match("install_junit_console_launcher%.sh"))
        local errors = vim.tbl_filter(function(n)
            return n.level == vim.log.levels.ERROR
        end, vim._test_state.notifications)
        assert.are.equal(1, #errors)
        assert.are.equal(result.cmd[2], errors[1].message)
    end)

    it("uses the java of JAVA_HOME, else java on PATH, when java_cmd is not set", function()
        -- given
        require("poly-test.config").setup({
            languages = { java = { junit_jar = "/tools/junit-platform-console-standalone.jar" } },
        })
        local context = { test_type = test_types.ALL_TESTS }

        -- when
        vim.env.JAVA_HOME = "/jdk"
        local with_home = junit.build_run_test_cmd(context)
        vim.env.JAVA_HOME = nil
        local without = junit.build_run_test_cmd(context)

        -- then
        assert.are.equal("/jdk/bin/java", with_home.cmd[1])
        assert.are.equal("java", without.cmd[1])
    end)

    it("calls a java_cmd function at each build", function()
        -- given
        local n = 0
        require("poly-test.config").setup({
            languages = {
                java = {
                    junit_jar = "/tools/junit-platform-console-standalone.jar",
                    java_cmd = function()
                        n = n + 1
                        return "/sdk" .. n .. "/bin/java"
                    end,
                },
            },
        })
        local context = { test_type = test_types.ALL_TESTS }

        -- when
        local first = junit.build_run_test_cmd(context)
        local second = junit.build_run_test_cmd(context)

        -- then
        assert.are.equal("/sdk1/bin/java", first.cmd[1])
        assert.are.equal("/sdk2/bin/java", second.cmd[1])
    end)

    it("puts the JVM arguments of the option before the agents and the launcher", function()
        -- given
        require("poly-test.config").setup({
            languages = {
                java = {
                    junit_jar = "/tools/junit-platform-console-standalone.jar",
                    java_cmd = "/j",
                    jvm_args = { "-Xmx1g" },
                    agents = { "/tools/jmockit/jmockit.jar" },
                },
            },
        })

        -- when
        local result = junit.build_run_test_cmd({ test_type = test_types.ALL_TESTS })

        -- then
        assert.are.same({
            "/j",
            "-Xmx1g",
            "-javaagent:/tools/jmockit/jmockit.jar",
            "-jar",
            "/tools/junit-platform-console-standalone.jar",
        }, { table.unpack(result.cmd, 1, 5) })
    end)

    it("expands ~ and environment variables in the path options", function()
        -- given
        vim.fs.normalize = function(path)
            return (path:gsub("^~", "/home/me"):gsub("%$HOME", "/home/me"))
        end
        vim.fn.glob = function(pattern)
            return { pattern }
        end
        vim.fn.filereadable = function(path)
            return path:sub(1, 9) == "/home/me/" and 1 or 0
        end
        require("poly-test.config").setup({
            languages = {
                java = {
                    junit_jar = "$HOME/tools/junit.jar",
                    java_cmd = "~/sdk/java",
                    jvm_args = {},
                    agents = { "$HOME/agents/agent.jar" },
                },
            },
        })

        -- when
        local result = junit.build_run_test_cmd({ test_type = test_types.ALL_TESTS })

        -- then
        assert.are.same(
            { "/home/me/sdk/java", "-javaagent:/home/me/agents/agent.jar", "-jar", "/home/me/tools/junit.jar" },
            { table.unpack(result.cmd, 1, 4) }
        )
    end)

    it("takes the newest version of an agent glob, in version order and not text order", function()
        -- given
        local base = "/m2/net/bytebuddy/byte-buddy-agent/"
        vim.fn.glob = function(pattern, _, list)
            if list and pattern:match("byte%-buddy") then
                return { base .. "1.9.0/a-1.9.0.jar", base .. "1.14.12/a-1.14.12.jar", base .. "1.10.2/a-1.10.2.jar" }
            end
            return list and { pattern } or ""
        end
        vim.fn.filereadable = function()
            return 1
        end

        -- when
        local result = junit.build_run_test_cmd({ test_type = test_types.ALL_TESTS })

        -- then
        assert.is_truthy(vim.tbl_contains(result.cmd, "-javaagent:" .. base .. "1.14.12/a-1.14.12.jar"))
    end)

    it("loads the JMockit agent before byte-buddy when both jars are present", function()
        -- given
        vim.fn.glob = function(pattern, _, list)
            if list and pattern:match("byte%-buddy") then
                return { "/m2/net/bytebuddy/byte-buddy-agent/1.14.12/byte-buddy-agent-1.14.12.jar" }
            end
            return list and { pattern } or ""
        end
        vim.fn.filereadable = function()
            return 1
        end

        -- when
        local result = junit.build_run_test_cmd({ test_type = test_types.ALL_TESTS })

        -- then
        local agents = vim.tbl_filter(function(arg)
            return arg:match("^%-javaagent:") ~= nil
        end, result.cmd)
        assert.are.equal(2, #agents)
        assert.matches("jmockit%.jar$", agents[1])
        assert.matches("byte%-buddy%-agent", agents[2])
    end)

    it("pre-fills the prompt of a parametrized run with the number of :PolyTest param_num", function()
        -- given
        local default_shown
        helper.stub_module("poly-test.async", {
            input = function(_, default)
                default_shown = default
                return default
            end,
        })
        junit = helper.reload("poly-test.lang.java.junit")
        current_method = { fsignature = "com.acme.FooTest#adds(int)" }
        junit.set_param_num(3)

        -- when
        local result = junit.build_run_test_cmd({ test_type = test_types.CURRENT_PARAMETRIZED_NUM_TEST })

        -- then
        assert.are.equal("3", default_shown)
        assert.is_truthy(vim.tbl_contains(result.cmd, "--select-iteration=method:com.acme.FooTest#adds(int)[2]"))
    end)

    it("warns with the given value when set_param_num gets no number of 1 or more", function()
        -- when
        junit.set_param_num(4)
        junit.set_param_num("x")
        junit.set_param_num(0)

        -- then
        local warnings = vim.tbl_filter(function(n)
            return n.level == vim.log.levels.WARN
        end, vim._test_state.notifications)
        assert.are.equal(2, #warnings)
        assert.are.equal("param_num expects a number of 1 or more, got: x", warnings[1].message)
        assert.are.equal("param_num expects a number of 1 or more, got: 0", warnings[2].message)
    end)
end)

local helper = require("reef.spec_helper")

describe("poly-test.lang.java.javap", function()
    local javap_util
    local state

    before_each(function()
        _, state = helper.reset_vim()
        -- a reload gives a fresh javap cache (a local table of the module)
        javap_util = helper.reload("poly-test.lang.java.javap")
    end)

    it("keeps method names without parameter descriptors unchanged", function()
        -- given
        local qualified_name = "ua.example.FooTest#sample"

        -- when
        local resolved = javap_util.resolve_parametrized_method_signature(qualified_name, "/classes")

        -- then
        assert.are.equal(qualified_name, resolved)
        assert.are.same({}, state.system_calls)
    end)

    it("resolves a parametrized method descriptor from javap output", function()
        -- given
        local calls = {}
        vim.system = function(command, opts)
            table.insert(calls, { command = command, opts = opts })
            return {
                wait = function()
                    return {
                        stdout = table.concat({
                            'Compiled from "FooTest.java"',
                            "class ua.example.FooTest {",
                            "  void sample(java.lang.String, int);",
                            "  void noArgs();",
                            "}",
                        }, "\n"),
                    }
                end,
            }
        end

        -- when
        local resolved =
            javap_util.resolve_parametrized_method_signature("ua.example.FooTest#sample(String, int)", "/classes")

        -- then
        assert.are.equal("ua.example.FooTest#sample(java.lang.String, int)", resolved)
        assert.are.same({ "javap", "-cp", "/classes", "ua.example.FooTest" }, calls[1].command)
    end)

    it("uses cached javap output for repeated resolutions", function()
        -- given
        local call_count = 0
        vim.system = function()
            call_count = call_count + 1
            return {
                wait = function()
                    return { stdout = "class ua.example.FooTest {\n  void sample(java.lang.String);\n}" }
                end,
            }
        end

        -- when
        local first =
            javap_util.resolve_parametrized_method_signature("ua.example.FooTest#sample(java.lang.String)", "/classes")
        local second =
            javap_util.resolve_parametrized_method_signature("ua.example.FooTest#sample(java.lang.String)", "/classes")

        -- then
        assert.are.equal("ua.example.FooTest#sample(java.lang.String)", first)
        assert.are.equal("ua.example.FooTest#sample(java.lang.String)", second)
        assert.are.equal(1, call_count)
    end)

    it("falls back to the original descriptor when javap has no matching method", function()
        -- given
        local qualified_name = "ua.example.FooTest#missing(java.lang.String)"
        vim.system = function()
            return {
                wait = function()
                    return { stdout = "class ua.example.FooTest {\n  void other(java.lang.String);\n}" }
                end,
            }
        end

        -- when
        local resolved = javap_util.resolve_parametrized_method_signature(qualified_name, "/classes")

        -- then
        assert.are.equal(qualified_name, resolved)
        assert.matches("Default qualitied name will be used", state.notifications[1].message)
    end)
    describe("the method of the source in the javap output", function()
        local calls

        --- javap gives `lines` for the class (one list per javap call when `lines` is a list of lists).
        local function javap_output(...)
            local outputs = { ... }
            calls = 0
            vim.system = function()
                calls = calls + 1
                local lines = outputs[math.min(calls, #outputs)]
                return {
                    wait = function()
                        return { stdout = "class ua.example.FooTest {\n" .. table.concat(lines, "\n") .. "\n}" }
                    end,
                }
            end
        end

        local function resolve(signature)
            return javap_util.resolve_parametrized_method_signature("ua.example.FooTest#" .. signature, "/classes")
        end

        it("takes the method with the exact name, not one that contains it", function()
            -- given
            javap_output({ "  void parseDate(java.lang.String);", "  void parse(int);" })

            -- then
            assert.are.equal("ua.example.FooTest#parse(int)", resolve("parse(int)"))
        end)

        it("takes the overload with the parameter types of the source", function()
            -- given
            javap_output({ "  void check(java.lang.String);", "  void check(int);" })

            -- then
            assert.are.equal("ua.example.FooTest#check(int)", resolve("check(int)"))
            assert.are.equal("ua.example.FooTest#check(java.lang.String)", resolve("check(String)"))
        end)

        it("removes the generics and writes varargs as an array for the JUnit selector", function()
            -- given
            javap_output({
                "  void list(java.util.List<java.lang.String>);",
                "  void map(java.util.Map<java.lang.String, java.util.List<java.lang.Integer>>, int);",
                "  void many(java.lang.String...);",
                "  void inner(ua.example.FooTest$Role);",
            })

            -- then
            assert.are.equal("ua.example.FooTest#list(java.util.List)", resolve("list(List<String>)"))
            assert.are.equal(
                "ua.example.FooTest#map(java.util.Map, int)",
                resolve("map(Map<String, List<Integer>>, int)")
            )
            assert.are.equal("ua.example.FooTest#many(java.lang.String[])", resolve("many(String...)"))
            assert.are.equal("ua.example.FooTest#inner(ua.example.FooTest$Role)", resolve("inner(Role)"))
        end)

        it("runs javap again when the cached output has no matching overload", function()
            -- given: check(int) became check(long) after a compile
            javap_output({ "  void check(int);" }, { "  void check(long);" })
            resolve("check(int)")

            -- when
            local resolved = resolve("check(long)")

            -- then
            assert.are.equal("ua.example.FooTest#check(long)", resolved)
            assert.are.equal(2, calls)
        end)
    end)
end)

local helper = require("reef.spec_helper")

describe("poly-test.lang.rust.report", function()
    local rust_lang
    local original_popen

    --- Return a no-op logger for language adapter tests.
    local function logger()
        return {
            debug = function() end,
            error = function() end,
            info = function() end,
            warn = function() end,
        }
    end

    local function popen_with_output(output)
        return function()
            return {
                read = function()
                    return output
                end,
                close = function() end,
            }
        end
    end

    --- A local value of the module (function or table), found through the upvalues of its exported functions.
    local function local_value(module, name)
        local seen, queue = {}, {}
        for _, value in pairs(module) do
            if type(value) == "function" then
                table.insert(queue, value)
            end
        end
        while #queue > 0 do
            local fn = table.remove(queue, 1)
            if not seen[fn] then
                seen[fn] = true
                for i = 1, 255 do
                    local upvalue_name, value = debug.getupvalue(fn, i)
                    if not upvalue_name then
                        break
                    end
                    if upvalue_name == name then
                        return value
                    end
                    if type(value) == "function" then
                        table.insert(queue, value)
                    end
                end
            end
        end
    end

    before_each(function()
        helper.reset_vim()
        original_popen = io.popen

        helper.stub_module("reef.log", {
            new = logger,
        })
        helper.stub_module("poly-test.lang.rust.nextest-xml", {
            parse_results = function()
                return {
                    ["crate_a#works"] = { status = "passed" },
                }
            end,
        })

        rust_lang = helper.reload("poly-test.lang.rust.report")
    end)

    after_each(function()
        io.popen = original_popen
        helper.clear_stub_modules({
            "poly-test.lang.rust.report",
            "poly-test.lang.rust.nextest-xml",
            "reef.log",
        })
    end)

    it("returns raw parsed results when no workspace root can be resolved", function()
        -- given
        io.popen = popen_with_output("not json")
        vim.fn.json_decode = function()
            error("invalid json")
        end

        -- when
        local results = rust_lang.parse_results({ "/tmp/reports" })

        -- then
        assert.are.same({
            ["crate_a#works"] = { status = "passed" },
        }, results)
    end)

    it("splits nested Rust test ids into display parts", function()
        -- given
        local id = "payments_core::parser::inner#works"

        -- when
        local display = rust_lang.id_to_display(id)

        -- then
        assert.are.same({
            container = "inner",
            member = "works",
            group = "payments_core::parser",
        }, display)
    end)

    it("uses a binary root test id as a container without a group", function()
        -- given
        local id = "payments_core#root_test"

        -- when
        local display = rust_lang.id_to_display(id)

        -- then
        assert.are.same({
            container = "payments_core",
            member = "root_test",
            group = nil,
        }, display)
    end)

    it("extracts source lines from Rust panic output", function()
        -- given
        local stacktrace = "thread 'x' panicked at src/parser.rs:88:13\nstack backtrace:\n"

        -- when
        local line = rust_lang.extract_error_line("payments_core::parser", stacktrace)

        -- then
        assert.are.equal(88, line)
    end)

    it("builds the default nextest report directory from cargo metadata", function()
        -- given
        io.popen = popen_with_output('{"workspace_root":"/repo/rust"}')
        vim.fn.json_decode = function()
            return { workspace_root = "/repo/rust" }
        end

        -- when
        local report_dir = rust_lang.get_test_report_dir()

        -- then
        assert.are.equal("/repo/rust/target/nextest/default", report_dir)
    end)
    describe("binary ids as cargo-nextest names them", function()
        it("keeps the package name and names each target kind like nextest", function()
            -- given
            local compute_binary_id = local_value(rust_lang, "compute_binary_id")

            -- then
            assert.are.equal("my-crate", compute_binary_id("my-crate", "lib", "my_crate"))
            assert.are.equal("my-crate", compute_binary_id("my-crate", "cdylib", "my_crate"))
            assert.are.equal("my-crate", compute_binary_id("my-crate", "proc-macro", "my_crate"))
            assert.are.equal("my-crate::integ", compute_binary_id("my-crate", "test", "integ"))
            assert.are.equal("my-crate::bin/tool", compute_binary_id("my-crate", "bin", "tool"))
            assert.are.equal("my-crate::bin/my-crate", compute_binary_id("my-crate", "bin", "my-crate"))
            assert.are.equal("my-crate::bench/speed", compute_binary_id("my-crate", "bench", "speed"))
            assert.are.equal("my-crate::example/demo", compute_binary_id("my-crate", "example", "demo"))
            assert.is_nil(compute_binary_id("my-crate", "custom-build", "build-script-build"))
        end)

        it("classifies the files of a package with its binary id and module path", function()
            -- given
            local classify_file = local_value(rust_lang, "classify_file")
            local dir = "/ws/crates/my-crate"
            local packages = {
                {
                    name = "my-crate",
                    manifest_path = dir .. "/Cargo.toml",
                    targets = {
                        { kind = { "lib" }, name = "my_crate", src_path = dir .. "/src/lib.rs" },
                        { kind = { "bin" }, name = "my-crate", src_path = dir .. "/src/main.rs" },
                        { kind = { "bin" }, name = "tool", src_path = dir .. "/src/bin/tool.rs" },
                        { kind = { "test" }, name = "integ", src_path = dir .. "/tests/integ.rs" },
                    },
                },
            }

            -- then
            assert.are.same({ "my-crate", "" }, { classify_file(packages, dir .. "/src/lib.rs") })
            assert.are.same({ "my-crate::bin/my-crate", "" }, { classify_file(packages, dir .. "/src/main.rs") })
            assert.are.same({ "my-crate::bin/tool", "" }, { classify_file(packages, dir .. "/src/bin/tool.rs") })
            assert.are.same({ "my-crate::integ", "" }, { classify_file(packages, dir .. "/tests/integ.rs") })
            assert.are.same({ "my-crate", "math" }, { classify_file(packages, dir .. "/src/math.rs") })
            -- a module folder named tests below src/ is not the tests/ folder of cargo
            assert.are.same(
                { "my-crate", "tests::helpers" },
                { classify_file(packages, dir .. "/src/tests/helpers.rs") }
            )
        end)
    end)

    it("deletes the report files of the parser before a run", function()
        -- given
        local _, state = helper.reset_vim()
        helper.stub_module("poly-test.lang.rust.nextest-xml", {
            list_report_files = function(dir)
                return { dir .. "/junit.xml" }
            end,
        })
        rust_lang = helper.reload("poly-test.lang.rust.report")

        -- when
        rust_lang.clear_reports({ "/ws/target/nextest/default" })

        -- then
        assert.are.same({ { path = "/ws/target/nextest/default/junit.xml" } }, state.deleted_paths)
    end)

    describe("positions of the index", function()
        local file = "/ws/src/lib.rs"
        local tick
        local marked

        before_each(function()
            tick, marked = 1, {}
            vim.fn.bufadd = function()
                return 7
            end
            vim.api.nvim_buf_is_loaded = function()
                return true
            end
            vim.api.nvim_buf_get_changedtick = function()
                return tick
            end
            vim.treesitter = {
                get_parser = function()
                    error("no rust parser in the spec")
                end,
            }
            helper.stub_module("poly-test.report", {
                mark_silent_buffer = function(bufnr)
                    table.insert(marked, bufnr)
                end,
            })
            local index_cache = local_value(rust_lang, "index_cache")
            index_cache["/ws"] =
                { positions_by_file = { [file] = { positions = { old = 20 }, container_line = 3, tick = 1 } } }
        end)

        after_each(function()
            helper.clear_stub_modules({ "poly-test.report" })
        end)

        it("uses the positions of the index while the buffer is unchanged", function()
            -- when
            local positions, container_line = rust_lang.find_test_positions(file)

            -- then
            assert.are.same({ old = 20 }, positions)
            assert.are.equal(3, container_line)
        end)

        it("parses the file again after a change of the buffer", function()
            -- given
            tick = 2

            -- when
            local positions = rust_lang.find_test_positions(file)

            -- then
            assert.are.same({}, positions)
            assert.are.equal(2, local_value(rust_lang, "index_cache")["/ws"].positions_by_file[file].tick)
        end)

        it("gives a silently loaded buffer to the report core for its filetype", function()
            -- given
            vim.api.nvim_buf_is_loaded = function()
                return false
            end

            -- when
            rust_lang.find_test_positions("/ws/src/other.rs")

            -- then
            assert.are.same({ 7 }, marked)
        end)
    end)
end)

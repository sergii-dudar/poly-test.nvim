local helper = require("reef.spec_helper")
local support = require("poly-test.support")

describe("poly-test.lang.go.report", function()
    local go_lang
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

    before_each(function()
        helper.reset_vim()
        original_popen = io.popen

        helper.stub_module("reef.log", {
            new = logger,
        })
        helper.stub_module("poly-test.lang.go.json-parser", {
            parse_results = function()
                return {
                    ["github.com/acme/pkg#TestWorks"] = { status = "passed" },
                }
            end,
        })

        go_lang = helper.reload("poly-test.lang.go.report")
    end)

    after_each(function()
        io.popen = original_popen
        helper.clear_stub_modules({
            "poly-test.lang.go.report",
            "poly-test.lang.go.json-parser",
            "reef.log",
        })
    end)

    it("delegates result parsing to the Go JSON parser", function()
        -- given
        local dirs = { "/tmp/report" }

        -- when
        local results = go_lang.parse_results(dirs)

        -- then
        assert.are.same({
            ["github.com/acme/pkg#TestWorks"] = { status = "passed" },
        }, results)
    end)

    it("splits Go package test ids into display parts", function()
        -- given
        local id = "github.com/acme/project/internal/service#TestWorks"

        -- when
        local display = go_lang.id_to_display(id)

        -- then
        assert.are.same({
            container = "service",
            member = "TestWorks",
            group = "github.com/acme/project/internal",
        }, display)
    end)

    it("uses a package without slash as a container without a group", function()
        -- given
        local id = "main#TestWorks"

        -- when
        local display = go_lang.id_to_display(id)

        -- then
        assert.are.same({
            container = "main",
            member = "TestWorks",
            group = nil,
        }, display)
    end)

    it("extracts source lines from Go failure output", function()
        -- given
        local output = "    service_test.go:27: expected true\n"

        -- when
        local line = go_lang.extract_error_line("github.com/acme/pkg", output)

        -- then
        assert.are.equal(27, line)
    end)

    it("builds the cached Go report directory from go env GOMOD", function()
        -- given
        io.popen = popen_with_output("/repo/go-service/go.mod\n")

        -- when
        local report_dir = go_lang.get_test_report_dir()

        -- then
        assert.are.equal("/tmp/nvim-test-cache/poly-test/go/repo_go-service", report_dir)
    end)

    describe("positions of the index", function()
        local file = "/mod/pkg/calc_test.go"
        local tick
        local marked

        --- The index table of the module (a local table, reached through the upvalues of find_test_positions).
        local function index_cache()
            for i = 1, 255 do
                local name, value = debug.getupvalue(go_lang.find_test_positions, i)
                if not name then
                    return nil
                end
                if name == "index_cache" then
                    return value
                end
            end
        end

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
                    error("no go parser in the spec")
                end,
            }
            helper.stub_module("poly-test.report", {
                mark_silent_buffer = function(bufnr)
                    table.insert(marked, bufnr)
                end,
            })
            index_cache()["/mod"] =
                { positions_by_file = { [file] = { positions = { TestOld = 20 }, container_line = 0, tick = 1 } } }
        end)

        after_each(function()
            helper.clear_stub_modules({ "poly-test.report" })
        end)

        it("uses the positions of the index while the buffer is unchanged", function()
            -- then
            assert.are.same({ TestOld = 20 }, go_lang.find_test_positions(file))
        end)

        it("parses the file again after a change of the buffer", function()
            -- given
            tick = 2

            -- when
            local positions = go_lang.find_test_positions(file)

            -- then
            assert.are.same({}, positions)
            assert.are.equal(2, index_cache()["/mod"].positions_by_file[file].tick)
        end)

        it("gives a silently loaded buffer to the report core for its filetype", function()
            -- given
            vim.api.nvim_buf_is_loaded = function()
                return false
            end

            -- when
            go_lang.find_test_positions("/mod/pkg/other_test.go")

            -- then
            assert.are.same({ 7 }, marked)
        end)
    end)

    it("gives each test file of a package its own container", function()
        -- given: the report dir is inside the module (/mod/.test-report), the index knows the file of TestWorks
        helper.stub_module("poly-test.lang.go.json-parser", {
            parse_results = function()
                return {
                    ["github.com/acme/pkg#TestWorks"] = { status = "passed" },
                    ["github.com/acme/pkg#TestNew"] = { status = "passed" },
                }
            end,
        })
        go_lang = helper.reload("poly-test.lang.go.report")
        support.local_value(go_lang, "index_cache")["/mod"] = {
            pkg_dirs = {},
            positions_by_file = {},
            fn_to_file = { ["github.com/acme/pkg"] = { TestWorks = "/mod/pkg/works_test.go" } },
            container_files = {
                ["github.com/acme/pkg"] = "/mod/pkg/works_test.go",
                ["github.com/acme/pkg/works_test.go"] = "/mod/pkg/works_test.go",
            },
        }

        -- when
        local results = go_lang.parse_results({ "/mod/.test-report" })

        -- then: a test the index does not know yet (a new file) keeps the package container
        local ids = {}
        for id in pairs(results) do
            table.insert(ids, id)
        end
        table.sort(ids)
        assert.are.same({ "github.com/acme/pkg#TestNew", "github.com/acme/pkg/works_test.go#TestWorks" }, ids)
        assert.are.equal(
            "/mod/pkg/works_test.go",
            go_lang.id_to_file("github.com/acme/pkg/works_test.go", "/mod/.test-report")
        )
        local display = go_lang.id_to_display("github.com/acme/pkg/works_test.go#TestWorks")
        assert.are.same({ group = "github.com/acme/pkg", container = "works_test.go", member = "TestWorks" }, display)
    end)
end)

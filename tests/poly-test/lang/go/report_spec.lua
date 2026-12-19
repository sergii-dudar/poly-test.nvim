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

    describe("a test that the index does not know", function()
        local pkg = "github.com/acme/pkg"
        local raw -- the results of the JSON parser
        local files -- file -> the test functions that Tree-sitter finds in it
        local dir_names -- the file names in the folder of the package
        local dir_reads
        local index

        --- The sorted ids of a report.
        local function parsed_ids()
            local ids = {}
            for id in pairs(go_lang.parse_results({ "/mod/.test-report" })) do
                table.insert(ids, id)
            end
            table.sort(ids)
            return ids
        end

        before_each(function()
            helper.stub_module("poly-test.lang.go.json-parser", {
                parse_results = function()
                    return raw
                end,
            })
            go_lang = helper.reload("poly-test.lang.go.report")

            -- the buffers and the folder of the package
            vim.fn.bufadd = function()
                return 7
            end
            vim.api.nvim_buf_is_loaded = function()
                return true
            end
            vim.api.nvim_buf_get_changedtick = function()
                return 1
            end
            dir_reads = 0
            vim.fs.dir = function(dir)
                dir_reads = dir_reads + 1
                local names = dir == "/mod/pkg" and dir_names or {}
                local i = 0
                return function()
                    i = i + 1
                    if names[i] then
                        return names[i], "file"
                    end
                end
            end
            -- Tree-sitter: the local function that reads the test functions of a file
            local _, holder, upvalue = support.local_value(go_lang, "parse_test_fns")
            debug.setupvalue(holder, upvalue, function(file)
                local tests = files[file] or {}
                return tests, #tests > 0 and 0 or nil
            end)

            -- the index as the first report built it: one test file with one test
            files = { ["/mod/pkg/works_test.go"] = { { fn_name = "TestWorks", line = 4 } } }
            dir_names = { "works_test.go" }
            index = {
                pkg_dirs = { [pkg] = "/mod/pkg" },
                positions_by_file = {
                    ["/mod/pkg/works_test.go"] = { positions = { TestWorks = 4 }, container_line = 0, tick = 1 },
                },
                fn_to_file = { [pkg] = { TestWorks = "/mod/pkg/works_test.go" } },
                container_files = {
                    [pkg] = "/mod/pkg/works_test.go",
                    [pkg .. "/works_test.go"] = "/mod/pkg/works_test.go",
                },
            }
            support.local_value(go_lang, "index_cache")["/mod"] = index
        end)

        it("gives a new test function the container of its file", function()
            -- given: TestNew was written in another file of the package after the first report
            files["/mod/pkg/other_test.go"] = { { fn_name = "TestNew", line = 9 } }
            dir_names = { "other_test.go", "works_test.go" }
            raw = { [pkg .. "#TestNew"] = { status = "passed" } }

            -- when
            local ids = parsed_ids()

            -- then
            assert.are.same({ pkg .. "/other_test.go#TestNew" }, ids)
            assert.are.equal("/mod/pkg/other_test.go", go_lang.id_to_file(pkg .. "/other_test.go", "/mod/.test-report"))
            assert.are.same({ TestNew = 9 }, go_lang.find_test_positions("/mod/pkg/other_test.go"))
            -- and: the container of the package stays on its first test file
            assert.are.equal("/mod/pkg/works_test.go", go_lang.id_to_file(pkg, "/mod/.test-report"))
        end)

        it("skips the files that are not test files of the package", function()
            -- given: a helper file (no `_test.go` suffix) and a file that Go ignores (`_` prefix)
            files["/mod/pkg/_draft_test.go"] = { { fn_name = "TestNew", line = 1 } }
            files["/mod/pkg/helper.go"] = { { fn_name = "TestNew", line = 1 } }
            dir_names = { "_draft_test.go", "helper.go", "works_test.go" }
            raw = { [pkg .. "#TestNew"] = { status = "passed" } }

            -- when
            local ids = parsed_ids()

            -- then: the test stays unknown, so it keeps the container of the package
            assert.are.same({ pkg .. "#TestNew" }, ids)
        end)

        it("reads the folder of a package one time for each report", function()
            -- given: two tests that no file declares
            raw = { [pkg .. "#TestGhostA"] = { status = "passed" }, [pkg .. "#TestGhostB"] = { status = "passed" } }

            -- when
            local ids = parsed_ids()

            -- then: they keep the container of the package
            assert.are.same({ pkg .. "#TestGhostA", pkg .. "#TestGhostB" }, ids)
            assert.are.equal(1, dir_reads)

            -- and: a report with only known tests reads no folder
            raw = { [pkg .. "#TestWorks"] = { status = "passed" } }
            assert.are.same({ pkg .. "/works_test.go#TestWorks" }, parsed_ids())
            assert.are.equal(1, dir_reads)
        end)

        it("keeps the file of a known function when another file of the folder declares the same name", function()
            -- given: the folder also holds a file that a build constraint excludes, with a function of the same name
            files["/mod/pkg/a_windows_test.go"] = { { fn_name = "TestWorks", line = 2 } }
            files["/mod/pkg/works_test.go"] =
                { { fn_name = "TestWorks", line = 4 }, { fn_name = "TestNew", line = 12 } }
            dir_names = { "a_windows_test.go", "works_test.go" }
            raw = { [pkg .. "#TestWorks"] = { status = "passed" }, [pkg .. "#TestNew"] = { status = "passed" } }

            -- when
            local ids = parsed_ids()

            -- then
            assert.are.same({ pkg .. "/works_test.go#TestNew", pkg .. "/works_test.go#TestWorks" }, ids)
        end)

        it("gives a moved function its new file, in a report with a new function", function()
            -- given: TestWorks moved to moved_test.go, where TestNew is new; works_test.go has no test now
            files["/mod/pkg/works_test.go"] = {}
            files["/mod/pkg/moved_test.go"] = { { fn_name = "TestWorks", line = 3 }, { fn_name = "TestNew", line = 7 } }
            dir_names = { "moved_test.go", "works_test.go" }
            raw = { [pkg .. "#TestWorks"] = { status = "passed" }, [pkg .. "#TestNew"] = { status = "passed" } }

            -- when
            local ids = parsed_ids()

            -- then: the two ids are of the new file, for each order of the results
            assert.are.same({ pkg .. "/moved_test.go#TestNew", pkg .. "/moved_test.go#TestWorks" }, ids)
            -- and: the old file keeps no old position
            assert.are.same({}, go_lang.find_test_positions("/mod/pkg/works_test.go"))
        end)
    end)
end)

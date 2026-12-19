local helper = require("reef.spec_helper")
local support = require("poly-test.support")
local test_types = require("poly-test.test-type")

describe("poly-test.report", function()
    local report
    local state
    local extmarks -- { { bufnr, line, text } } signs placed so far
    local line_counts -- { [bufnr] = line count } (default 1000)
    local spinner_stops -- messages of spinner.stop
    local results_by_filetype -- { [filetype] = results the next parse returns }
    local positions -- { [member] = 0-based line } of every file

    --- A language for the report core: its results come from `results_by_filetype`, every container is in /repo/<id>.
    local function language(id)
        return support.toy({
            id = id,
            filetypes = { id },
            trouble_source = nil,
            parse_results = function()
                return results_by_filetype[id]
            end,
            id_to_file = function(container_id)
                return "/repo/" .. container_id .. "." .. id
            end,
            find_test_positions = function()
                return positions, 0, { ["Calc#a"] = 1 }
            end,
            -- each language names its containers in its own way
            id_to_display = function(test_id)
                local container, member = test_id:match("^(.-)#(.*)$")
                return { container = id == "toy" and container or "other-" .. container, member = member }
            end,
        })
    end

    --- The member names of the tree view snapshot, sorted.
    local function snapshot_ids()
        local ids = vim.tbl_keys(report.get_report_snapshot().results)
        table.sort(ids)
        return ids
    end

    before_each(function()
        _, state = helper.reset_vim()
        support.extend_vim()
        extmarks, line_counts, spinner_stops, results_by_filetype = {}, {}, {}, {}
        positions = { a = 1, b = 2, old = 3, new = 3 }
        local next_ns, next_mark, buffers = 0, 0, {}
        vim.api.nvim_create_namespace = function()
            next_ns = next_ns + 1
            return next_ns
        end
        vim.api.nvim_buf_set_extmark = function(bufnr, _, line, _, opts)
            if line >= (line_counts[bufnr] or 1000) then
                error("Invalid 'line': out of range")
            end
            next_mark = next_mark + 1
            table.insert(extmarks, { bufnr = bufnr, line = line, text = opts.sign_text })
            return next_mark
        end
        vim.api.nvim_buf_clear_namespace = function() end
        vim.api.nvim_buf_get_extmark_by_id = function()
            return {}
        end
        vim.fn.bufadd = function(path)
            buffers[path] = buffers[path] or (vim.tbl_count(buffers) + 10)
            return buffers[path]
        end
        vim.api.nvim_buf_is_loaded = function()
            return true
        end
        vim.api.nvim_buf_line_count = function(bufnr)
            return line_counts[bufnr] or 1000
        end
        vim.fn.exists = function()
            return 0
        end
        vim.fn.nr2char = function(code)
            return utf8.char(code)
        end
        vim.filetype = {
            match = function()
                return "rust"
            end,
        }
        helper.stub_module("nio", {
            run = function(fn)
                fn()
            end,
            scheduler = function() end,
        })
        helper.stub_module("reef.ui.spinner", {
            start = function() end,
            update = function() end,
            cancel = function() end,
            stop = function(_, message)
                table.insert(spinner_stops, message)
            end,
        })
        helper.stub_module("reef.log", support.log())
        helper.stub_module("overseer", support.overseer())
        helper.stub_module("poly-test.report.view", {
            refresh_if_open = function() end,
            clear_running = function() end,
            open_unfocused = function() end,
        })
        helper.stub_module("poly-test.report.format", {
            time = function()
                return ""
            end,
        })
        helper.stub_module("poly-test.state", {
            get = function(_, default)
                return default
            end,
        })
        helper.reload("poly-test.config").setup({ open_tree_view_on_finish = false })
        local lang = helper.reload("poly-test.lang")
        lang.register(language("toy"))
        lang.register(language("toy2"))
        report = helper.reload("poly-test.report")
    end)

    after_each(function()
        helper.clear_stub_modules({
            "nio",
            "reef.ui.spinner",
            "reef.log",
            "overseer",
            "poly-test.report.view",
            "poly-test.report.format",
            "poly-test.state",
            "poly-test.config",
            "poly-test.lang",
            "poly-test.report",
        })
    end)

    describe("stale results", function()
        before_each(function()
            -- given: a file run where `old` fails
            results_by_filetype.toy = {
                ["Calc#a"] = { status = "passed" },
                ["Calc#old"] = { status = "failed", errors = { { message = "expected 1" } } },
            }
            report.process("/r", "toy", nil, test_types.FILE_TESTS)
        end)

        it("removes the old results of a reported container after a run of whole containers", function()
            -- given: `old` was renamed to `new`
            results_by_filetype.toy = { ["Calc#a"] = { status = "passed" }, ["Calc#new"] = { status = "passed" } }

            -- when
            report.process("/r", "toy", nil, test_types.FILE_TESTS)

            -- then
            assert.are.same({ "Calc#a", "Calc#new" }, snapshot_ids())
            assert.are.equal("2 Tests Passed", spinner_stops[#spinner_stops])
        end)

        it("keeps the results of the other tests after a single-test run", function()
            -- given
            results_by_filetype.toy = { ["Calc#a"] = { status = "passed" } }

            -- when
            report.process("/r", "toy", nil, test_types.CURRENT_TEST)

            -- then
            assert.are.same({ "Calc#a", "Calc#old" }, snapshot_ids())
        end)

        it("keeps the results after a report that no run gave", function()
            -- given
            results_by_filetype.toy = { ["Calc#a"] = { status = "passed" } }

            -- when
            report.process("/r", "toy")

            -- then
            assert.are.same({ "Calc#a", "Calc#old" }, snapshot_ids())
        end)

        it("keeps the results of a container that the report does not hold", function()
            -- given
            results_by_filetype.toy = { ["Other#x"] = { status = "passed" } }

            -- when
            report.process("/r", "toy", nil, test_types.FILE_TESTS)

            -- then
            assert.are.same({ "Calc#a", "Calc#old", "Other#x" }, snapshot_ids())
        end)
    end)

    it("gives the tree view only the results of the language of the last run", function()
        -- given
        results_by_filetype.toy = { ["Calc#a"] = { status = "passed" } }
        results_by_filetype.toy2 = { ["spec#b"] = { status = "passed" } }
        report.process("/r", "toy", nil, test_types.FILE_TESTS)

        -- when
        report.process("/r2", "toy2", nil, test_types.FILE_TESTS)

        -- then
        local snapshot = report.get_report_snapshot()
        assert.are.equal("toy2", snapshot.filetype)
        assert.are.same({ "spec#b" }, snapshot_ids())
    end)

    it("finds the output of a test through the adapter of its own language after a run of another language", function()
        -- given
        local opened = {}
        helper.stub_module("reef.buffer", {
            open_scratch_split = function(bufnr)
                table.insert(opened, bufnr)
            end,
        })
        results_by_filetype.toy = { ["Calc#a"] = { status = "passed", invocations = { { stdout = "calc output" } } } }
        results_by_filetype.toy2 = { ["spec#b"] = { status = "passed" } }
        report.process("/r", "toy", nil, test_types.FILE_TESTS)
        report.process("/r2", "toy2", nil, test_types.FILE_TESTS)
        state.buffer_names[0] = "/repo/Calc.toy"
        state.cursor = { 2, 0 } -- on `a`

        -- when
        report.show_test_output()

        -- then
        assert.are.equal(1, #opened)
        assert.are.same(
            {},
            vim.tbl_filter(function(n)
                return n.message:find("no output", 1, true) ~= nil
            end, state.notifications)
        )
        helper.clear_stub_modules({ "reef.buffer" })
    end)

    it("gives the current line of a test from its sign, which follows the edits since the report", function()
        -- given
        results_by_filetype.toy = { ["Calc#a"] = { status = "passed" } }
        report.process("/r", "toy", nil, test_types.FILE_TESTS)
        state.buffer_names[10] = "/repo/Calc.toy"
        vim.api.nvim_buf_get_extmark_by_id = function()
            return { 7, 0 } -- lines were added above the test
        end

        -- then
        assert.are.equal(7, report.sign_line("/repo/Calc.toy", "Calc#a"))
        assert.is_nil(report.sign_line("/repo/Calc.toy", "Calc#unknown"))
        assert.is_nil(report.sign_line("/repo/Other.toy", "Calc#a"))
    end)

    it("opens Trouble only for failures of the language of the run", function()
        -- given: an older run of another language has a failure
        vim.fn.exists = function()
            return 2
        end
        results_by_filetype.toy = { ["Calc#a"] = { status = "failed", errors = { { message = "boom" } } } }
        report.process("/r", "toy", nil, test_types.FILE_TESTS)
        local trouble_commands = function()
            return vim.tbl_filter(function(c)
                return type(c) == "string" and c:match("^Trouble") ~= nil
            end, state.commands)
        end
        assert.are.equal(1, #trouble_commands())

        -- when: a green run of another language
        results_by_filetype.toy2 = { ["spec#b"] = { status = "passed" } }
        report.process("/r2", "toy2", nil, test_types.FILE_TESTS)

        -- then
        assert.are.equal(1, #trouble_commands())
    end)

    it("skips a sign past the end of the buffer and finishes the report", function()
        -- given: the file got shorter than the position of `b`
        line_counts[10] = 2
        results_by_filetype.toy = { ["Calc#a"] = { status = "passed" }, ["Calc#b"] = { status = "passed" } }

        -- when
        report.process("/r", "toy", nil, test_types.FILE_TESTS)

        -- then
        assert.are.equal("2 Tests Passed", spinner_stops[#spinner_stops])
        local lines = vim.tbl_map(function(m)
            return m.line
        end, extmarks)
        table.sort(lines)
        assert.are.same({ 0, 1 }, lines) -- the file sign and `a`, no sign on line 2
    end)

    describe("mark_silent_buffer", function()
        --- Run the BufWinEnter autocmd of the core for a buffer.
        local function show(bufnr)
            for _, autocmd in ipairs(state.autocmds) do
                if autocmd.event == "BufWinEnter" then
                    autocmd.opts.callback({ buf = bufnr })
                end
            end
        end

        it("gives a silently loaded buffer its filetype when it shows in a window", function()
            -- given
            vim.bo[5].filetype = ""
            vim.bo[5].buftype = ""
            report.mark_silent_buffer(5)

            -- when
            show(5)

            -- then
            assert.are.equal("rust", vim.bo[5].filetype)
        end)

        it("does not track a buffer that already has a filetype", function()
            -- given
            vim.bo[6].filetype = "go"
            report.mark_silent_buffer(6)
            vim.bo[6].filetype = ""
            vim.bo[6].buftype = ""

            -- when
            show(6)

            -- then
            assert.are.equal("", vim.bo[6].filetype)
        end)
    end)
end)

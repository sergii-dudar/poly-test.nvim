local helper = require("reef.spec_helper")
local support = require("poly-test.support")

describe("poly-test.lang.lua.report", function()
    local lua_report
    local raw -- the results of the busted parser
    local marked -- buffers given to the report core as silently loaded

    before_each(function()
        helper.reset_vim()
        raw, marked = {}, {}
        helper.stub_module("reef.log", support.log())
        helper.stub_module("poly-test.lang.lua.json-parser", {
            parse_results = function()
                return raw
            end,
        })
        helper.stub_module("poly-test.report", {
            mark_silent_buffer = function(bufnr)
                table.insert(marked, bufnr)
            end,
        })
        vim.treesitter = {
            get_parser = function()
                error("no lua parser in the spec")
            end,
        }
        lua_report = helper.reload("poly-test.lang.lua.report")
    end)

    after_each(function()
        helper.clear_stub_modules({
            "reef.log",
            "poly-test.lang.lua.json-parser",
            "poly-test.report",
            "poly-test.lang.lua.report",
        })
    end)

    it("keeps the result of a literal test next to a dynamic it() of the same describe block", function()
        -- given: describe("calc") has it("adds") and it("case " .. i)
        local file = "/p/spec/calc_spec.lua"
        raw = {
            [file .. "#calc::adds"] = { status = "passed" },
            [file .. "#calc::case 1"] = { status = "passed", invocations = { {} } },
            [file .. "#calc::case 2"] = { status = "failed", invocations = { {} } },
        }
        local _, holder, index = support.local_value(lua_report, "dynamic_groups_for_file")
        debug.setupvalue(holder, index, function()
            return { { chain = "calc", line = 4 } }, { ["calc::adds"] = true }
        end)

        -- when
        local results = lua_report.parse_results({ "/report" })

        -- then
        assert.are.equal("passed", results[file .. "#calc::adds"].status)
        assert.are.equal("failed", results[file .. "#calc"].status)
        assert.is_nil(results[file .. "#calc::case 1"])
    end)

    it("loads a spec file silently and gives it to the report core for its filetype", function()
        -- given
        vim.fn.bufnr = function()
            return -1
        end
        vim.fn.bufadd = function()
            return 9
        end
        vim.api.nvim_buf_is_loaded = function()
            return false
        end
        vim.fn.getftime = function()
            return 1
        end

        -- when
        lua_report.find_test_positions("/p/spec/other_spec.lua", { silent = true })

        -- then
        assert.are.same({ 9 }, marked)
    end)
end)

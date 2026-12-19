local helper = require("reef.spec_helper")
local support = require("poly-test.support")

describe("poly-test.lang.lua.json-parser", function()
    local parser
    local entry -- the decoded line of busted.ndjson

    before_each(function()
        helper.reset_vim()
        helper.stub_module("reef.log", support.log())
        vim.fn.filereadable = function()
            return 1
        end
        vim.fn.readfile = function()
            return { "<line>" }
        end
        vim.json.decode = function()
            return entry
        end
        vim.pesc = vim.pesc or function(s)
            return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
        end
        parser = helper.reload("poly-test.lang.lua.json-parser")
    end)

    after_each(function()
        helper.clear_stub_modules({ "reef.log", "poly-test.lang.lua.json-parser" })
    end)

    it("takes the error line of a failed test from the busted message", function()
        -- given
        entry = {
            file = "/p/spec/calc_spec.lua",
            descriptions = { "calc", "fails" },
            status = "failure",
            message = "spec/calc_spec.lua:11: Expected objects to be the same.",
            trace = "",
        }

        -- when
        local results = parser.parse_results({ "/report" })

        -- then
        local result = results["/p/spec/calc_spec.lua#calc::fails"]
        assert.are.equal("failed", result.status)
        assert.are.equal(11, result.errors[1].line)
    end)

    it("gives no error line when the failure names no line of the spec file", function()
        -- given
        entry = {
            file = "/p/spec/calc_spec.lua",
            descriptions = { "calc", "fails" },
            status = "error",
            message = "attempt to call a nil value",
            trace = "\n\t[C]: in function 'error'",
        }

        -- when
        local results = parser.parse_results({ "/report" })

        -- then
        assert.is_nil(results["/p/spec/calc_spec.lua#calc::fails"].errors[1].line)
    end)
end)

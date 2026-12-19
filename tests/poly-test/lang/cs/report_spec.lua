local helper = require("reef.spec_helper")

describe("poly-test.lang.cs.report", function()
    local cs
    local state

    before_each(function()
        _, state = helper.reset_vim()
        helper.stub_module("poly-test.lang.cs.trx-xml", {
            list_report_files = function(dir)
                return { dir .. "/results.trx" }
            end,
        })
        cs = helper.reload("poly-test.lang.cs.report")
    end)

    after_each(function()
        helper.clear_stub_modules({ "poly-test.lang.cs.trx-xml", "poly-test.lang.cs.report" })
    end)

    it("deletes the report files of the parser before a run, also before a task restart", function()
        -- when
        cs.clear_reports({ "/repo/TestResults/nvim" })

        -- then
        assert.are.same({ { path = "/repo/TestResults/nvim/results.trx" } }, state.deleted_paths)
    end)
end)

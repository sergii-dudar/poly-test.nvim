local helper = require("reef.spec_helper")
local support = require("poly-test.support")

describe("overseer.component.poly_test.report", function()
    local component
    local calls
    local hooks
    local task

    before_each(function()
        helper.reset_vim()
        support.extend_vim()
        calls = {}
        local core = {}
        for _, name in ipairs({ "prepare_run", "run_started", "process", "cancel" }) do
            core[name] = function(...)
                table.insert(calls, { name, ... })
            end
        end
        helper.stub_module("poly-test.report", core)
        helper.stub_module("reef.log", support.log())
        helper.stub_module("overseer", support.overseer())
        component = helper.reload("overseer.component.poly_test.report")
        hooks =
            component.constructor({ report_dir = "/r", filetype = "toy", scope = { kind = "file", path = "/a.toy" } })
        task = { id = 7 }
    end)

    after_each(function()
        helper.clear_stub_modules({ "poly-test.report", "reef.log", "overseer", "overseer.component.poly_test.report" })
    end)

    it("declares the report dir, filetype and scope params", function()
        -- then
        assert.is_truthy(component.params.report_dir)
        assert.are.equal("string", component.params.filetype.type)
        assert.is_true(component.params.scope.optional)
    end)

    it("clears the old reports before the start and does not veto it", function()
        -- when
        local veto = hooks.on_pre_start(hooks, task)

        -- then
        assert.is_nil(veto)
        assert.are.same({ { "prepare_run", "/r", "toy" } }, calls)
    end)

    it("marks the run with its scope when the process starts", function()
        -- when
        hooks.on_start(hooks, task)

        -- then
        assert.are.same({ { "run_started", 7, "toy", { kind = "file", path = "/a.toy" } } }, calls)
    end)

    it("processes the report of a finished run", function()
        -- when
        hooks.on_complete(hooks, task, "FAILURE")

        -- then
        assert.are.same({ { "process", "/r", "toy", 7 } }, calls)
    end)

    it("gives the test type of the run to the processing of its report", function()
        -- given
        hooks = component.constructor({ report_dir = "/r", filetype = "toy", test_type = 1 })

        -- when
        hooks.on_complete(hooks, task, "SUCCESS")

        -- then
        assert.is_true(component.params.test_type.optional)
        assert.are.same({ { "process", "/r", "toy", 7, 1 } }, calls)
    end)

    it("cancels instead of processing a stopped run", function()
        -- when
        hooks.on_complete(hooks, task, "CANCELED")

        -- then
        assert.are.same({ { "cancel", 7 } }, calls)
    end)

    it("cancels on a reset and on a dispose", function()
        -- when
        hooks.on_reset(hooks, task)
        hooks.on_dispose(hooks, task)

        -- then
        assert.are.same({ { "cancel", 7 }, { "cancel", 7 } }, calls)
    end)
end)

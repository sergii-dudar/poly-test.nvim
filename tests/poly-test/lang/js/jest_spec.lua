local helper = require("reef.spec_helper")
local support = require("poly-test.support")

describe("poly-test.lang.js.jest", function()
    local jest

    before_each(function()
        helper.reset_vim()
        helper.reload("poly-test.config").setup({})
        jest = helper.reload("poly-test.lang.js.jest")
    end)

    after_each(function()
        helper.clear_stub_modules({ "poly-test.config", "poly-test.lang.js.jest" })
    end)

    it("gives the project root of the last test while a toggle of it builds", function()
        -- given: the last test is in /p1
        support.local_value(jest, "state").last = { targets = { "/p1/tests/a.test.js" }, root = "/p1" }
        local with_toggle_root = support.local_value(jest, "with_toggle_root")
        local toggle = require("poly-test.test-type").TOGGLE_LAST_DEBUG

        -- when
        local during = with_toggle_root({ test_type = toggle }, function()
            return jest.project_root()
        end)
        local other = with_toggle_root({ test_type = require("poly-test.test-type").FILE_TESTS }, function()
            return jest.project_root()
        end)

        -- then
        assert.are.equal("/p1", during)
        assert.are_not.equal("/p1", other)
        assert.are_not.equal("/p1", jest.project_root())
    end)

    it("runs the folder of a tree view group (context.dir) for a directory run", function()
        -- when
        local selection = support.local_value(jest, "resolve_test_selection")({
            test_type = require("poly-test.test-type").ALL_DIR_TESTS,
            dir = "/p/tests/unit",
        }, {})

        -- then
        assert.are.same({ targets = { "/p/tests/unit" }, filtered = false }, selection)
    end)
end)

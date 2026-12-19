local helper = require("reef.spec_helper")
local support = require("poly-test.support")

-- The parts of the tree view that work without a window: the folder of a group and the line of a test.
describe("poly-test.report.view", function()
    local view
    local sign_lines -- { [id] = line } the core gives for a test sign

    before_each(function()
        helper.reset_vim()
        support.extend_vim()
        sign_lines = {}
        vim.api.nvim_set_hl = function() end
        vim.fn.nr2char = function(code)
            return utf8.char(code)
        end
        vim.api.nvim_create_namespace = function()
            return 1
        end
        -- as the real vim.fs.dirname: the folder of "/a" is "/"
        vim.fs.dirname = function(path)
            local dir = path:match("^(.*)/[^/]*$")
            return (dir == nil or dir == "") and "/" or dir
        end
        helper.stub_module("reef.log", support.log())
        helper.stub_module("poly-test.async", { run = function() end })
        helper.stub_module("poly-test.report", {
            sign_line = function(_, id)
                return sign_lines[id]
            end,
        })
        view = helper.reload("poly-test.report.view")
    end)

    after_each(function()
        helper.clear_stub_modules({ "reef.log", "poly-test.async", "poly-test.report", "poly-test.report.view" })
    end)

    describe("the folder of a group", function()
        local function container(path)
            return { file_path = path, members = {} }
        end

        it("is the deepest folder that holds the files of every container, also in child groups", function()
            -- given
            local group = {
                containers = { container("/repo/tests/unit/a_test.py") },
                children = {
                    { containers = { container("/repo/tests/unit/deep/b_test.py") }, children = {} },
                    { containers = { container("/repo/tests/int/c_test.py") }, children = {} },
                },
            }

            -- then
            assert.are.equal("/repo/tests", support.local_value(view, "group_folder")(group))
        end)

        it("is nil when the files share no folder below the root", function()
            -- given
            local group = { containers = { container("/a/x_test.py"), container("/b/y_test.py") }, children = {} }

            -- then
            assert.is_nil(support.local_value(view, "group_folder")(group))
        end)
    end)

    describe("the line of a test for goto and rerun", function()
        local info = {
            type = "member",
            node = { id = "Calc#adds", name = "adds" },
            container_node = { name = "Calc", file_path = "/repo/calc.lua" },
        }

        before_each(function()
            support.local_value(view, "state").snapshot = {
                positions = { ["/repo/calc.lua"] = { adds = 2 } },
                qualified_positions = {},
            }
        end)

        it("is the current line of the test sign, which follows the edits since the report", function()
            -- given
            sign_lines["Calc#adds"] = 9

            -- then
            assert.are.equal(9, support.local_value(view, "member_line")(info))
        end)

        it("is the line of the report when the test has no sign", function()
            -- then
            assert.are.equal(2, support.local_value(view, "member_line")(info))
        end)
    end)
end)

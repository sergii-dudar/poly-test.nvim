local helper = require("reef.spec_helper")

describe("poly-test.lang.js.jest-json", function()
    local jest_json
    local report -- the decoded jest JSON report

    before_each(function()
        helper.reset_vim()
        helper.stub_module("reef.file", {
            read_file = function(path)
                return path:match("results%.json$") and "{}" or nil
            end,
        })
        helper.stub_module("reef.log", {
            new = function()
                return { debug = function() end, info = function() end, warn = function() end, error = function() end }
            end,
        })
        vim.json.decode = function()
            return report
        end
        jest_json = helper.reload("poly-test.lang.js.jest-json")
    end)

    after_each(function()
        helper.clear_stub_modules({ "reef.file", "reef.log", "poly-test.lang.js.jest-json" })
    end)

    it("records a test file that failed to run as a failed result on its first line", function()
        -- given: broken.test.js has a bad require, ok.test.js passes
        report = {
            testResults = {
                {
                    name = "/repo/tests/ok.test.js",
                    status = "passed",
                    message = "",
                    assertionResults = {
                        { title = "adds", ancestorTitles = {}, status = "passed", location = { line = 3 } },
                    },
                },
                {
                    name = "/repo/tests/broken.test.js",
                    status = "failed",
                    message = "  ● Test suite failed to run\n\n    Cannot find module './missing'",
                    assertionResults = {},
                },
            },
        }

        -- when
        local by_file = jest_json.parse_raw("/report/results.json")

        -- then
        assert.are.equal("passed", by_file["/repo/tests/ok.test.js"][2].invocations[1].status)
        local broken = by_file["/repo/tests/broken.test.js"][0]
        assert.are.equal("Test suite failed to run", broken.leaf)
        assert.are.equal("failed", broken.invocations[1].status)
        assert.matches("Cannot find module './missing'", broken.errors[1].message, 1, true)
        assert.are.equal(1, broken.errors[1].line)
    end)

    it("adds no extra result to a failed file whose failure is a failed test", function()
        -- given
        report = {
            testResults = {
                {
                    name = "/repo/tests/calc.test.js",
                    status = "failed",
                    message = "  ● adds › fails",
                    assertionResults = {
                        {
                            title = "fails",
                            ancestorTitles = { "adds" },
                            status = "failed",
                            failureMessages = { "expected 1" },
                            location = { line = 5 },
                        },
                    },
                },
            },
        }

        -- when
        local by_file = jest_json.parse_raw("/report/results.json")

        -- then
        assert.is_nil(by_file["/repo/tests/calc.test.js"][0])
        assert.are.equal("failed", by_file["/repo/tests/calc.test.js"][4].invocations[1].status)
    end)
end)

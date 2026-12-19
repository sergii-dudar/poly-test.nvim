local helper = require("reef.spec_helper")

describe("poly-test.lang.python.junit-xml", function()
    local junit_xml
    local content -- the XML of the report
    local run_root -- the content of .project-root next to the report (nil: no such file)

    before_each(function()
        helper.reset_vim()
        run_root = nil
        helper.stub_module("reef.file", {
            read_file = function(path)
                if path:match("/%.project%-root$") then
                    return run_root
                end
                return content
            end,
        })
        helper.stub_module("reef.log", {
            new = function()
                return { debug = function() end, info = function() end, warn = function() end, error = function() end }
            end,
        })
        helper.stub_module("poly-test.lang.python.pytest", {
            project_root = function()
                return "/repo"
            end,
        })
        vim.fn.filereadable = function(path)
            return path == "/repo/tests/test_broken.py" and 1 or 0
        end
        junit_xml = helper.reload("poly-test.lang.python.junit-xml")
    end)

    after_each(function()
        helper.clear_stub_modules({
            "reef.file",
            "reef.log",
            "poly-test.lang.python.pytest",
            "poly-test.lang.python.junit-xml",
        })
    end)

    it("records a collection error as a failed result of the module file", function()
        -- given: the report of pytest for a module with a bad import (no classname, no file)
        content = table.concat({
            '<?xml version="1.0" encoding="utf-8"?><testsuites name="pytest tests">',
            '<testsuite name="pytest" errors="1" failures="0" skipped="0" tests="1">',
            '<testcase classname="" name="tests.test_broken" time="0.000">',
            '<error message="collection failure">ImportError while importing test module</error>',
            "</testcase></testsuite></testsuites>",
        })

        -- when
        local results = junit_xml.parse_file("/report/junit.xml", "/report")

        -- then
        local result = results["/repo/tests/test_broken.py#<collection error>"]
        assert.is_truthy(result)
        assert.are.equal("failed", result.status)
        assert.are.equal(1, #result.errors)
    end)

    it("resolves the files of the report from the project root of the run, not of the current buffer", function()
        -- given: the runner wrote /run as the root next to the report; the current buffer is in /repo
        run_root = "/run\n"
        vim.fn.filereadable = function(path)
            return path == "/run/tests/test_calc.py" and 1 or 0
        end
        content = table.concat({
            '<?xml version="1.0" encoding="utf-8"?><testsuites><testsuite name="pytest" tests="1">',
            '<testcase classname="tests.test_calc" name="test_adds" time="0.001"/>',
            "</testsuite></testsuites>",
        })

        -- when
        local results = junit_xml.parse_file("/report/junit.xml", "/report")

        -- then
        assert.is_truthy(results["/run/tests/test_calc.py#test_adds"])
    end)
end)

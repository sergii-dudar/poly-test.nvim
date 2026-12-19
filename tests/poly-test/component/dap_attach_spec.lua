local helper = require("reef.spec_helper")
local support = require("poly-test.support")

describe("overseer.component.poly_test.dap_attach", function()
    local component
    local state
    local attached
    local dap
    local console_lines

    --- A component instance for a filetype.
    local function instance(filetype)
        return component.constructor({ filetype = filetype })
    end

    before_each(function()
        _, state = helper.reset_vim()
        support.extend_vim()
        attached, console_lines = {}, nil
        dap = support.dap()
        dap.session_value = {}
        helper.stub_module("dap", dap)
        helper.stub_module("dapui", {
            elements = {
                console = {
                    buffer = function()
                        return 42
                    end,
                },
            },
        })
        vim.api.nvim_buf_is_valid = function(buf)
            return buf == 42
        end
        vim.api.nvim_buf_line_count = function()
            return 3
        end
        vim.api.nvim_buf_set_lines = function(buf, first, last, _, lines)
            console_lines = { buf = buf, first = first, last = last, lines = lines }
        end
        helper.stub_module("reef.log", support.log())
        local lang = helper.reload("poly-test.lang")
        lang.register(support.toy({
            dap_output_attacher = {
                name = "toy",
                match = function(line)
                    return line:match("port (%d+)")
                end,
                attach = function(target)
                    table.insert(attached, target)
                end,
            },
        }))
        lang.register(support.toy({ id = "plain", filetypes = { "plain" } }))
        component = helper.reload("overseer.component.poly_test.dap_attach")
    end)

    after_each(function()
        helper.clear_stub_modules({
            "dap",
            "dapui",
            "reef.log",
            "poly-test.lang",
            "overseer.component.poly_test.dap_attach",
        })
    end)

    it("attaches once when the banner of the language shows in any line of the output", function()
        -- given
        local hooks = instance("toy")

        -- when
        hooks.on_output_lines(hooks, {}, { "starting", "listening on port 5005" })
        hooks.on_output_lines(hooks, {}, { "port 6006" })

        -- then
        assert.are.same({ "5005" }, attached)
    end)

    it("attaches once when one output batch has the banner twice", function()
        -- given
        local hooks = instance("toy")

        -- when
        hooks.on_output_lines(hooks, {}, { "port 5005", "port 6006" })

        -- then
        assert.are.same({ "5005" }, attached)
    end)

    it("attaches again after a restart of the task", function()
        -- given
        local hooks = instance("toy")
        hooks.on_output_lines(hooks, {}, { "port 5005" })

        -- when
        hooks.on_start(hooks, {})
        hooks.on_output_lines(hooks, {}, { "port 5005" })

        -- then
        assert.are.same({ "5005", "5005" }, attached)
    end)

    it("does not attach for a language without an attacher", function()
        -- given
        local hooks = instance("plain")

        -- when
        hooks.on_output_lines(hooks, {}, { "port 5005" })

        -- then
        assert.are.same({}, attached)
    end)

    it("writes the output lines into the DAP console", function()
        -- given
        local hooks = instance("plain")

        -- when
        hooks.on_output_lines(hooks, {}, { "a", "b" })

        -- then
        assert.are.same({ buf = 42, first = 3, last = 3, lines = { "a", "b" } }, console_lines)
        assert.are.equal("log", vim.bo[42].filetype)
    end)

    it("clears the DAP console when the task starts", function()
        -- given
        local hooks = instance("toy")

        -- when
        hooks.on_start(hooks, {})

        -- then
        assert.are.same({ buf = 42, first = 0, last = -1, lines = {} }, console_lines)
    end)

    it("reports a failed attach and stops the task, so the debuggee does not wait for a debugger", function()
        -- given
        require("poly-test.lang").register(support.toy({
            id = "broken",
            filetypes = { "brokenft" },
            dap_output_attacher = {
                name = "broken",
                match = function(line)
                    return line:match("port (%d+)")
                end,
                attach = function()
                    error("nvim-dap is not installed")
                end,
            },
        }))
        local hooks = instance("brokenft")
        local stopped = false
        local task = {
            stop = function()
                stopped = true
            end,
        }

        -- when
        hooks.on_output_lines(hooks, task, { "port 5005" })

        -- then
        assert.is_true(stopped)
        local errors = vim.tbl_filter(function(n)
            return n.level == vim.log.levels.ERROR
        end, state.notifications)
        assert.are.equal(1, #errors)
        assert.matches("poly%-test: debug attach failed: .*nvim%-dap is not installed", errors[1].message)
    end)

    it("writes nothing and raises no error when dap-ui has no console (dapui.setup not called)", function()
        -- given
        helper.stub_module("dapui", {})
        local hooks = instance("plain")

        -- when
        hooks.on_start(hooks, {})
        hooks.on_output_lines(hooks, {}, { "a" })

        -- then
        assert.is_nil(console_lines)
    end)
end)

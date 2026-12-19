-- Pipes a debug test task's output to the DAP UI console AND drives output-based DAP
-- attach for languages whose debug flow is an overseer task rather than a native
-- dap launch (Java JDWP, C# VSTest testhost).
--
-- This component is language-agnostic: the per-language "when to attach" logic
-- lives in each language module (poly-test.lang.<id>) as a
-- `dap_output_attacher = { name, match, attach }`. The task is built with a
-- `filetype` param; we resolve that language and use ONLY its attacher (so no
-- cross-language matchers run). If a language has no attacher, we just stream
-- output to the console. (The former `debug.dap_ctrl_component` of the Neovim config.)
local log = require("reef.log").new({
    name = "poly-test-dap-attach",
    filename = "poly-test.nvim.log",
    level = vim.log.levels.DEBUG,
})

--- The console buffer of dap-ui; nil when dap-ui has no console element (`dapui.setup()` not called).
---@param dapui table
---@return integer|nil
local function dapui_console_buffer(dapui)
    local console = dapui.elements and dapui.elements.console
    return console and console.buffer and console.buffer() or nil
end

local function write_to_dapui_console(lines)
    local ok_dap, dap = pcall(require, "dap")
    local ok_dapui, dapui = pcall(require, "dapui")
    if ok_dap and ok_dapui and dap.session() then
        -- Get the console buffer from dapui
        local console_buf = dapui_console_buffer(dapui)

        if console_buf and vim.api.nvim_buf_is_valid(console_buf) then
            -- Temporarily make buffer modifiable
            local modifiable = vim.bo[console_buf].modifiable
            vim.bo[console_buf].modifiable = true

            -- Get current line count
            local line_count = vim.api.nvim_buf_line_count(console_buf)

            -- Append lines to the console buffer
            vim.api.nvim_buf_set_lines(console_buf, line_count, line_count, false, lines)

            -- Restore modifiable setting
            vim.bo[console_buf].modifiable = modifiable
            vim.bo[console_buf].filetype = "log" -- highlight logs (log-highlight.nvim)
        end
    end
end

local function clean_dapui_console()
    local ok_dap, dap = pcall(require, "dap")
    local ok_dapui, dapui = pcall(require, "dapui")

    if ok_dap and ok_dapui then
        local console_buf = dapui_console_buffer(dapui)
        if console_buf and vim.api.nvim_buf_is_valid(console_buf) then
            local modifiable = vim.bo[console_buf].modifiable
            vim.bo[console_buf].modifiable = true
            -- Clear all lines
            vim.api.nvim_buf_set_lines(console_buf, 0, -1, false, {})
            vim.bo[console_buf].modifiable = modifiable
        end
    end
end

local function write_to_dapui_repl(lines)
    local ok, dap = pcall(require, "dap")
    if ok and dap.session() then
        for _, line in ipairs(lines) do
            dap.repl.append(line)
        end
    end
end

---@type overseer.ComponentFileDefinition
return {
    desc = "Pipe debug task output to the DAP UI console and drive output-based DAP attach",
    params = {
        filetype = {
            type = "string",
            optional = true,
            desc = "Filetype used to resolve the dap_output_attacher of the language",
        },
    },
    constructor = function(params)
        local attached = false
        -- nil = not resolved yet, false = none for this filetype, table = attacher
        local attacher

        ---@return poly_test.DapOutputAttacher|false
        local function resolve_attacher()
            if attacher ~= nil then
                return attacher
            end
            local ft = params and params.filetype
            local language = ft and require("poly-test.lang").for_filetype(ft) or nil
            attacher = (language and language.dap_output_attacher) or false
            log.debug(
                "resolve_attacher: filetype=" .. tostring(ft) .. " attacher=" .. tostring(attacher and attacher.name)
            )
            return attacher
        end

        --- Scan output lines for the language's attach banner; attach once.
        ---@param task overseer.Task
        ---@param lines string[]
        local function try_attach(task, lines)
            if attached or not lines then
                return
            end
            local att = resolve_attacher()
            if not att then
                return
            end
            for _, line in ipairs(lines) do
                local target = line and att.match(line)
                if target then
                    attached = true
                    log.debug("attaching via " .. att.name .. " target=" .. tostring(target))
                    -- A failed attach (nvim-dap missing, an error in a dap_attach option) must not leave the
                    -- debuggee waiting for a debugger (the JVM starts with suspend=y): report it, stop the task.
                    local ok, err = pcall(att.attach, target)
                    if not ok then
                        log.error("attach failed: " .. tostring(err))
                        vim.schedule(function()
                            vim.notify("poly-test: debug attach failed: " .. tostring(err), vim.log.levels.ERROR)
                            task:stop()
                        end)
                    end
                    break
                end
            end
        end

        return {
            on_start = function(self, task)
                -- Clear console buffer when task starts
                vim.schedule(clean_dapui_console)
                attached = false
            end,
            on_output_lines = function(self, task, lines)
                -- Per-language output-driven DAP attach (Java JDWP / C# testhost).
                -- Scans ALL provided lines (not just the first) since the banner may
                -- be preceded by other output.
                try_attach(task, lines)

                vim.schedule(function()
                    write_to_dapui_console(lines)
                    -- write_to_dapui_repl(lines)
                end)
            end,
        }
    end,
}

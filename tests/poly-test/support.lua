-- Doubles for the poly-test specs that the shared fake `vim` (reef.spec_helper) does not have: autocmds and User
-- events, tbl_keys, Overseer, nvim-dap, reef.window and a made-up language "toy".

local M = {}

--- Add the autocmd API and tbl_keys to the current fake vim. Records go to `vim._test_state`.
---@return table state
function M.extend_vim()
    local state = vim._test_state
    state.autocmds, state.events, state.augroups = {}, {}, {}
    local next_group = 0
    vim.api.nvim_create_augroup = function(name)
        next_group = next_group + 1
        state.augroups[name] = next_group
        return next_group
    end
    vim.api.nvim_create_autocmd = function(event, opts)
        table.insert(state.autocmds, { event = event, opts = opts })
        return #state.autocmds
    end
    vim.api.nvim_exec_autocmds = function(event, opts)
        table.insert(state.events, { event = event, pattern = opts.pattern, data = opts.data })
        for _, autocmd in ipairs(state.autocmds) do
            local o = autocmd.opts
            if autocmd.event == event and (o.pattern == nil or o.pattern == opts.pattern) and o.callback then
                o.callback({ event = event, match = opts.pattern, data = opts.data })
            end
        end
    end
    vim.fs.dirname = vim.fs.dirname or function(path)
        return path:match("^(.*)/[^/]*$")
    end
    vim.tbl_keys = function(t)
        local keys = {}
        for key in pairs(t) do
            table.insert(keys, key)
        end
        return keys
    end
    return state
end

--- The event patterns fired so far.
---@return string[]
function M.event_names()
    return vim.tbl_map(function(e)
        return e.pattern
    end, vim._test_state.events)
end

--- A fake overseer module: `new_task` records the spec and returns a task with start/stop/dispose/is_running.
---@return table overseer
function M.overseer()
    local state = vim._test_state
    state.tasks, state.overseer_calls = {}, {}
    local overseer = {
        STATUS = {
            PENDING = "PENDING",
            RUNNING = "RUNNING",
            SUCCESS = "SUCCESS",
            FAILURE = "FAILURE",
            CANCELED = "CANCELED",
            DISPOSED = "DISPOSED",
        },
    }
    function overseer.new_task(spec)
        local task = { id = #state.tasks + 1, spec = spec, status = "PENDING", calls = {} }
        function task:start()
            self.status = "RUNNING"
            table.insert(self.calls, "start")
        end
        function task:stop()
            table.insert(self.calls, "stop")
            self.status = "CANCELED"
        end
        function task:dispose(force)
            table.insert(self.calls, "dispose:" .. tostring(force))
            self.status = "DISPOSED"
        end
        function task:is_running()
            return self.status == "RUNNING"
        end
        function task:is_disposed()
            return self.status == "DISPOSED"
        end
        table.insert(state.tasks, task)
        return task
    end
    function overseer.run_action(task, name)
        table.insert(state.overseer_calls, "run_action " .. task.id .. " " .. name)
    end
    function overseer.open(opts)
        table.insert(state.overseer_calls, { "open", opts })
    end
    function overseer.close()
        table.insert(state.overseer_calls, "close")
    end
    return overseer
end

--- A fake nvim-dap: `session_value` decides `session()`; terminate and run are recorded.
---@return table dap
function M.dap()
    local state = vim._test_state
    state.dap_calls = {}
    local dap = { session_value = nil, adapters = {} }
    function dap.session()
        return dap.session_value
    end
    function dap.terminate()
        table.insert(state.dap_calls, "terminate")
    end
    function dap.run(config)
        table.insert(state.dap_calls, { run = config })
    end
    return dap
end

--- A fake reef.window that records the calls in `state.window_calls`.
---@return table
function M.window()
    local state = vim._test_state
    state.window_calls = {}
    local window = {}
    for _, name in ipairs({ "save_position", "preserve_cursor", "restore_position", "bot_split" }) do
        window[name] = function()
            table.insert(state.window_calls, name)
        end
    end
    return window
end

--- A no-op reef.log.
---@return table
function M.log()
    return {
        new = function()
            return { debug = function() end, info = function() end, warn = function() end, error = function() end }
        end,
    }
end

--- A made-up language "toy" (filetype `toy`): every contract field, `build_run_test_cmd` records its contexts.
---@param overrides? table
---@return poly_test.Language
function M.toy(overrides)
    local state = vim._test_state
    state.toy_builds = {}
    local language = {
        id = "toy",
        filetypes = { "toy" },
        diagnostic_source = "toy",
        trouble_source = "poly_test_toy",
        group_separator = ".",
        parse_results = function()
            return {}
        end,
        id_to_file = function() end,
        find_test_positions = function()
            return {}
        end,
        extract_error_line = function() end,
        id_to_display = function(id)
            return { container = id, member = id }
        end,
        get_test_report_dir = function()
            return "/toy/report-loaded"
        end,
        build_run_test_cmd = function(context)
            table.insert(state.toy_builds, context)
            return { cmd = { "toy", "test" }, report_dir = "/toy/report" }
        end,
    }
    for key, value in pairs(overrides or {}) do
        language[key] = value
    end
    return language
end

--- A local value of a module (a function or a table), found through the upvalues of its functions at any depth.
--- Also returns the function that holds it and the upvalue index, for `debug.setupvalue`.
---@param root table|function a module table or a function
---@param name string
---@return any value, function|nil holder, integer|nil index
function M.local_value(root, name)
    local seen, queue = {}, {}
    if type(root) == "function" then
        table.insert(queue, root)
    else
        for _, value in pairs(root) do
            if type(value) == "function" then
                table.insert(queue, value)
            end
        end
    end
    while #queue > 0 do
        local fn = table.remove(queue, 1)
        if not seen[fn] then
            seen[fn] = true
            for i = 1, 255 do
                local upvalue_name, value = debug.getupvalue(fn, i)
                if not upvalue_name then
                    break
                end
                if upvalue_name == name then
                    return value, fn, i
                end
                if type(value) == "function" then
                    table.insert(queue, value)
                end
            end
        end
    end
    return nil
end

return M

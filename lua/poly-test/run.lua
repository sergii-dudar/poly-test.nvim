-- Run layer of poly-test: starts a test run of the current buffer through Overseer (or a direct DAP launch),
-- reruns the last run, runs the last test again with the other debug flag, stops a run.
--
-- • run — start a run (inside a nio task: languages may open pickers)
-- • task_spec — the Overseer task of a run (pure: name, cmd, cwd, env, components)
-- • run_last — restart the last test task, or launch the last direct DAP debug run again
-- • toggle_debug — run the last test again with the inverted debug flag
-- • stop — stop the running test task, else the DAP session
-- • open_output — open the Overseer task list and keep the cursor where it is
-- • last — the last run
--
-- Events (`User` autocmds, data = { test_type, is_debug, filetype }), for behaviour that belongs to the user:
-- • PolyTestPrepare — a run starts, before any prompt (e.g. dispose other Overseer tasks)
-- • PolyTestStart — the prompts and the prepare hooks passed, the run starts now

local test_types = require("poly-test.test-type")
local lang = require("poly-test.lang")
local log = require("reef.log").new({
    name = "poly-test-run",
    filename = "poly-test.nvim.log",
    level = vim.log.levels.DEBUG,
})

local M = {}

---@class poly_test.LastRun
---@field language_id string
---@field filetype string
---@field is_debug boolean
---@field task? overseer.Task nil for a direct DAP launch (`dap_launch_test`)

---@type poly_test.LastRun|nil
local last_run = nil
---@type overseer.Task|nil
local own_task = nil

--- Fire a `User` event of poly-test synchronously.
---@param pattern string
---@param data table
local function fire(pattern, data)
    vim.api.nvim_exec_autocmds("User", { pattern = pattern, data = data, modeline = false })
end

--- What a test run started now covers, for the test-report tree view's running marks: taken
--- from the current buffer before any prompt can move the focus. Only scopes that cannot be
--- wrong: a single test is reported as its file (the language may refine it, see
--- `poly_test.TestCmd.scope`), everything else as nil = the whole report.
---@param context poly_test.Context
---@return poly_test.RunScope|nil
local function test_run_scope(context)
    local file = vim.api.nvim_buf_get_name(0)
    if file == "" then
        return nil
    end
    local t = context.test_type
    if t == test_types.FILE_TESTS or t == test_types.CURRENT_TEST or t == test_types.CURRENT_PARAMETRIZED_NUM_TEST then
        return { kind = "file", path = file }
    end
    -- An explicit package (tree view group rerun) is not the directory of the current file.
    if t == test_types.ALL_DIR_TESTS and not context.package_name then
        return { kind = "dir", path = vim.fs.dirname(file) }
    end
    return nil
end

--- Every language signals "nothing to run" (cancelled picker, unresolved context, missing
--- tool) with `{ cmd = { "echo", "<reason>" } }`. Such a task must not carry the report
--- component: it would delete the previous run's reports on start and then warn about
--- "no results" for a run that never happened.
---@param cmd string|string[]
---@return boolean
local function is_abort_cmd(cmd)
    return type(cmd) == "table" and cmd[1] == "echo"
end

--- Test-report scope of a run: the language's exact one when it has one, else the generic one
--- from the key press. An exact scope keeps the generic one's file as its `path`, the hint for
--- tests that have no result yet.
---@param test_cmd poly_test.TestCmd
---@param context poly_test.Context
---@return poly_test.RunScope|nil
local function run_scope(test_cmd, context)
    local generic = context and context.report_scope
    local scope = test_cmd.scope
    if not scope then
        return generic
    end
    if scope.path == nil and generic and generic.kind == "file" then
        scope = vim.tbl_extend("force", scope, { path = generic.path })
    end
    return scope
end

--- The Overseer task of a run (the former RUN_TESTS / DEBUG_TESTS templates of the Neovim config).
---@param language poly_test.Language
---@param context poly_test.Context
---@param test_cmd poly_test.TestCmd
---@param filetype string filetype of the buffer the run started from (the report component resolves the language by it)
---@return table task definition for `overseer.new_task`
function M.task_spec(language, context, test_cmd, filetype)
    local cmd = test_cmd.cmd
    local report_dir = test_cmd.report_dir
    if not report_dir then
        -- the report dir of a run in the current buffer, else the one of a loaded report
        local get_dir = language.get_run_report_dir or language.get_test_report_dir
        report_dir = get_dir and get_dir()
    end
    local components = { "on_exit_set_status" }
    if context.is_debug then
        table.insert(components, { "poly_test.dap_attach", filetype = filetype })
    end
    if is_abort_cmd(cmd) then
        -- Nothing ran: no report to parse, and nothing to clear or diagnose.
    elseif report_dir then
        table.insert(components, 1, {
            "poly_test.report",
            report_dir = report_dir,
            filetype = filetype,
            scope = run_scope(test_cmd, context),
            -- The core removes stale results only after a run of whole containers (not after a single test).
            test_type = context.test_type,
        })
    else
        table.insert(components, 1, { "on_output_quickfix", set_diagnostics = true })
        table.insert(components, 2, "on_result_diagnostics")
    end
    local spec = {
        name = context.is_debug and "DEBUG_TESTS" or "RUN_TESTS",
        cmd = cmd,
        components = components,
    }
    if test_cmd.cwd then
        spec.cwd = test_cmd.cwd
    end
    local opts = require("poly-test.config").lang(language.id) or {}
    local env = opts.env and opts.env(context)
    if type(env) == "table" and not vim.tbl_isempty(env) then
        spec.env = env
    end
    return spec
end

--- Dispose the previous test task of the plugin (a running one is force-killed; a DAP session attached to it is
--- ended first, to avoid an orphan DAP state).
local function dispose_own_task()
    local task = own_task
    if not task or task:is_disposed() then
        return
    end
    if task:is_running() then
        local ok, dap = pcall(require, "dap")
        if ok and dap.session() then
            pcall(function()
                dap.terminate()
            end)
        end
    end
    task:dispose(true) -- true = force kill
end

--- Run a guard or a prepare function: false stops the run, the string is shown as a warning.
---@param fn fun(context: poly_test.Context): boolean, string|nil
---@param context poly_test.Context
---@param default_msg? string
---@return boolean
local function passes(fn, context, default_msg)
    local ok, msg = fn(context)
    if not ok then
        msg = msg or default_msg
        if msg then
            vim.notify(msg, vim.log.levels.WARN)
        end
        return false
    end
    return true
end

--- The place of the key press: window, buffer and cursor.
---@return { win: integer, buf: integer, cursor: integer[] }
local function key_press_place()
    return {
        win = vim.api.nvim_get_current_win(),
        buf = vim.api.nvim_get_current_buf(),
        cursor = vim.api.nvim_win_get_cursor(0),
    }
end

--- Go back to the place of the key press when the user moved during the prepare hooks (prompts, a build): the
--- language builds the command from the current buffer and cursor. A jumplist entry is set first, so <C-o> returns to
--- the place the user moved to (in the same window).
---@param place { win: integer, buf: integer, cursor: integer[] }
local function return_to_key_press(place)
    if not vim.api.nvim_win_is_valid(place.win) or not vim.api.nvim_buf_is_valid(place.buf) then
        return
    end
    local moved = vim.api.nvim_get_current_win() ~= place.win
        or vim.api.nvim_win_get_buf(place.win) ~= place.buf
        or not vim.deep_equal(vim.api.nvim_win_get_cursor(place.win), place.cursor)
    if not moved then
        return
    end
    vim.cmd("normal! m'")
    vim.api.nvim_set_current_win(place.win)
    if vim.api.nvim_win_get_buf(place.win) ~= place.buf then
        vim.api.nvim_win_set_buf(place.win, place.buf)
    end
    local line = math.min(place.cursor[1], vim.api.nvim_buf_line_count(place.buf))
    pcall(vim.api.nvim_win_set_cursor, place.win, { line, place.cursor[2] })
end

--- Start a test run of the current buffer. Must run inside a nio task (languages open pickers and prompts).
---@param context poly_test.Context
---@return boolean started a run started that will give a report; false when nothing runs (no language, a guard, a
---dismissed picker, a failed prepare hook, an abort command) or a direct DAP launch of the language did not return
---true (the launch failed, or the language gives no report after a debug session)
function M.run(context)
    local place = key_press_place()
    local filetype = vim.bo.filetype
    -- A toggle (or rerun) of the last test belongs to the language of the last run, not to the current buffer.
    if context.test_type == test_types.TOGGLE_LAST_DEBUG and last_run then
        filetype = last_run.filetype
    end
    local language = lang.for_filetype(filetype)
    if not language then
        vim.notify("poly-test: test runner is not configured for: " .. tostring(filetype), vim.log.levels.WARN)
        return false
    end
    -- Guard against a run/test mix-up before any (possibly async) prompts.
    if language.can_test and not passes(language.can_test, context, "Blocked: wrong test context") then
        return false
    end
    context.report_scope = test_run_scope(context)
    local data = { test_type = context.test_type, is_debug = context.is_debug == true, filetype = filetype }
    -- End the previous run now, before anything can yield (prompts, the Java build barrier).
    -- Disposing a task makes the report core clear the tree view's "running" marks, and
    -- the view sets the marks of a rerun as soon as this function first yields: a dispose
    -- left to later would wipe them while the new run is still starting.
    fire("PolyTestPrepare", data)
    dispose_own_task()
    -- Languages can pre-populate context fields that require async prompts (e.g. multi-select);
    -- the user can add a hook (`languages.<id>.prepare`, e.g. a build before a Java run).
    if language.prepare_test_context and not passes(language.prepare_test_context, context) then
        return false
    end
    local opts = require("poly-test.config").lang(language.id) or {}
    if opts.prepare and not passes(opts.prepare, context) then
        return false
    end
    fire("PolyTestStart", data)
    -- A toggle of the last test does not depend on the cursor; the other test types do.
    if context.test_type ~= test_types.TOGGLE_LAST_DEBUG then
        return_to_key_press(place)
    end

    -- A debug-test session launched directly via dap.run (no overseer task) is not ended
    -- by the dispose above, so a debug -> regular toggle/rerun would leave it dangling, and
    -- a debug run of another test would start a second session next to it.
    local ok_dap, dap = pcall(require, "dap")
    if ok_dap and dap.session() then
        pcall(dap.terminate)
        pcall(function()
            require("dapui").close({})
        end)
    end

    if context.is_debug then
        require("overseer").close()
        -- A language can provide a direct DAP launch for tests, bypassing the overseer task
        -- lifecycle. Useful when there is no equivalent of JVM's JDWP "wait for debugger" mode
        -- (e.g. Rust test binaries).
        if language.dap_launch_test then
            -- No overseer task gets the `env` hook here (task_spec): the language puts it in its DAP config.
            local env = opts.env and opts.env(context)
            context.env = type(env) == "table" and not vim.tbl_isempty(env) and env or nil
            -- Only `true` means "a report follows": a language that returns no value (a failed launch, or no report
            -- after the debug session) must not keep the "running" marks of a rerun from the tree view.
            local launched = language.dap_launch_test(context) == true
            last_run = { language_id = language.id, filetype = filetype, is_debug = true, task = nil }
            return launched
        end
    end

    local test_cmd = language.build_run_test_cmd(context)
    local spec = M.task_spec(language, context, test_cmd, filetype)
    log.debug("run: " .. vim.inspect({ name = spec.name, cmd = spec.cmd, cwd = spec.cwd }))
    -- A second run can start while this one waits in its prompts or its prepare hook (e.g. a build): end the task
    -- that run created, so one test task runs at a time (the run whose prompts end last wins).
    dispose_own_task()
    local task = require("overseer").new_task(spec)
    own_task = task
    task:start()
    last_run = { language_id = language.id, filetype = filetype, is_debug = context.is_debug == true, task = task }
    if not context.is_debug then
        M.open_output({ enter = false })
    end
    -- An abort command ({ "echo", "<reason>" }) runs, but it gives no report.
    return not is_abort_cmd(test_cmd.cmd)
end

--- Rerun the last test: restart its Overseer task (the same command, no prompt, no prepare hook), or launch the
--- last direct DAP debug run again (its language keeps the selection for TOGGLE_LAST_DEBUG).
function M.run_last()
    if not last_run then
        vim.notify("poly-test: No last test run", vim.log.levels.WARN)
        return
    end
    if not last_run.task then
        require("poly-test.async").run(function()
            M.run({ test_type = test_types.TOGGLE_LAST_DEBUG, is_debug = true })
        end)
        return
    end
    local task = last_run.task
    if task:is_disposed() then
        vim.notify("poly-test: No last test task", vim.log.levels.WARN)
        return
    end
    if last_run.is_debug then
        -- The debug task re-attaches through its dap_attach component.
        pcall(function()
            require("dap").terminate()
        end)
    end
    require("overseer").run_action(task, "restart")
    if not last_run.is_debug then
        M.open_output({ enter = false })
    end
end

--- Run the last test again with the inverted debug flag (the language reuses its stored selection).
function M.toggle_debug()
    if not last_run then
        vim.notify("No previous test run to toggle debug for", vim.log.levels.WARN)
        return
    end
    local target = not last_run.is_debug
    require("poly-test.async").run(function()
        M.run({ test_type = test_types.TOGGLE_LAST_DEBUG, is_debug = target })
    end)
end

--- Stop the running test task of the plugin, else end the DAP session.
function M.stop()
    local task = own_task
    if task and task:is_running() then
        task:stop()
        return
    end
    local ok, dap = pcall(require, "dap")
    if ok and dap.session() then
        dap.terminate()
        return
    end
    vim.notify("poly-test: No running test", vim.log.levels.WARN)
end

--- Open the Overseer task list. The window position is saved first (`reef.window`, shared with the user's config),
--- so a key that closes the list can go back to the window of the run.
---@param opts? overseer.WindowOpts
function M.open_output(opts)
    local reef_window = require("reef.window")
    reef_window.save_position()
    require("overseer").open(opts)
    reef_window.preserve_cursor()
end

--- The last run (nil before the first one).
---@return poly_test.LastRun|nil
function M.last()
    return last_run
end

return M

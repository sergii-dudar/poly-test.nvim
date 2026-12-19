-- Report component of every poly-test run: clears the old report files before the run, marks the run in the
-- tree view, and hands the report of a finished run to the report core (signs, diagnostics, tree view).

local test_report = require("poly-test.report")
local log = require("reef.log").new({
    name = "poly-test-component",
    filename = "poly-test.nvim.log",
    level = vim.log.levels.DEBUG,
})

---@type overseer.ComponentFileDefinition
return {
    desc = "Parse the test reports of a poly-test run and show the results as signs, diagnostics and a tree view",
    params = {
        report_dir = {
            desc = "Path to the report directory or directories",
        },
        filetype = {
            type = "string",
            desc = "Filetype used to resolve the language adapter",
        },
        scope = {
            type = "opaque",
            optional = true,
            desc = "What the run covers (test_report.RunScope); nil = the whole report",
        },
        test_type = {
            type = "opaque",
            optional = true,
            desc = "Test type of the run (poly-test.test-type): after a run of whole containers, stale results go",
        },
    },
    constructor = function(params)
        log.debug(
            "constructor: report_dir=" .. tostring(params.report_dir) .. " filetype=" .. tostring(params.filetype)
        )
        return {
            -- Before the process spawns: drop the previous run's report files so a run that
            -- dies before writing its own (crash, OOM) is reported as "no results", not as
            -- the old results. Must not return false (that would veto the start).
            on_pre_start = function(self, task)
                test_report.prepare_run(params.report_dir, params.filetype)
            end,

            -- The process is spawned: the tree view shows the run as in flight until this task
            -- completes, is canceled, reset or disposed.
            on_start = function(self, task)
                test_report.run_started(task.id, params.filetype, params.scope)
            end,

            on_complete = function(self, task, status)
                log.debug("on_complete: status=" .. tostring(status) .. " report_dir=" .. tostring(params.report_dir))
                if status == require("overseer").STATUS.CANCELED then
                    -- A stopped run leaves stale (or partial) reports on disk; don't present
                    -- them as fresh results. cancel() also clears the tree view's running marks.
                    log.debug("on_complete: run canceled, skipping report processing")
                    test_report.cancel(task.id)
                    return
                end
                vim.schedule(function()
                    test_report.process(params.report_dir, params.filetype, task.id, params.test_type)
                end)
            end,

            on_reset = function(self, task)
                log.debug("on_reset")
                test_report.cancel(task.id)
            end,

            on_dispose = function(self, task)
                log.debug("on_dispose")
                test_report.cancel(task.id)
            end,
        }
    end,
}

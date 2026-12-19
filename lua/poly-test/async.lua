-- Async nvim-nio wrappers: bridging Snacks pickers and vim.ui to coroutine-based flow.
--
-- • select — async single-item picker (wraps Snacks.picker.select)
-- • input — async text input (wraps Snacks.input)
-- • multi_select — async multi-select picker with tab-toggle (the picker is reef.snacks.picker.multi_select)
-- • system — vim.system that waits without blocking Neovim
-- • run — run an async function in a new nio coroutine

local nio = require("nio")
local reef_picker = require("reef.snacks.picker")

local M = {}

M.select = nio.wrap(function(items, prompt, callback)
    Snacks.picker.select(items, { prompt = prompt }, callback)
end, 3)

--- Async text input; `default` pre-fills the field.
---@param prompt string
---@param default? string
---@return string|nil
M.input = nio.wrap(function(prompt, default, callback)
    Snacks.input({ prompt = prompt, default = default }, callback)
end, 3)

--- Multi-select picker bridged to nio.
--- Items must have a `.name` field for display.
--- Optional item `.chunks` or `.format()` customizes Snacks-highlighted display.
--- Tab toggles selection, Enter confirms.
--- Returns selected items list or nil on cancel.
---@param items table[]
---@param prompt string
---@return table[]|nil
M.multi_select = nio.wrap(reef_picker.multi_select, 3)

--- Run a command and wait for its end without blocking Neovim (inside a nio task): `vim.system` with a callback.
--- The task goes on in the main loop, not in the fast event of that callback, so the caller can use `vim.api` and
--- `vim.fn` immediately.
---@param cmd string[]
---@param opts? vim.SystemOpts
---@return vim.SystemCompleted
M.system = nio.wrap(function(cmd, opts, callback)
    vim.system(cmd, opts, vim.schedule_wrap(callback))
end, 3)

M.run = nio.run

return M

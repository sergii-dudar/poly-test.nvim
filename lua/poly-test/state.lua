-- Persistent state of poly-test (`stdpath("state")/poly-test.nvim.json`): the `open_tree_view_on_finish` toggle
-- (`<leader>tV`, `V` in the tree view). A reef.state store: `get(key, default)`, `set(key, value)`, `toggle(key, default)`.

return require("reef.state").new({ path = vim.fn.stdpath("state") .. "/poly-test.nvim.json" })

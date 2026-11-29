-- The terminal of <C-/>: at the right of the editor or at the bottom, chosen
-- with <leader>fP, and shown again at the size it was hidden at
-- (lua/taka/terminal_layout.lua).
return {
  "folke/snacks.nvim",
  keys = {
    {
      "<leader>fP",
      function()
        require("taka.terminal_layout").menu()
      end,
      desc = "Terminal position (right / bottom)",
    },
  },
  opts = function(_, opts)
    require("taka.snacks_split_size").setup()
    local layout = require("taka.terminal_layout")
    layout.setup()
    return vim.tbl_deep_extend("force", opts, { terminal = { win = layout.options() } })
  end,
}

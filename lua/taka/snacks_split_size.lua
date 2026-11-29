-- The windows snacks keeps at a side of the editor are made even in height
-- only when they stand in one column. snacks takes every window at a side for
-- one stack, sidebars of their own included: with the terminal at the right
-- (lua/taka/terminal_layout.lua) beside another window snacks keeps at the
-- right, their heights were shared out as if one stood over the other, and
-- the whole row shrank into the command line.
local M = {}

function M.setup()
  local Win = require("snacks.win")
  if Win._config_split_size then
    return
  end
  Win._config_split_size = true
  local equalize = Win.equalize
  function Win:equalize()
    if self:win_valid() and (self.opts.position == "right" or self.opts.position == "left") then
      local col = vim.api.nvim_win_get_position(self.win)[2]
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local other = vim.w[win].snacks_win
        if other and other.relative == self.opts.relative and other.position == self.opts.position then
          if vim.api.nvim_win_get_position(win)[2] ~= col then
            return
          end
        end
      end
    end
    return equalize(self)
  end
end

return M

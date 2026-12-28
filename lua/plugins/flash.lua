-- flash.nvim (s) searches from where it began, and takes the last line when
-- the buffer has shrunk below that since; on an empty last line it puts the
-- cursor at column -1, which Neovim refuses. In a terminal whose program
-- redraws its screen while Flash waited for a label, the lines went from under
-- it: the error came at every redraw, hundreds of notices. The place is set
-- to the last line, at its last column or 0, before Flash looks.
return {
  "folke/flash.nvim",
  config = function(_, opts)
    require("flash").setup(opts)
    local Search = require("flash.search")
    local call = Search._call
    function Search:_call(pos, fn)
      local buf = vim.api.nvim_win_get_buf(self.win)
      local count = vim.api.nvim_buf_line_count(buf)
      if pos[1] > count then
        local line = vim.api.nvim_buf_get_lines(buf, count - 1, count, false)[1] or ""
        pos = { count, math.max(0, #line - 1) }
      end
      return call(self, pos, fn)
    end
  end,
}

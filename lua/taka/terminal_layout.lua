-- Where the terminal of <C-/> opens: at the right of the editor, or at the
-- bottom, chosen with <leader>fP (lua/plugins/snacks-terminal.lua). Its width
-- at the right and its height at the bottom are kept apart, each as it was
-- when the terminal's window last closed: hidden and shown again, snacks makes
-- the window anew at the size the options give, and a terminal made wider or
-- taller went back to four tenths of the editor every time. They are kept for
-- the session; a restart begins at the right, four tenths wide.
local M = { position = "right" }

-- In columns or rows once a window has closed at that size; until then the
-- share of the editor.
local sizes = { right = 0.4, bottom = 0.4 }

local function width()
  return sizes.right
end

local function height()
  return sizes.bottom
end

-- The options of the terminal's window, for snacks.
function M.options()
  return { position = M.position, width = width, height = height }
end

function M.setup()
  vim.api.nvim_create_autocmd("WinClosed", {
    group = vim.api.nvim_create_augroup("config_terminal_size", { clear = true }),
    callback = function(event)
      local win = tonumber(event.match)
      if not win or not vim.api.nvim_win_is_valid(win) then
        return
      end
      local meta = vim.w[win].snacks_win
      if not meta or vim.bo[vim.api.nvim_win_get_buf(win)].filetype ~= "snacks_terminal" then
        return
      end
      if meta.position == "right" then
        sizes.right = vim.api.nvim_win_get_width(win)
      elseif meta.position == "bottom" then
        sizes.bottom = vim.api.nvim_win_get_height(win)
      end
    end,
  })
end

-- The terminals moved to `position`, "right" or "bottom", and those opened
-- after opened there. Their shells keep running: a window shown is closed and
-- made again, its buffer and its job left as they are. A terminal shown in
-- another tab stays where it is, and one running a command of its own in a
-- float is no shell of <C-/> and is left alone.
function M.set(position)
  assert(position == "right" or position == "bottom")
  if position == M.position then
    return
  end
  local current = vim.api.nvim_get_current_win()
  local reopen = {}
  for _, term in ipairs(Snacks.terminal.list()) do
    local other_tab = term:win_valid() and not term:on_current_tab()
    if not other_tab and not term.cmd and (term.opts.position == "right" or term.opts.position == "bottom") then
      if term:win_valid() then
        reopen[#reopen + 1] = { term = term, focused = term.win == current }
        term:hide()
      end
      term.opts.position = position
      term.opts.wo.winfixwidth = position == "right"
      term.opts.wo.winfixheight = position == "bottom"
      term.opts.width = width
      term.opts.height = height
    end
  end
  M.position = position
  Snacks.config.terminal.win.position = position
  for _, item in ipairs(reopen) do
    item.term:show()
  end
  if vim.api.nvim_win_is_valid(current) then
    vim.api.nvim_set_current_win(current)
  end
  for _, item in ipairs(reopen) do
    if item.focused then
      item.term:focus()
    end
  end
end

-- <leader>fP: the position chosen from a list; nothing changes when it is
-- left without a choice.
function M.menu()
  Snacks.picker.select({ "right", "bottom" }, {
    prompt = "Terminal position",
    format_item = function(value)
      return (value == "right" and "Right" or "Bottom") .. (value == M.position and " (now)" or "")
    end,
  }, function(value)
    if value then
      M.set(value)
    end
  end)
end

return M

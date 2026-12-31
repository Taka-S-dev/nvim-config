-- One place to open every list from, <leader>L: the lists of this config
-- were each under a key of their own, in groups of their own (d, h, j), and
-- the marked lines had none. Each row says how many it holds where that is
-- known at once, and the key that opens it, to be learnt from here; Enter
-- opens the list itself, as its key does.
local M = {}

-- The name snacks remembers the menu under once closed, as it does each picker.
local SOURCE = "lists"

-- What the trace shown holds, its title and steps.
local function trace_count()
  local state = require("taka.trace").state()
  if not state.trace then
    return "none open"
  end
  local title = state.trace.title ~= "" and state.trace.title or vim.fn.fnamemodify(state.path, ":t:r")
  return ("%s, %d steps"):format(title, #state.rows)
end

-- The rows, the marks put in the code first and then what the editor keeps:
-- a label, the key, what it opens, and how many it holds (a function, so the
-- counts are read when the menu opens, not when it is made).
M.rows = {
  {
    label = "Debug lines",
    key = "<leader>dl",
    open = function()
      require("taka.debug_lines").list()
    end,
    count = function()
      return require("taka.debug_lines").count()
    end,
  },
  {
    label = "Pins",
    key = "<leader>jM",
    open = function()
      require("taka.pins").list()
    end,
    count = function()
      return require("taka.pins").count()
    end,
  },
  {
    label = "Trace",
    key = "<leader>ja",
    open = function()
      require("taka.trace").toggle_panel()
    end,
    count = trace_count,
  },
  {
    label = "Marked lines",
    key = "<leader>hm",
    open = function()
      require("taka.line_marks").list()
    end,
    count = function()
      return #require("taka.line_marks").items()
    end,
  },
  {
    label = "Lit words",
    key = "<leader>ho",
    open = function()
      require("taka.words").toggle_panel()
    end,
    count = function()
      return #require("taka.words").lit()
    end,
  },
  {
    label = "Marks (a-z, A-Z)",
    key = "<leader>sm",
    open = function()
      Snacks.picker.marks()
    end,
  },
  {
    label = "Jump stack",
    key = "<leader>jy",
    open = function()
      require("taka.jump_stack").toggle()
    end,
  },
  {
    label = "Notifications",
    key = "<leader>n",
    open = function()
      Snacks.picker.notifications()
    end,
  },
  {
    label = "Quickfix",
    key = "<leader>sq",
    open = function()
      Snacks.picker.qflist()
    end,
    count = function()
      return #vim.fn.getqflist()
    end,
  },
  {
    label = "Last search, opened again",
    key = "<leader>sR",
    open = function()
      -- The picker closed last is this menu: the one before it is meant.
      Snacks.picker.resume({ exclude = { SOURCE } })
    end,
  },
  {
    label = "Every other list",
    open = function()
      Snacks.picker.pickers()
    end,
  },
}

-- The rows with their counts, read now. A count that fails leaves its row
-- without one: the menu is still there to open the list.
function M.items()
  local out = {}
  for index, row in ipairs(M.rows) do
    local ok, count = true, nil
    if row.count then
      ok, count = pcall(row.count)
    end
    out[#out + 1] = {
      idx = index,
      text = row.label,
      row = row,
      count = ok and count ~= nil and tostring(count) or "",
    }
  end
  return out
end

local function pad(text, width)
  return text .. string.rep(" ", width - vim.fn.strdisplaywidth(text) + 2)
end

-- <leader>L: the menu of lists.
function M.open()
  local items = M.items()
  local label, count = 0, 0
  for _, item in ipairs(items) do
    label = math.max(label, vim.fn.strdisplaywidth(item.text))
    count = math.max(count, vim.fn.strdisplaywidth(item.count))
  end
  Snacks.picker({
    source = SOURCE,
    title = "Lists",
    items = items,
    -- A list holding nothing is dimmed, so what holds some stands out.
    format = function(item)
      return {
        { pad(item.text, label) },
        {
          pad(item.count, count),
          (item.count:match("^0?$") or item.count == "none open") and "SnacksPickerComment" or "SnacksPickerLabel",
        },
        { item.row.key or "", "SnacksPickerComment" },
      }
    end,
    layout = { preset = "select" },
    preview = false,
    confirm = function(picker, item)
      picker:close()
      if item then
        -- After the menu has gone, so a list that opens a picker of its own
        -- is not shut with it.
        vim.schedule(item.row.open)
      end
    end,
  })
end

return M

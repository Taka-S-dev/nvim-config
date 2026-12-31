-- The tools this config adds, each set up here: its keys, commands and
-- autocommands. Read once the plugins are up, on VeryLazy
-- (lua/config/lazy.lua), after keymaps.lua and autocmds.lua, which hold only
-- keys and autocommands of the config's own.

-- A key that calls `fn` of a tool with `...`, the tool looked up when it is
-- pressed.
local function key(mode, lhs, module, fn, desc, ...)
  local args = { ... }
  vim.keymap.set(mode, lhs, function()
    require(module)[fn](unpack(args))
  end, { desc = desc })
end

-- Several words lit at once, <leader>hh and friends (lua/taka/words.lua).
require("taka.words")
key({ "n", "x" }, "<leader>hh", "taka.words", "toggle", "Light this word / put it out")
key("n", "<leader>ho", "taka.words", "toggle_panel", "Lit words panel")
key("n", "<leader>hn", "taka.words", "jump", "Next lit word")
key("n", "<leader>hp", "taka.words", "jump", "Previous lit word", true)
key("n", "<leader>hc", "taka.words", "clear", "Put every word out")

-- Lines tinted as marks to come back to, <leader>hl and friends
-- (lua/taka/line_marks.lua).
require("taka.line_marks")
key({ "n", "x" }, "<leader>hl", "taka.line_marks", "toggle", "Mark this line / take it off")
key("n", "<leader>hj", "taka.line_marks", "jump", "Next marked line")
key("n", "<leader>hk", "taka.line_marks", "jump", "Previous marked line", true)
key("n", "<leader>hm", "taka.line_marks", "list", "List the marked lines")
key("n", "<leader>hL", "taka.line_marks", "clear", "Take every line mark off")

-- Where the marks of a file are, in a strip at the right edge of each window,
-- <leader>uM to put it away and show it again (lua/taka/overview.lua).
require("taka.overview")
key("n", "<leader>uM", "taka.overview", "toggle", "Toggle the strip of marks")

-- The scope line, pinned in place with <leader>jl (lua/taka/scope_pin.lua).
require("taka.scope_pin")
key("n", "<leader>jl", "taka.scope_pin", "toggle", "Pin the scope line")

-- The right click menu, for reading with the mouse: the definition of the
-- word clicked, peeked (<leader>jp) or jumped to (<C-]>), by GTAGS or a
-- language server (lua/taka/gtags/). The menu moves the cursor to the word
-- first ('mousemodel' popup_setpos). Neovim's own "Go to definition" there
-- asks a language server only, and finds nothing in C read with GTAGS.
vim.cmd([[
  anoremenu 500.1 PopUp.Peek\ definition <Cmd>lua require("taka.gtags").peek(vim.fn.expand("<cword>"))<CR>
  anoremenu 500.2 PopUp.Jump\ to\ definition <Cmd>lua require("taka.gtags").jump(vim.fn.expand("<cword>"), "menu")<CR>
  anoremenu 500.3 PopUp.-gtags- <Nop>
]])

-- Pinned lines with notes, <leader>jm and <leader>jM, the notes put away with
-- <leader>uN (lua/taka/pins/).
require("taka.pins")
key("n", "<leader>jm", "taka.pins", "add", "Pin this line with a note")
key("n", "<leader>jM", "taka.pins", "list", "Find a pin")
key("n", "<leader>jo", "taka.pins", "toggle_panel", "Pins panel (arrange)")
Snacks.toggle({
  name = "Pin notes",
  get = function()
    return require("taka.pins").notes_shown()
  end,
  set = function(on)
    require("taka.pins").show_notes(on)
  end,
}):map("<leader>uN")

-- Comparing two windows: where they differ in a strip on the right, the wheel
-- scrolling both, q ending it, and a pane below with the change under the
-- cursor from both sides, <leader>uP (lua/taka/diff/).
require("taka.diff").pane_toggle:map("<leader>uP")

-- Call trees from GTAGS, <leader>jh and <leader>jH
-- (lua/taka/call_tree/init.lua).
require("taka.call_tree")
key("n", "<leader>jh", "taka.call_tree", "start", "Call tree: callers", "callers")
key("n", "<leader>jH", "taka.call_tree", "start", "Call tree: callees", "callees")

-- The jumps the cursor is inside now, <leader>jy (lua/taka/jump_stack.lua).
require("taka.jump_stack")
key("n", "<leader>jy", "taka.jump_stack", "toggle", "Jump stack")

-- A trace through the code, written down step by step elsewhere and shown in
-- the code and in a panel, <leader>ja (lua/taka/trace/).
require("taka.trace")
key("n", "<leader>ja", "taka.trace", "toggle_panel", "Trace panel")
key("n", "<leader>jA", "taka.trace", "pick", "Choose a trace")
key("n", "]n", "taka.trace", "step", "Next trace step", 1)
key("n", "[n", "taka.trace", "step", "Previous trace step", -1)
key("n", "<leader>jn", "taka.trace", "edit_here", "Edit the note of the trace step")
Snacks.toggle({
  name = "Trace notes",
  get = function()
    return require("taka.trace").notes_shown()
  end,
  set = function(on)
    require("taka.trace").show_notes(on)
  end,
}):map("<leader>uR")

-- Where a C name is written to, <leader>jw (lua/taka/writes.lua).
require("taka.writes")
key("n", "<leader>jw", "taka.writes", "show", "Where this name is written to")

-- Debug lines put in for a run and taken out again, <leader>di and friends;
-- an agent puts its own in from the command line (lua/taka/debug_lines.lua).
require("taka.debug_lines")
key("n", "<leader>di", "taka.debug_lines", "insert", "Put a debug line in below")
key("x", "<leader>di", "taka.debug_lines", "mark_selection", "Make the lines selected debug lines")
key("n", "<leader>dl", "taka.debug_lines", "list", "List the debug lines")
key("n", "<leader>dL", "taka.debug_lines", "list", "List the debug lines (search every file)", true)
key("n", "<leader>dx", "taka.debug_lines", "clear", "Take debug lines out")
key("n", "<leader>dj", "taka.debug_lines", "jump", "Go to the debug line this log line names")
key("n", "<leader>dg", "taka.debug_lines", "set_group", "Group of the debug lines")

-- Every list above, and a few of the editor's, opened from one menu with how
-- many each holds, <leader>L (lua/taka/lists.lua).
-- LazyVim has its changelog on this key, seldom opened: L is for lists.
key("n", "<leader>L", "taka.lists", "open", "Lists")

-- A bar to find text in the file, buttons and all, <leader>sf
-- (lua/taka/find.lua).
key({ "n", "x" }, "<leader>sf", "taka.find", "open", "Find in this file (a bar)")

-- A path:line copied from somewhere, opened at the line, <leader>fo
-- (lua/taka/open_path.lua).
require("taka.open_path")
key("n", "<leader>fo", "taka.open_path", "open", "Open the path:line in the clipboard")

-- Optional :C, :Cf and :Zi; defines nothing where the picker is not installed.
require("taka.cd_picker")

-- Macros and enum values told apart in C, where they are used
-- (lua/taka/c_macros.lua).
require("taka.c_macros")

-- The text selected, lit where else it stands (lua/taka/selection_matches.lua).
require("taka.selection_matches")
-- The word under the cursor, lit where else it stands (lua/taka/cursor_word.lua).
require("taka.cursor_word")
-- The rg options typed after ` -- ` in the grep picker, searched only once
-- they are whole (lua/taka/grep_args.lua).
require("taka.grep_args").setup()
-- Searches and previews that read files in Shift-JIS as the editor does
-- (lua/taka/grep_encoding.lua).
require("taka.grep_encoding").setup()

-- A number in every base: the literal under the cursor, the expression
-- selected, or one typed to :Radix (lua/taka/radix.lua). A macro's name, or
-- an expression with names in it, is worked out from GTAGS
-- (lua/taka/macro_value.lua), which the arithmetic itself knows nothing of.
local function macro_value(text)
  require("taka.macro_value").show(text)
end
key({ "n", "x" }, "<leader>cb", "taka.radix", "show", "Number or macro in dec, hex and binary", macro_value)
vim.api.nvim_create_user_command("Radix", function(command)
  require("taka.radix").command(command.args, macro_value)
end, { nargs = "+", desc = "An expression of numbers or macros in dec, hex and binary" })

-- The blocks of C that #if leaves out for macros set for the session, grey,
-- <leader>cp and :Defines (lua/taka/inactive.lua).
require("taka.inactive")
key("n", "<leader>cp", "taka.inactive", "ask", "Macros for #if (grey what is left out)")

-- The Japanese input method off on leaving Insert mode or the command line, so
-- Space in Normal mode reaches <leader> (lua/taka/ime.lua).
require("taka.ime")

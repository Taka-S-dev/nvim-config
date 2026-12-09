-- gtags and ctags: jumps, the peek, index builds, the statusline
-- (lua/taka/gtags/).
return function(T)
  local results, skip, check, expect, temp_dir, write, need, run, key, floats, press, reset_editor, c_project =
    T.results,
    T.skip,
    T.check,
    T.expect,
    T.temp_dir,
    T.write,
    T.need,
    T.run,
    T.key,
    T.floats,
    T.press,
    T.reset_editor,
    T.c_project

  check("gtags: <leader>jb builds in the background and <C-]> lands on the definition", function()
    need("gtags", "global")
    local dir = c_project()
    vim.api.nvim_set_current_dir(dir)
    vim.cmd.edit(dir .. "/main.c")
    local started = vim.uv.hrtime()
    key("<leader>jb")()
    expect((vim.uv.hrtime() - started) / 1e6 < 1000, "the build key did not return at once")
    expect(
      vim.wait(30000, function()
        return vim.uv.fs_stat(dir .. "/GTAGS") ~= nil and not tostring(vim.g.background_activity):find("Building")
      end, 50),
      "GTAGS was not built"
    )

    vim.cmd.edit(dir .. "/main.c")
    vim.fn.cursor(5, 12)
    expect(vim.fn.expand("<cword>") == "target_fn", "the cursor is not on the call")
    local from = vim.api.nvim_get_current_buf()
    key("<C-]>")()
    expect(
      vim.wait(15000, function()
        return vim.api.nvim_get_current_buf() ~= from
      end, 20),
      "the jump did not happen"
    )
    local landed = vim.fn.expand("%:t") .. ":" .. vim.fn.line(".")
    -- The statusline says how many it found, not only that global answered.
    local reported = tostring(vim.g.background_activity)

    -- A name global once came back empty for is asked again the next time,
    -- not remembered as having no definition until Neovim is restarted.
    local global = require("taka.lib.gtags_global")
    local real_run, asked = global.run, 0
    global.run = function(root, args, done)
      asked = asked + 1
      if asked == 1 then
        return done("")
      end
      return real_run(root, args, done)
    end
    local notify = vim.notify
    vim.notify = function() end
    local second
    local ok, err = pcall(function()
      for attempt = 1, 2 do
        vim.cmd.edit(dir .. "/main.c")
        vim.fn.cursor(3, 5)
        key("<C-]>")()
        vim.wait(5000, function()
          return asked >= attempt
        end, 20)
        vim.wait(200)
      end
      second = vim.fn.expand("%:t") .. ":" .. vim.fn.line(".")
    end)
    global.run, vim.notify = real_run, notify
    reset_editor()
    expect(ok, tostring(err))
    expect(landed == "lib.c:1", "landed on " .. landed)
    expect(reported:find("(global, 1 found)", 1, true), "the statusline said: " .. reported)
    expect(asked == 2 and second == "main.c:3", ("global asked %d times, the second jump on %s"):format(asked, second))
  end)
  -- A line of `global -x` with a space in its path: read as one word, the path
  -- was cut at the space, every jump went to a folder, and the rest of the
  -- path was taken for the source line. The path is the words that name a
  -- file, as global pads its columns with spaces.
  check("gtags: a path with a space in a global -x line is read whole", function()
    local global = require("taka.lib.gtags_global")
    local dir = temp_dir() .. "/my project"
    write(dir .. "/src dir/a b.c", { "int helper(int x)" })
    write(dir .. "/plain.c", { "int g;" })
    local absolute = vim.fs.normalize(dir) .. "/src dir/a b.c"
    local function read(line, root)
      local name, lnum, path, text = global.x_line(line, root, {})
      return ("%s|%s|%s|%s"):format(tostring(name), tostring(lnum), tostring(path), vim.trim(text or ""))
    end
    local cases = {
      {
        ("helper             1 %s int helper(int x)"):format(absolute),
        nil,
        "helper|1|" .. absolute .. "|int helper(int x)",
      },
      { "helper             1 src dir/a b.c    int helper(int x)", dir, "helper|1|src dir/a b.c|int helper(int x)" },
      { "g                  1 plain.c          int g;", dir, "g|1|plain.c|int g;" },
      -- No file by that name: the first word, as before.
      { "z                  9 gone.c  int z;", dir, "z|9|gone.c|int z;" },
      { "not a line of global", dir, "nil|nil|nil|" },
    }
    for _, case in ipairs(cases) do
      local got = read(case[1], case[2])
      expect(got == case[3], ("%q read as %s"):format(case[1], got))
    end
  end)

  -- The jump in a project whose folder has a space in its name.
  check("gtags: <C-]> lands on the definition in a folder with a space", function()
    need("gtags", "global")
    local dir = temp_dir() .. "/my project"
    write(dir .. "/lib.c", { "int target_fn(void)", "{", "    return 42;", "}" })
    write(dir .. "/main.c", { "int target_fn(void);", "", "int main(void)", "{", "    return target_fn();", "}" })
    run({ "gtags" }, dir)
    local landed
    local ok, err = pcall(function()
      vim.cmd.edit(vim.fn.fnameescape(dir .. "/main.c"))
      vim.fn.cursor(5, 12)
      local from = vim.api.nvim_get_current_buf()
      key("<C-]>")()
      vim.wait(15000, function()
        return vim.api.nvim_get_current_buf() ~= from
      end, 20)
      landed = vim.fn.expand("%:t") .. ":" .. vim.fn.line(".")
    end)
    reset_editor()
    expect(ok, tostring(err))
    expect(landed == "lib.c:1", "landed on " .. tostring(landed))
  end)

  -- The file of a definition cut short since GTAGS was made, its line gone:
  -- the jump and the peek go to the last line there is. They put the cursor
  -- past the end, an error raised after the jump was on the tag stack, and
  -- the peek left open with no key to close it.
  check("gtags: <C-]> and the peek go to the last line when the definition's is gone", function()
    need("gtags", "global")
    local dir = temp_dir()
    local lib = {}
    for i = 1, 10 do
      lib[i] = "/* line " .. i .. " */"
    end
    vim.list_extend(lib, { "int target_fn(void)", "{", "    return 42;", "}" })
    write(dir .. "/lib.c", lib)
    write(dir .. "/main.c", { "int target_fn(void);", "", "int main(void)", "{", "    return target_fn();", "}" })
    run({ "gtags" }, dir)
    local seen = {}
    local ok, err = pcall(function()
      vim.cmd.edit(dir .. "/lib.c")
      vim.api.nvim_buf_set_lines(0, 3, -1, false, {})
      vim.cmd("messages clear")
      vim.v.errmsg = ""
      vim.cmd.edit(dir .. "/main.c")
      vim.fn.cursor(5, 12)
      local from = vim.api.nvim_get_current_buf()
      key("<C-]>")()
      vim.wait(15000, function()
        return vim.api.nvim_get_current_buf() ~= from
      end, 20)
      vim.wait(200)
      seen.jumped = vim.fn.expand("%:t") .. ":" .. vim.fn.line(".")
      vim.cmd.edit(dir .. "/main.c")
      vim.fn.cursor(5, 12)
      local before = #floats()
      key("<leader>jp")()
      vim.wait(15000, function()
        return #floats() > before
      end, 20)
      vim.wait(200)
      local peek = floats()[#floats()]
      seen.peeked = peek and vim.api.nvim_win_get_cursor(peek)[1]
      seen.errors = vim.v.errmsg .. vim.fn.execute("messages"):gsub("%s+", " ")
    end)
    reset_editor()
    expect(ok, tostring(err))
    expect(seen.jumped == "lib.c:3", "the jump went to " .. tostring(seen.jumped))
    expect(seen.peeked ~= nil, "the peek did not open")
    expect(not seen.errors:find("out of range", 1, true), "an error was raised: " .. seen.errors)
  end)

  -- GTAGS is not brought up to date by an edit, and lines added above a
  -- definition carried the jump that many lines off. The line GTAGS keeps is
  -- looked for: in the buffer for an edit not saved, in the file for one made
  -- outside, and the number GTAGS gives is kept where the line stands twice.
  check("gtags: <C-]> finds a definition moved by an edit GTAGS has not seen", function()
    need("gtags", "global")
    local dir = c_project()
    run({ "gtags" }, dir)
    local function jump()
      vim.cmd.edit(dir .. "/main.c")
      vim.fn.cursor(5, 12)
      local from = vim.api.nvim_get_current_buf()
      key("<C-]>")()
      vim.wait(15000, function()
        return vim.api.nvim_get_current_buf() ~= from
      end, 20)
      return vim.fn.expand("%:t") .. ":" .. vim.fn.line(".")
    end
    local landed = {}
    local ok, err = pcall(function()
      vim.cmd.edit(dir .. "/lib.c")
      vim.api.nvim_buf_set_lines(0, 0, 0, false, { "/* one */", "/* two */", "/* three */" })
      landed[#landed + 1] = jump()
      vim.api.nvim_buf_set_lines(
        vim.fn.bufnr(dir .. "/lib.c"),
        -1,
        -1,
        false,
        { "#if 0", "int target_fn(void)", "#endif" }
      )
      landed[#landed + 1] = jump()
      vim.cmd("silent! %bwipeout!")
      write(dir .. "/lib.c", { "/* one */", "/* two */", "int target_fn(void)", "{", "    return 42;", "}" })
      landed[#landed + 1] = jump()
    end)
    vim.cmd("silent! %bwipeout!")
    reset_editor()
    expect(ok, tostring(err))
    expect(vim.deep_equal(landed, { "lib.c:4", "lib.c:1", "lib.c:3" }), "landed on " .. vim.inspect(landed))
  end)
  -- Types `text` into the list of names and waits until it is narrowed to
  -- it: the list holds every name from the start, so having items says
  -- nothing about what was typed. The texts of the items are returned.
  local function type_name(picker, text)
    local input = picker.input.win.buf
    vim.api.nvim_buf_set_lines(input, 0, -1, false, { text })
    vim.api.nvim_exec_autocmds("TextChanged", { buffer = input })
    vim.wait(5000, function()
      return picker.matcher.pattern == text and not picker:is_active()
    end, 20)
    return vim.tbl_map(function(item)
      return item.text
    end, picker:items())
  end
  -- <C-]>, <leader>jp and <leader>jw open the list of names on a blank line,
  -- and on the bare " *" of a block comment, too, each doing with the name
  -- what it does on a word: jump, peek, and the writes list. <C-]> did
  -- nothing on a blank line, jw warned.
  check("gtags: <C-]>, jp and jw list names on a blank line, each to its own end", function()
    need("gtags", "global", "rg")
    local dir = c_project()
    write(
      dir .. "/lib.c",
      { "", "int target_fn(void)", "{", "    return 42;", "}", "int vv; void w(void) { vv = 1; }", "/*", " *", " */" }
    )
    run({ "gtags" }, dir)
    vim.api.nvim_set_current_dir(dir)
    local function choose(lhs, name)
      vim.cmd.edit(dir .. "/lib.c")
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      key(lhs)()
      local picker
      vim.wait(3000, function()
        picker = Snacks.picker.get({ source = "gtags_names" })[1]
        return picker ~= nil
      end, 20)
      if not picker then
        return "no list"
      end
      type_name(picker, name)
      picker:action("confirm")
      return "chosen"
    end
    local seen = {}
    local ok, err = pcall(function()
      seen.jump = choose("<C-]>", "target_fn")
      vim.wait(5000, function()
        return vim.fn.line(".") == 2
      end, 20)
      seen.jump = seen.jump .. ":" .. vim.fn.line(".")
      seen.peek = choose("<leader>jp", "target_fn")
      -- The peek's window alone, told by its statuscolumn: the windows of the
      -- list just closed are still up as well.
      local function peeks()
        return #vim.tbl_filter(function(win)
          return vim.wo[win].statuscolumn:find("v:lnum +", 1, true) ~= nil
        end, floats())
      end
      vim.wait(5000, function()
        return peeks() > 0
      end, 20)
      seen.peek = seen.peek .. ":" .. peeks()
      reset_editor()
      seen.writes = choose("<leader>jw", "vv")
      -- The list of writes is a picker of its own; the quickfix list it is
      -- made from is what is checked.
      vim.wait(5000, function()
        return vim.fn.getqflist({ title = 1 }).title == "Writes to vv"
      end, 20)
      seen.writes = seen.writes .. ":" .. vim.fn.getqflist({ title = 1 }).title
      -- <C-]> on the bare " *" of a block comment, line 8: the list, not a
      -- jump looked for the star.
      for _, picker in ipairs(Snacks.picker.get()) do
        picker:close()
      end
      vim.cmd.edit(dir .. "/lib.c")
      vim.api.nvim_win_set_cursor(0, { 8, 0 })
      key("<C-]>")()
      vim.wait(3000, function()
        return Snacks.picker.get({ source = "gtags_names" })[1] ~= nil
      end, 20)
      seen.star = Snacks.picker.get({ source = "gtags_names" })[1] ~= nil
    end)
    for _, picker in ipairs(Snacks.picker.get()) do
      picker:close()
    end
    reset_editor()
    expect(ok, tostring(err))
    expect(seen.jump == "chosen:2", "<C-]> from the list: " .. tostring(seen.jump))
    expect(seen.peek == "chosen:1", "jp from the list: " .. tostring(seen.peek))
    expect(seen.writes == "chosen:Writes to vv", "jw from the list: " .. tostring(seen.writes))
    expect(seen.star, "<C-]> on a bare ' *' did not open the list of names")
  end)
  -- <leader>jb and <leader>jB ask before every rebuild, the folder named,
  -- and No is what Enter gives. They asked only where no index was yet, so a
  -- key pressed by mistake started a rebuild unasked.
  check("gtags: <leader>jb and jB ask before rebuilding an index that exists", function()
    need("gtags", "global")
    local dir = c_project()
    run({ "gtags" }, dir)
    local before = vim.uv.fs_stat(dir .. "/GTAGS").mtime.sec
    local asked, confirm = {}, vim.fn.confirm
    vim.fn.confirm = function(prompt, _, default)
      asked[#asked + 1] = { prompt = prompt, default = default }
      return 2 -- No
    end
    local ok, err = pcall(function()
      vim.cmd.edit(dir .. "/main.c")
      key("<leader>jb")()
      vim.wait(300)
      key("<leader>jB")()
      vim.wait(300)
    end)
    vim.fn.confirm = confirm
    reset_editor()
    expect(ok, tostring(err))
    expect(#asked == 2, ("asked %d times, not 2"):format(#asked))
    expect(
      asked[1] and asked[1].prompt:find("Rebuild the GTAGS in", 1, true) and asked[1].prompt:find(dir, 1, true),
      "jb asked: " .. tostring(asked[1] and asked[1].prompt)
    )
    expect(asked[1] and asked[1].default == 2, "jb's default answer is not No")
    expect(
      asked[2] and asked[2].prompt:find("ctags", 1, true) and asked[2].default == 2,
      "jB asked: " .. tostring(asked[2] and asked[2].prompt)
    )
    expect(vim.uv.fs_stat(dir .. "/GTAGS").mtime.sec == before, "GTAGS was rebuilt after No")
    expect(vim.uv.fs_stat(dir .. "/tags") == nil, "a tags file was made after No")
  end)
  -- A session opened over ssh will not pass through scoop's `current`
  -- junctions, the shims' included, so the tools this config runs are found in
  -- the folder of their version, down a path with no junction in it. Only where
  -- scoop put a shim for them.
  -- Where names are compared without case, as on Windows, a folder named gtags
  -- was taken for a GTAGS: the files beside it were looked up in an index that
  -- is not there. Only a file named GTAGS makes a root.
  check("gtags root: a GTAGS file makes one, a folder named gtags does not", function()
    local dir = temp_dir()
    write(dir .. "/src/a.c", { "int a;" })
    vim.fn.mkdir(dir .. "/src/gtags", "p")
    local root = require("taka.lib.gtags_global").root
    local before = root(dir .. "/src/a.c")
    write(dir .. "/GTAGS", { "" })
    local after = root(dir .. "/src/a.c")
    expect(before == nil, "a folder named gtags made a root: " .. tostring(before))
    expect(
      after and vim.fs.normalize(after) == vim.fs.normalize(dir),
      "the GTAGS above was not found: " .. tostring(after)
    )
  end)

  -- The root is found by asking each folder up for its names, not by reading
  -- every name in it: with many files in a folder, or on a share, that was
  -- slow, and it is asked as files are opened. The nearest folder with any of
  -- the names is the root, and a file named gtags is no GTAGS.
  check("gtags root: found without reading the folders up, the nearest first", function()
    local dir = temp_dir()
    write(dir .. "/p/sub/deep/a.c", { "int a;" })
    vim.fn.mkdir(dir .. "/p/.git", "p")
    vim.fn.mkdir(dir .. "/p/sub/.svn", "p")
    local global = require("taka.lib.gtags_global")
    local listing = vim.fs.dir
    local read = 0
    local seen = {}
    local ok, err = pcall(function()
      vim.fs.dir = function(...)
        read = read + 1
        return listing(...)
      end
      seen.nearest = global.root(dir .. "/p/sub/deep/a.c", { ".git", ".svn" })
      seen.git = global.root(dir .. "/p/sub/deep/a.c", { ".git" })
      seen.read = read
      write(dir .. "/p/sub/deep/gtags", { "" })
      seen.gtags = global.root(dir .. "/p/sub/deep/a.c")
    end)
    vim.fs.dir = listing
    expect(ok, tostring(err))
    local p = vim.fs.normalize(dir .. "/p")
    expect(vim.fs.normalize(seen.nearest or "") == p .. "/sub", "the nearest: " .. tostring(seen.nearest))
    expect(vim.fs.normalize(seen.git or "") == p, "by .git: " .. tostring(seen.git))
    expect(seen.read == 0, "folders read: " .. tostring(seen.read))
    expect(seen.gtags == nil, "a file named gtags made a root: " .. tostring(seen.gtags))
  end)

  -- The list of names is narrowed by words split at spaces, each in the name
  -- as typed and in any order, so bio ssl finds BIO_f_ssl; lower case matches
  -- any case and a capital only that one. A name with the letters of a word
  -- only strewn about is left out: matched loosely, pas open listed hundreds
  -- of names in openssl. The name typed whole comes first. global lists names
  -- only by how they begin, and bio ssl found nothing.
  check("gtags: the list of names takes words in any order, case aside unless a capital", function()
    need("gtags", "global")
    local dir = temp_dir()
    write(dir .. "/lib.c", {
      "int SSL_new(void) { return 1; }",
      "int ssl_new(void) { return 2; }",
      "int ssl_new_ex(void) { return 3; }",
      "int BIO_f_ssl(void) { return 4; }",
      "int ssl_to_bio(void) { return 5; }",
      "int other(void) { return 6; }",
      "int sub_sel(void) { return 8; }",
    })
    run({ "gtags" }, dir)
    local seen = {}
    local ok, err = pcall(function()
      vim.cmd.edit(dir .. "/lib.c")
      local picker = require("taka.gtags.names").pick("s", "Find this symbol")
      vim.wait(5000, function()
        return picker:count() > 0 and not picker:is_active()
      end, 20)
      seen.all = picker:count()
      seen.strewn = type_name(picker, "ssl")
      seen.lower = type_name(picker, "ssl_new")
      seen.capital = type_name(picker, "SSL_new")
      seen.words = type_name(picker, "bio ssl")
      picker:close()
      -- The names are kept once read; a name added and the index built
      -- again is in the list opened after.
      write(dir .. "/more.c", { "int added_later(void) { return 7; }" })
      run({ "gtags" }, dir)
      picker = require("taka.gtags.names").pick("s", "Find this symbol")
      vim.wait(5000, function()
        return picker:count() > 0 and not picker:is_active()
      end, 20)
      seen.after = picker:count()
      picker:close()
    end)
    reset_editor()
    expect(ok, tostring(err))
    local function sorted(list)
      list = vim.deepcopy(list or {})
      table.sort(list)
      return list
    end
    expect(seen.all == 7, "names listed at the start: " .. tostring(seen.all))
    expect(seen.after == 8, "names listed after the index was built again: " .. tostring(seen.after))
    expect(
      seen.strewn and #seen.strewn == 5 and not vim.list_contains(seen.strewn, "sub_sel"),
      "ssl listed " .. vim.inspect(seen.strewn)
    )
    expect(
      seen.lower and seen.lower[1] == "ssl_new" and vim.list_contains(seen.lower, "SSL_new"),
      "ssl_new listed " .. vim.inspect(seen.lower)
    )
    expect(
      seen.capital and seen.capital[1] == "SSL_new" and not vim.list_contains(seen.capital, "ssl_new"),
      "SSL_new listed " .. vim.inspect(seen.capital)
    )
    expect(
      vim.deep_equal(sorted(seen.words), { "BIO_f_ssl", "ssl_to_bio" }),
      "bio ssl listed " .. vim.inspect(seen.words)
    )
  end)

  -- The list of names keeps to the folder the tab searches, as a grep does,
  -- and says so in its title; opened again once Alt+. has chosen another, it
  -- keeps what was typed. The kinds of file do not narrow it: the headers
  -- define the types. <C-]> on a word still goes to a definition outside.
  check("gtags: the list of names keeps to the folder the tab searches", function()
    need("gtags", "global")
    local dir = temp_dir()
    write(dir .. "/a/a.c", { "int pass_open_a(void) { return 1; }" })
    write(dir .. "/a/a.h", { "struct pass_open_t { int x; };" })
    write(dir .. "/b/b.c", { "int pass_open_b(void) { return 2; }", "int only_in_b(void) { return 3; }" })
    write(dir .. "/main.c", { "int main(void) { return only_in_b(); }" })
    run({ "gtags" }, dir)
    local seen = {}
    local function names(picker)
      vim.wait(5000, function()
        return picker:count() > 0 and not picker:is_active()
      end, 20)
      local out = vim.tbl_map(function(item)
        return item.text
      end, picker:items())
      table.sort(out)
      return table.concat(out, " ")
    end
    local ok, err = pcall(function()
      vim.api.nvim_set_current_dir(dir)
      vim.cmd.edit(dir .. "/main.c")
      vim.t.taka_scope = { dir = "a", exts = { "c" } }
      local picker = require("taka.gtags.names").pick("s", "Find this symbol")
      seen.a = names(picker)
      seen.title = picker.title
      -- As Alt+. does once a folder is chosen: the list closed, then opened
      -- again with what was typed.
      vim.t.taka_scope = { dir = "b" }
      local reopen = picker.opts.reopen
      picker:close()
      reopen("pass")
      local again
      vim.wait(5000, function()
        again = Snacks.picker.get({ source = "gtags_names" })[1]
        return again ~= nil and again ~= picker
      end, 20)
      vim.wait(5000, function()
        return again.matcher.pattern == "pass" and not again:is_active()
      end, 20)
      seen.b = table.concat(
        vim.tbl_map(function(item)
          return item.text
        end, again:items()),
        " "
      )
      again:close()
      vim.t.taka_scope = { dir = "a" }
      vim.api.nvim_win_set_cursor(0, { 1, 26 })
      vim.fn.maparg("<C-]>", "n", false, true).callback()
      vim.wait(2000, function()
        return vim.fs.basename(vim.api.nvim_buf_get_name(0)) == "b.c"
      end, 20)
      seen.jumped = vim.fs.basename(vim.api.nvim_buf_get_name(0))
    end)
    require("taka.scope").clear()
    reset_editor()
    expect(ok, tostring(err))
    expect(seen.a == "pass_open_a pass_open_t", "in a/: " .. tostring(seen.a))
    expect(type(seen.title) == "string" and seen.title:find("a/", 1, true), "the title: " .. tostring(seen.title))
    expect(seen.b == "pass_open_b", "opened again in b/ with pass typed: " .. tostring(seen.b))
    expect(seen.jumped == "b.c", "<C-]> on a word went to " .. tostring(seen.jumped))
  end)
  -- Each definition is a row of its own, its file and line beside the name and
  -- the lines around it in the preview, so a name defined in two files is told
  -- apart before one is chosen, and <leader>jg goes to the one chosen. A name
  -- only used, with no definition recorded, is a row with no file.
  check("gtags: the list of names shows each definition's file, and jg goes to the one chosen", function()
    need("gtags", "global")
    local dir = temp_dir()
    write(dir .. "/a.c", { "", "static int helper(void) { return 1; }" })
    write(dir .. "/b.c", { "", "", "", "static int helper(void) { return 2; }", "int f(void) { return used_only; }" })
    run({ "gtags" }, dir)
    local seen = {}
    local ok, err = pcall(function()
      vim.api.nvim_set_current_dir(dir)
      vim.cmd.edit(dir .. "/a.c")
      vim.fn.settagstack(vim.api.nvim_get_current_win(), { items = {} }, "r")
      local picker = require("taka.gtags.names").pick("g", "Find global definition")
      vim.wait(5000, function()
        return picker:count() > 0 and not picker:is_active()
      end, 20)
      seen.first_top = picker:items()[1].text
      type_name(picker, "used_only")
      vim.wait(300)
      seen.no_file_row = vim.api.nvim_buf_get_lines(picker.list.win.buf, 0, 1, false)[1]
      seen.no_file_preview = table.concat(vim.api.nvim_buf_get_lines(picker.preview.win.buf, 0, -1, false), " ")
      type_name(picker, "helper")
      vim.wait(300)
      seen.rows = vim.tbl_map(vim.trim, vim.api.nvim_buf_get_lines(picker.list.win.buf, 0, 2, false))
      local at
      for i, item in ipairs(picker:items()) do
        if item.path == "b.c" then
          at = i
        end
      end
      picker.list:view(at)
      vim.wait(300)
      seen.preview = vim.api.nvim_buf_get_lines(picker.preview.win.buf, 3, 4, false)[1]
      picker:action("confirm")
      vim.wait(3000, function()
        return vim.fn.expand("%:t") == "b.c"
      end, 20)
      seen.landed = vim.fn.expand("%:t") .. ":" .. vim.fn.line(".")
      seen.stack = #vim.fn.gettagstack().items
      -- Opened again, with nothing typed, the list starts from the top as it
      -- did the first time, not in the order of the last search.
      picker = require("taka.gtags.names").pick("g", "Find global definition")
      vim.wait(5000, function()
        return picker:count() > 0 and not picker:is_active()
      end, 20)
      seen.again_top = picker:items()[1].text
      picker:close()
    end)
    for _, picker in ipairs(Snacks.picker.get()) do
      picker:close()
    end
    reset_editor()
    expect(ok, tostring(err))
    table.sort(seen.rows or {})
    expect(
      vim.deep_equal(seen.rows, { "helper  a.c:2", "helper  b.c:4" }),
      "rows for helper: " .. vim.inspect(seen.rows)
    )
    expect(
      seen.preview == "static int helper(void) { return 2; }",
      "preview of b.c's helper: " .. tostring(seen.preview)
    )
    expect(seen.landed == "b.c:4", "jg from the b.c row landed on " .. tostring(seen.landed))
    expect(seen.stack == 1, "tag stack after the jump: " .. tostring(seen.stack))
    expect(
      seen.again_top == seen.first_top,
      ("first row when opened again: %s, not %s"):format(tostring(seen.again_top), tostring(seen.first_top))
    )
    expect(vim.trim(seen.no_file_row or "") == "used_only", "row of a name only used: " .. tostring(seen.no_file_row))
    expect(
      (seen.no_file_preview or ""):find("No definition recorded", 1, true) ~= nil,
      "preview of a name only used: " .. tostring(seen.no_file_preview)
    )
  end)
  -- <leader>js on a line with no name, a blank one or the bare " *" of a
  -- block comment, lists the names the project defines as they are typed,
  -- and Enter runs the query on the one chosen. The key did nothing on the
  -- blank line, and on " *" looked for the star.
  check("gtags: <leader>js with no name under the cursor lists names to type", function()
    need("gtags", "global")
    local dir = c_project()
    write(dir .. "/lib.c", {
      "/* a comment */",
      "",
      "int target_fn(void)",
      "{",
      "    return 42;",
      "}",
      "int target_fn_extra(void) { return 1; }",
      "/*",
      " *",
      " */",
    })
    run({ "gtags" }, dir)
    local seen = {}
    local ok, err = pcall(function()
      vim.cmd.edit(dir .. "/lib.c")
      vim.api.nvim_win_set_cursor(0, { 2, 0 })
      key("<leader>js")()
      local picker
      vim.wait(3000, function()
        picker = Snacks.picker.get({ source = "gtags_names" })[1]
        return picker ~= nil
      end, 20)
      seen.opened = picker ~= nil
      seen.items = type_name(picker, "target")
      -- The quickfix list a test before may have left is told from this one
      -- by the title show() gives it.
      vim.fn.setqflist({}, " ", { title = "" })
      picker:action("confirm")
      vim.wait(5000, function()
        return vim.fn.getqflist({ title = 1 }).title == "Occurrences of target_fn"
      end, 20)
      seen.results = #vim.fn.getqflist()
      -- <leader>jg from the list goes to the definition, no second list.
      -- From the blank line 2 of lib.c, with the cursor off the name.
      vim.cmd.edit(dir .. "/lib.c")
      vim.api.nvim_win_set_cursor(0, { 2, 0 })
      key("<leader>jg")()
      vim.wait(3000, function()
        picker = Snacks.picker.get({ source = "gtags_names" })[1]
        return picker ~= nil
      end, 20)
      seen.jg_items = type_name(picker, "target_fn")
      picker:action("confirm")
      vim.wait(5000, function()
        return vim.fn.line(".") == 3
      end, 20)
      seen.jumped = vim.fn.expand("%:t") .. ":" .. vim.fn.line(".")
      seen.lists_left = #Snacks.picker.get()
      -- The bare " *" of a block comment, line 9, whose <cword> is the star.
      vim.cmd.edit(dir .. "/lib.c")
      vim.api.nvim_win_set_cursor(0, { 9, 0 })
      seen.star_word = vim.fn.expand("<cword>")
      key("<leader>js")()
      vim.wait(3000, function()
        return Snacks.picker.get({ source = "gtags_names" })[1] ~= nil
      end, 20)
      seen.star_list = Snacks.picker.get({ source = "gtags_names" })[1] ~= nil
    end)
    for _, picker in ipairs(Snacks.picker.get()) do
      picker:close()
    end
    reset_editor()
    expect(ok, tostring(err))
    -- The name typed whole comes first, the longer one after it.
    expect(
      vim.deep_equal(seen.jg_items, { "target_fn", "target_fn_extra" }),
      "names for target_fn: " .. vim.inspect(seen.jg_items)
    )
    expect(seen.opened, "the list of names did not open")
    expect(vim.deep_equal(seen.items, { "target_fn", "target_fn_extra" }), "listed: " .. vim.inspect(seen.items))
    expect((seen.results or 0) >= 2, "occurrences found: " .. tostring(seen.results))
    expect(seen.jumped == "lib.c:3", "<leader>jg from the list landed on " .. tostring(seen.jumped))
    expect(seen.lists_left == 0, "lists still open after the jump: " .. tostring(seen.lists_left))
    expect(seen.star_word == "*", "the word on the comment's star: " .. tostring(seen.star_word))
    expect(seen.star_list, "<leader>js on a bare ' *' did not open the list of names")
  end)
  -- <C-]> on a name where it is defined, as on a macro in its own #define,
  -- went to the line it was on and still put a jump on the tag stack: each
  -- press added a level to the jump stack. It adds none. Nor does a name with
  -- several definitions until one is chosen from the list: closed without a
  -- choice, the list left a level that went nowhere.
  check("gtags: <C-]> puts no jump on the tag stack until it moves", function()
    need("gtags", "global")
    local dir = c_project()
    write(dir .. "/x.c", { "int twice(void)", "{", "    return 1;", "}" })
    write(dir .. "/y.c", { "int twice(void)", "{", "    return 2;", "}", "int caller(void) { return twice(); }" })
    run({ "gtags" }, dir)
    vim.cmd.edit(dir .. "/lib.c")
    vim.fn.settagstack(vim.api.nvim_get_current_win(), { items = {} }, "r")
    vim.api.nvim_win_set_cursor(0, { 1, 6 })
    local notify, said = vim.notify, nil
    vim.notify = function(message)
      said = message
    end
    local ok, err = pcall(function()
      for _ = 1, 3 do
        key("<C-]>")()
        vim.wait(3000, function()
          return said ~= nil
        end, 20)
      end
    end)
    vim.notify = notify
    local depth = #vim.fn.gettagstack().items
    -- Several definitions: a list, and nothing on the tag stack yet.
    vim.cmd.edit(dir .. "/y.c")
    vim.api.nvim_win_set_cursor(0, { 5, 27 })
    key("<C-]>")()
    vim.wait(5000, function()
      return Snacks.picker.get()[1] ~= nil
    end, 20)
    local listed = Snacks.picker.get()[1] ~= nil
    local listed_depth = #vim.fn.gettagstack().items
    for _, picker in ipairs(Snacks.picker.get()) do
      picker:close()
    end
    reset_editor()
    expect(ok, tostring(err))
    expect(depth == 0, "jumps on the tag stack after three presses: " .. depth)
    expect(tostring(said):find("defined here", 1, true), "the message: " .. tostring(said))
    expect(
      listed and listed_depth == 0,
      ("a list of several: %s, %d on the tag stack"):format(tostring(listed), listed_depth)
    )
  end)

  -- With the mouse alone: the right click menu starts with the peek and the
  -- jump of the gtags keys, Neovim's own "Go to definition" there asking a
  -- language server only.
  check("gtags: the right click menu peeks and jumps to the definition clicked", function()
    local items = vim.fn.menu_info("PopUp").submenus or {}
    local peek = vim.fn.menu_info("PopUp.Peek definition", "n")
    local jump = vim.fn.menu_info("PopUp.Jump to definition", "n")
    expect(
      items[1] == "Peek definition" and items[2] == "Jump to definition",
      "the menu starts with: " .. table.concat(vim.list_slice(items, 1, 3), ", ")
    )
    expect(
      tostring(peek.rhs):find('require("taka.gtags").peek', 1, true),
      "Peek definition runs: " .. tostring(peek.rhs)
    )
    expect(
      tostring(jump.rhs):find('require("taka.gtags").jump', 1, true),
      "Jump to definition runs: " .. tostring(jump.rhs)
    )
  end)

  check("scoop: the tools run from their own folder, not through a shim or junction", function()
    local shims = vim.fs.joinpath(vim.env.SCOOP or vim.fs.joinpath(vim.env.USERPROFILE or "", "scoop"), "shims")
    local shimmed = {}
    for _, tool in ipairs({ "global", "gtags", "gtags-cscope", "ctags", "readtags", "rg" }) do
      if vim.uv.fs_stat(vim.fs.joinpath(shims, tool .. ".shim")) then
        shimmed[#shimmed + 1] = tool
      end
    end
    if #shimmed == 0 then
      skip("no scoop shims for these tools")
    end
    local function crosses_link(path)
      local parts = vim.split(path, "/", { plain = true })
      local at = parts[1]
      for index = 2, #parts do
        at = at .. "/" .. parts[index]
        local stat = vim.uv.fs_lstat(at)
        if stat and stat.type == "link" then
          return true
        end
      end
      return false
    end
    local through = {}
    for _, tool in ipairs(shimmed) do
      local found = vim.fs.normalize(vim.fn.exepath(tool))
      if found == "" or found:lower():find(vim.fs.normalize(shims):lower(), 1, true) or crosses_link(found) then
        through[#through + 1] = tool .. " = " .. found
      end
    end
    expect(#through == 0, "still through a shim or a junction: " .. table.concat(through, ", "))
  end)
  check("peek: opens without moving, follows a jump inside it, closes with Esc", function()
    need("gtags", "global")
    local dir = c_project()
    run({ "gtags" }, dir)
    vim.api.nvim_set_current_dir(dir)
    vim.cmd.edit(dir .. "/main.c")
    vim.fn.cursor(5, 12)
    local origin = vim.api.nvim_get_current_win()
    key("<leader>jp")()
    expect(
      vim.wait(15000, function()
        return #floats() == 1
      end, 20),
      "the peek window did not open"
    )
    expect(vim.api.nvim_win_get_cursor(origin)[1] == 5, "the cursor in the file moved")
    expect(
      vim.bo[vim.api.nvim_win_get_buf(floats()[1])].buftype == "nofile",
      "the peek shows a real file, not its scratch copy"
    )

    -- A jump key inside the peek must not load a file into the small window.
    local first = floats()[1]
    vim.fn.search("target_fn")
    press("<C-]>")
    vim.wait(15000, function()
      local open = floats()
      return #open == 1 and open[1] ~= first
    end, 20)
    local open = floats()
    local scratch = #open == 1 and vim.bo[vim.api.nvim_win_get_buf(open[1])].buftype == "nofile"
    press("<Esc>")
    vim.wait(500)
    local left = #floats()
    reset_editor()
    expect(#open == 1, "a jump inside the peek left " .. #open .. " floating windows")
    expect(scratch, "a jump inside the peek loaded a file into it")
    expect(left == 0, "Esc did not close the peek")
  end)
  -- A peek followed from inside one, and gone back to with <C-t>, keeps the
  -- place and size of the one it replaces, a place chosen with m included.
  -- Placed afresh, it went where its own lines fit, and jumped across the
  -- screen at each step.
  check("peek: a jump inside it keeps the window where it was", function()
    need("gtags", "global")
    local dir = temp_dir()
    -- A long file and a short one: placed afresh, the second peek would be
    -- only as tall as its file.
    local long = { "struct holder { int x; };", "int use_short(void) { return short_fn(); }" }
    for i = 1, 40 do
      long[#long + 1] = ("int filler_%d;"):format(i)
    end
    write(dir .. "/long.c", long)
    write(dir .. "/short.c", { "int short_fn(void)", "{", "    return 1;", "}" })
    write(dir .. "/main.c", { "", "", "", "", "int main(void) { struct holder h; return use_short(); }" })
    run({ "gtags" }, dir)
    vim.api.nvim_set_current_dir(dir)
    local seen = {}
    local function peek()
      for _, win in ipairs(floats()) do
        if vim.wo[win].statuscolumn:find("v:lnum +", 1, true) then
          return win
        end
      end
    end
    local function frame()
      local win = peek()
      if not win then
        return "no peek"
      end
      local c = vim.api.nvim_win_get_config(win)
      return ("row=%s col=%s %dx%d"):format(tostring(c.row), tostring(c.col), c.width, c.height)
    end
    local function title()
      local c = vim.api.nvim_win_get_config(peek())
      return c.title and c.title[1] and c.title[1][1] or ""
    end
    local function wait_for(name)
      vim.wait(15000, function()
        return peek() ~= nil and title():find(name, 1, true) ~= nil
      end, 20)
    end
    -- Wide enough for m to have somewhere to move the peek to.
    local columns = vim.o.columns
    vim.o.columns = 200
    local ok, err = pcall(function()
      vim.cmd.edit(dir .. "/main.c")
      vim.fn.cursor(5, 1)
      vim.fn.search("use_short", "c", 5)
      key("<leader>jp")()
      wait_for("long.c")
      seen.first = frame()
      vim.fn.search("short_fn")
      press("<C-]>")
      wait_for("short.c")
      seen.inside = frame()
      press("<C-t>")
      wait_for("long.c")
      seen.back = frame()
      press("m")
      vim.wait(200)
      seen.moved = frame()
      vim.fn.search("short_fn")
      press("<C-]>")
      wait_for("short.c")
      seen.moved_inside = frame()
      press("<Esc>")
    end)
    vim.o.columns = columns
    reset_editor()
    expect(ok, tostring(err))
    expect(seen.first ~= "no peek", "the peek did not open")
    expect(seen.inside == seen.first, ("followed inside: %s, opened at %s"):format(seen.inside, seen.first))
    expect(seen.back == seen.first, ("back with <C-t>: %s, opened at %s"):format(seen.back, seen.first))
    expect(seen.moved ~= seen.first, "m did not move the peek: " .. tostring(seen.moved))
    expect(seen.moved_inside == seen.moved, ("followed after m: %s, moved to %s"):format(seen.moved_inside, seen.moved))
  end)
  -- The peek opens on the head of a definition, as far as its line stays in
  -- view: the members of a typedef struct, which are above the line its name
  -- is on, and the comment over a function. It showed two lines above the
  -- definition, and scrolling up found nothing more.
  check("peek: opens on a typedef's members and a function's comment", function()
    need("gtags", "global")
    local dir = temp_dir()
    -- Forty lines before each definition: the peek's window, fourteen rows or
    -- more, would show all of a short file whatever line it opened on.
    local function after_filler(lines)
      local out = {}
      for i = 1, 40 do
        out[i] = ("int filler_%d;"):format(i)
      end
      return vim.list_extend(out, lines)
    end
    write(
      dir .. "/types.h",
      after_filler({
        "typedef struct point_st {",
        "    int x;",
        "    int y;",
        "    int z;",
        "    int w;",
        "    int v;",
        "} point_t;",
      })
    )
    write(
      dir .. "/lib.c",
      after_filler({
        '#include "types.h"',
        "",
        "/**",
        " * Adds two numbers.",
        " * Never fails.",
        " */",
        "int add(int a, int b)",
        "{",
        "    return a + b;",
        "}",
      })
    )
    write(dir .. "/main.c", {
      '#include "types.h"',
      "int add(int a, int b);",
      "int main(void)",
      "{",
      "    point_t p;",
      "    return add(1, 2);",
      "}",
    })
    run({ "gtags" }, dir)
    vim.api.nvim_set_current_dir(dir)
    local seen = {}
    local function peek_top(row, col)
      vim.cmd.edit(dir .. "/main.c")
      vim.fn.cursor(row, col)
      key("<leader>jp")()
      vim.wait(15000, function()
        return #floats() == 1
      end, 20)
      -- The peek, told from the window treesitter-context lays over the top of
      -- it by the line numbers it shows, those of the file it copies.
      local top = "no peek"
      for _, win in ipairs(floats()) do
        if vim.wo[win].statuscolumn:find("v:lnum +", 1, true) then
          local info = vim.fn.getwininfo(win)[1]
          top = vim.api.nvim_buf_get_lines(info.bufnr, info.topline - 1, info.topline, false)[1]
          -- Scrolled to the end and back with gd: the window is as it opened.
          local cursor = vim.api.nvim_win_get_cursor(win)
          vim.api.nvim_win_call(win, function()
            vim.api.nvim_win_set_cursor(win, { vim.api.nvim_buf_line_count(info.bufnr), 0 })
            vim.cmd("normal! zt")
            vim.fn.maparg("gd", "n", false, true).callback()
          end)
          seen.back = (seen.back or "")
            .. tostring(vim.fn.getwininfo(win)[1].topline == info.topline)
            .. tostring(vim.api.nvim_win_get_cursor(win)[1] == cursor[1])
        end
      end
      for _, win in ipairs(floats()) do
        pcall(vim.api.nvim_win_close, win, true)
      end
      return top
    end
    local ok, err = pcall(function()
      seen.typedef = peek_top(5, 5)
      seen.func = peek_top(6, 12)
    end)
    reset_editor()
    expect(ok, tostring(err))
    expect(seen.typedef == "typedef struct point_st {", "the typedef's peek starts at: " .. tostring(seen.typedef))
    expect(seen.func == "/**", "the function's peek starts at: " .. tostring(seen.func))
    expect(seen.back == "truetruetruetrue", "gd did not bring the peek back as it opened: " .. tostring(seen.back))
  end)
  -- The peek's room is the screen's, not the window's: from a short split at
  -- the bottom it was held to the few rows of that split while the screen
  -- above stood free. It may reach over the window above, and still leaves the
  -- line under the cursor in view.
  check("peek: from a short split, four tenths of the screen tall", function()
    need("gtags", "global")
    local dir = temp_dir()
    local body = { "int long_fn(int x)", "{" }
    for i = 1, 20 do
      body[#body + 1] = ("    x = x + %d;"):format(i)
    end
    body[#body + 1] = "    return x;"
    body[#body + 1] = "}"
    write(dir .. "/lib.c", body)
    -- The call's line runs past where a peek beside the code would start, so
    -- the peek lies over the code, as it does on most real lines.
    write(dir .. "/main.c", {
      "int long_fn(int x);",
      "int main(void)",
      "{",
      "    return long_fn(1); /* " .. ("the rest of a long line "):rep(4) .. "*/",
      "}",
    })
    run({ "gtags" }, dir)
    -- Sixty rows, of which four tenths is twenty-four: the whole of long_fn.
    -- Wider than the peek, so that m has an edge to move it to.
    local lines, columns = vim.o.lines, vim.o.columns
    vim.o.lines, vim.o.columns = 60, 140
    vim.cmd.edit(dir .. "/main.c")
    vim.cmd("split")
    vim.cmd("resize 6")
    local origin = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_cursor(0, { 4, 12 })
    key("<leader>jp")()
    vim.wait(5000, function()
      return #floats() > 0
    end, 20)
    local peek = floats()[1]
    local height = peek and vim.api.nvim_win_get_height(peek)
    local top = peek and vim.fn.win_screenpos(peek)[1]
    local cursor_screen = vim.fn.win_screenpos(origin)[1] + 3
    local window_height = vim.api.nvim_win_get_height(origin)
    -- m moves it to the right edge of the screen and back, its rows kept.
    local home = peek and vim.fn.win_screenpos(peek)[2]
    local moves = {}
    if peek then
      local move = vim.fn.maparg("m", "n", false, true).callback
      for _ = 1, 2 do
        move()
        -- The new place shows on the screen, and in win_screenpos, once drawn.
        vim.cmd("redraw")
        local at = vim.fn.win_screenpos(peek)
        moves[#moves + 1] = ("%d..%d@%d"):format(at[2], at[2] + vim.api.nvim_win_get_width(peek) + 1, at[1])
      end
    end
    if peek then
      vim.api.nvim_win_close(peek, true)
    end
    reset_editor()
    vim.o.lines, vim.o.columns = lines, columns
    expect(height, "no peek opened")
    expect(
      moves[1]
        and moves[1]:match("%.%.(%d+)@") == "140"
        and moves[2]:match("^(%d+)%.%.") == tostring(home)
        and moves[1]:match("@(%d+)$") == moves[2]:match("@(%d+)$"),
      ("m moved the peek from column %s: %s"):format(home, table.concat(moves, " then "))
    )
    expect(height == 24, ("the peek has %d rows on a screen of 60, not four tenths of it"):format(height))
    expect(height > window_height, ("the peek has %d rows, the window %d"):format(height, window_height))
    expect(
      cursor_screen < top - 1 or cursor_screen > top + height,
      ("the peek on rows %d to %d covers the cursor line, row %d"):format(top - 1, top + height, cursor_screen)
    )
  end)

  -- <leader>cb on a macro: its value worked out from the #define and those of
  -- the macros in it, as found in GTAGS. What is no number at heart is said
  -- to be so, and a name defined twice under #ifdef shows each value, none
  -- picked for the build.
  check("macro value: <leader>cb works a macro out from GTAGS, each definition shown", function()
    need("gtags", "global")
    local dir = temp_dir()
    write(dir .. "/a.h", {
      "#define BIT_A 0x1",
      "#define BIT_B (1 << 4)",
      "#define MASK (BIT_A | BIT_B | \\",
      "              0x100)  /* three bits */",
      "#define CAST ((unsigned long)1 << 3)",
      "#define FN(x) ((x) << 1)",
      "#ifdef BIG",
      "#define SIZE 64",
      "#else",
      "#define SIZE 32",
      "#endif",
      "#define SAME 7",
      "#define USES_FN FN(2)",
      "#define LOOP LOOP2",
      "#define LOOP2 LOOP",
      "#define NEG -1",
      "#define MASK_X 99",
      "#define WITH_NEG (NEG + BIT_B)",
      "#define TYPE_X (21|BIT_B|BIT_A)",
      "#define SHIFTED ((1 << 4) | BIT_A)",
    })
    -- Past a dozen names, the rest are counted.
    local many, bits = {}, {}
    for i = 1, 14 do
      many[#many + 1] = ("#define B%02d (1 << %d)"):format(i, i)
      bits[#bits + 1] = ("B%02d"):format(i)
    end
    many[#many + 1] = "#define MANY (" .. table.concat(bits, "|") .. ")"
    write(dir .. "/many.h", many)
    write(dir .. "/b.h", { "#define SAME 7" })
    write(dir .. "/a.c", { "int f(void) { return MASK; }" })
    run({ "gtags" }, dir)
    local macro_value = require("taka.macro_value")
    local want = {
      MASK = "MASK | = (BIT_A | BIT_B | 0x100) |   BIT_A  0x0001 |   BIT_B  0x0010 |   0x100  0x0100 | dec  273 | hex  0x111 | bin  0b0000_0001_0001_0001 | bit  8, 4, 0 set (0=LSB)",
      CAST = "CAST | = ((unsigned long)1 << 3) | dec  8 | hex  0x8 | bin  0b0000_1000 | bit  3 set (0=LSB)",
      FN = "FN | FN takes arguments",
      SIZE = "SIZE  (2 definitions) | a.h:8  dec  64  hex  0x40 | a.h:10  dec  32  hex  0x20",
      SAME = "SAME | = 7 | dec  7 | hex  0x7 | bin  0b0000_0111 | bit  2, 1, 0 set (0=LSB)",
      USES_FN = "USES_FN | = FN(2) |   FN  takes arguments",
      LOOP = "LOOP | = LOOP2 |   LOOP2  refers to itself",
      WITH_NEG = "WITH_NEG | = (NEG + BIT_B) |   NEG    -1 |   BIT_B  0x10 | dec  15 | hex  0xf | bin  0b0000_1111 | bit  3, 2, 1, 0 set (0=LSB)",
      NEG = "NEG | = -1 | dec  -1 | hex  0xffffffffffffffff  (64-bit)",
      NOPE = "NOPE | NOPE is not defined in GTAGS (an enum value or a variable?)",
      TYPE_X = "TYPE_X | = (21|BIT_B|BIT_A) |   21     0x15 |   BIT_B  0x10 |   BIT_A  0x01 | dec  21 | hex  0x15 | bin  0b0001_0101 | bit  4, 2, 0 set (0=LSB)",
      SHIFTED = "SHIFTED | = ((1 << 4) | BIT_A) |   (1 << 4)  0x10 |   BIT_A     0x01 | dec  17 | hex  0x11 | bin  0b0001_0001 | bit  4, 0 set (0=LSB)",
      ["MASK & BIT_B"] = "MASK & BIT_B |   MASK   0x0111 |   BIT_B  0x0010 | dec  16 | hex  0x10 | bin  0b0001_0000 | bit  4 set (0=LSB)",
      ["SIZE + 1"] = "SIZE + 1 |   SIZE  has 2 definitions that differ",
    }
    local got, left = {}, vim.tbl_count(want) + 1
    for _, text in ipairs(vim.list_extend(vim.tbl_keys(want), { "MANY" })) do
      macro_value.work_out(text, dir, function(lines)
        got[text] = table.concat(lines, " | ")
        left = left - 1
      end)
    end
    vim.wait(20000, function()
      return left == 0
    end, 20)
    for text, lines in pairs(want) do
      expect(got[text] == lines, text .. " came to " .. tostring(got[text]))
    end
    expect(
      got.MANY and got.MANY:find("  B12  0x1000 |   … and 2 more | dec  32,766", 1, true),
      "MANY came to " .. tostring(got.MANY)
    )
    -- By the key, on the name in the code.
    local shown
    local ok, err = pcall(function()
      vim.cmd.edit(dir .. "/a.c")
      vim.api.nvim_win_set_cursor(0, { 1, 23 })
      key("<leader>cb")()
      vim.wait(10000, function()
        for _, win in ipairs(floats()) do
          shown = table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false), " | ")
        end
        return shown ~= nil
      end, 20)
    end)
    reset_editor()
    expect(ok, tostring(err))
    expect(shown == want.MASK, "the key showed " .. tostring(shown))
  end)
  -- Only C and C++ are read, as gtags reads: every language ctags knows took
  -- 171 seconds on openssl and wrote 585 MB, its HTML pages most of it. A C
  -- source with an extension of its own is read once mapped to C, as
  -- lua/config/local.lua does with vim.g.ctags_local_args.
  check("ctags: <leader>jB writes tags to the root of a tree that is not under version control", function()
    need(vim.g.gutentags_ctags_executable or "ctags")
    local dir = c_project()
    write(dir .. "/page.html", { "<html><body>", '<h1 id="html_anchor">html_heading</h1>', "</body></html>" })
    write(dir .. "/query.pc", { "int pc_fn(void)", "{", "    return 1;", "}" })
    local given = vim.g.gutentags_ctags_extra_args
    vim.g.gutentags_ctags_extra_args = vim.list_extend(vim.deepcopy(given or {}), { "--map-C=+.pc" })
    vim.api.nvim_set_current_dir(dir)
    vim.cmd("enew")
    key("<leader>jB")()
    local built = vim.wait(30000, function()
      return vim.uv.fs_stat(dir .. "/tags") ~= nil
    end, 50)
    vim.wait(500)
    vim.g.gutentags_ctags_extra_args = given
    local leftover = vim.uv.fs_stat(dir .. "/tags.temp") ~= nil
    local names = {}
    if built then
      for _, line in ipairs(vim.fn.readfile(dir .. "/tags")) do
        local name = line:match("^([^!][^\t]*)\t")
        if name then
          names[name] = true
        end
      end
    end
    reset_editor()
    expect(given and given[1] == "--languages=C,C++", "ctags is given " .. vim.inspect(given))
    expect(built, "tags was not written to the project root")
    expect(not leftover, "tags.temp was left behind")
    expect(names.target_fn, "the definition is not in the index")
    expect(not names.html_anchor and not names.html_heading, "the HTML page was read")
    expect(names.pc_fn, "the .pc source mapped to C was not read")
  end)
  -- A save leaves the tags file alone: where there was none it made one, the
  -- first save in a folder under version control indexing all of it, and
  -- where there was one it read and wrote all of it again.
  check("ctags: a save neither makes nor updates the tags file", function()
    need(vim.g.gutentags_ctags_executable or "ctags")
    local dir = temp_dir()
    vim.fn.mkdir(dir .. "/.git")
    write(dir .. "/a.c", { "int first_fn(void)", "{", "    return 1;", "}" })
    vim.api.nvim_set_current_dir(dir)
    vim.cmd.edit(dir .. "/a.c")
    vim.cmd("silent write")
    local started = #vim.fn["gutentags#inprogress"]() > 0
    vim.wait(1000)
    local made = vim.uv.fs_stat(dir .. "/tags") ~= nil
    local tags = { "!_TAG_FILE_SORTED	1	//", 'first_fn	a.c	/^int first_fn(void)$/;"	f	line:1' }
    write(dir .. "/tags", tags)
    vim.api.nvim_buf_set_lines(0, 0, 0, false, { "/* one */" })
    vim.cmd("silent write")
    local updated = #vim.fn["gutentags#inprogress"]() > 0
    vim.wait(1000)
    local kept = vim.deep_equal(vim.fn.readfile(dir .. "/tags"), tags)
    vim.cmd("silent! %bwipeout!")
    reset_editor()
    expect(not started and not made, "a save with no tags file made one")
    expect(not updated and kept, "a save updated the tags file")
  end)
  -- A tags file left behind by an edit still leads the jump to the line: its
  -- line number is kept only while that line has the text the tag recorded,
  -- and the nearest line with that text is taken otherwise, in the buffer for
  -- an edit not saved.
  check("ctags: the jump finds a definition moved by an edit the tags file has not seen", function()
    need(vim.g.gutentags_ctags_executable or "ctags")
    local dir = temp_dir()
    write(dir .. "/a.c", { "/* one */", "/* two */", "int first_fn(void)", "{", "    return 1;", "}" })
    write(dir .. "/b.c", { "int first_fn(void);", "int user(void) { return first_fn(); }" })
    write(dir .. "/tags", { "!_TAG_FILE_SORTED	1	//", 'first_fn	a.c	/^int first_fn(void)$/;"	f	line:1' })
    vim.api.nvim_set_current_dir(dir)
    vim.cmd.edit(dir .. "/a.c")
    vim.api.nvim_buf_set_lines(0, 0, 0, false, { "/* three */" })
    vim.cmd.edit(dir .. "/b.c")
    vim.fn.cursor(2, 28)
    key("<C-]>")()
    vim.wait(5000, function()
      return vim.fn.expand("%:t") == "a.c"
    end, 20)
    local landed = vim.fn.expand("%:t") .. ":" .. vim.fn.line(".")
    vim.cmd("silent! %bwipeout!")
    reset_editor()
    expect(landed == "a.c:4", "the jump landed on " .. landed)
  end)
  -- With no GTAGS the jump falls back to ctags. Several matches used to bring up
  -- Vim's numbered prompt; they belong in the same list the gtags results use.
  check("ctags fallback: one match is jumped to, several are listed", function()
    need(vim.g.gutentags_ctags_executable or "ctags")
    local dir = temp_dir()
    write(dir .. "/a.c", { "/* first */", "int dup_fn(void)", "{", "    return 1;", "}" })
    write(dir .. "/b.c", { "int dup_fn(void)", "{", "    return 2;", "}" })
    write(dir .. "/d.c", { "", "", "int only_fn(void)", "{", "    return 3;", "}" })
    write(dir .. "/c.c", { "int use(void)", "{", "    return dup_fn() + only_fn();", "}" })
    vim.api.nvim_set_current_dir(dir)
    vim.cmd("enew")
    key("<leader>jB")()
    expect(
      vim.wait(30000, function()
        return vim.uv.fs_stat(dir .. "/tags") ~= nil
      end, 50),
      "tags was not built"
    )
    vim.wait(500)
    local real_qflist = Snacks.picker.qflist
    Snacks.picker.qflist = function() end

    vim.cmd.edit(dir .. "/c.c")
    vim.fn.cursor(3, 12)
    local word_many = vim.fn.expand("<cword>")
    vim.fn.setqflist({})
    key("<C-]>")()
    vim.wait(3000, function()
      return #vim.fn.getqflist() > 0
    end, 20)
    local listed = vim.tbl_map(function(entry)
      return vim.fn.fnamemodify(vim.fn.bufname(entry.bufnr), ":t") .. ":" .. entry.lnum
    end, vim.fn.getqflist())
    table.sort(listed)

    vim.cmd.edit(dir .. "/c.c")
    vim.fn.cursor(3, 23)
    local word_one = vim.fn.expand("<cword>")
    key("<C-]>")()
    vim.wait(3000, function()
      return vim.fn.expand("%:t") == "d.c"
    end, 20)
    local landed = vim.fn.expand("%:t") .. ":" .. vim.fn.line(".")

    -- The peek finds what the jump finds: with no answer from gtags, as over
    -- an ssh session where global came back empty, it read the tags too.
    vim.cmd.edit(dir .. "/c.c")
    vim.fn.cursor(3, 23)
    key("<leader>jp")()
    local peeked
    vim.wait(3000, function()
      for _, win in ipairs(floats()) do
        local line = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
        if vim.tbl_contains(line, "int only_fn(void)") then
          peeked = true
        end
      end
      return peeked
    end, 20)

    Snacks.picker.qflist = real_qflist
    reset_editor()
    expect(word_many == "dup_fn" and word_one == "only_fn", "the cursor was on " .. word_many .. " and " .. word_one)
    expect(table.concat(listed, " ") == "a.c:2 b.c:1", "listed: " .. table.concat(listed, " "))
    expect(landed == "d.c:3", "landed on " .. landed)
    expect(peeked, "the peek did not find what the jump found")
  end)
  -- Completion in C from GTAGS (lua/taka/gtags/complete.lua): the names of the
  -- project as a word is typed, and after `->` or `.` the members of the type
  -- before it, through typedefs, pointers, arrays, a union with no name and a
  -- global of another file. A type that cannot be told offers nothing.
  check("completion: project names, and the members after -> and . by type", function()
    need("gtags", "global")
    local dir = temp_dir()
    write(dir .. "/types.h", {
      "struct inner { int depth; char *label; };",
      "typedef struct outer {",
      "    struct inner in;",
      "    struct inner *next;",
      "    union { int as_int; float as_float; };",
      "    struct inner items[4];",
      "} OUTER;",
      "typedef OUTER ALIAS;",
      "enum colour { COLOUR_RED, COLOUR_BLUE };",
      "int outer_new(void);",
    })
    write(
      dir .. "/main.c",
      { '#include "types.h"', "ALIAS *the_global;", "int outer_new(void) { return COLOUR_RED; }" }
    )
    write(dir .. "/use.c", {
      '#include "types.h"',
      "int use(OUTER *o, int n)",
      "{",
      "    struct inner local;",
      "    if (n) {",
      "        ALIAS *aliased = o;",
      "        n++;",
      "    }",
      "    return 0;",
      "}",
    })
    run({ "gtags" }, dir)
    vim.cmd.edit(dir .. "/use.c")
    local complete = require("taka.gtags.complete")
    local function offered(text)
      vim.api.nvim_buf_set_lines(0, 6, 7, false, { text })
      local result, finished
      complete.candidates(0, 6, #text, function(r)
        result, finished = r, true
      end)
      vim.wait(10000, function()
        return finished
      end, 10)
      if not result then
        return "none"
      end
      local names = vim.tbl_map(function(item)
        return item.label
      end, result.items)
      table.sort(names)
      return (result.dot_on_pointer and "fix " or "") .. table.concat(names, ",")
    end
    local seen = {}
    for _, text in ipairs({
      "        o->",
      "        o.",
      "        o->next->",
      "        o->items[n + 1].",
      "        o[0].",
      "        aliased->in.la",
      "        local.",
      "        the_global->",
      "        ((OUTER *)o)->",
      "        nothing->",
      "        outer_",
      "        COLOUR_",
    }) do
      seen[vim.trim(text)] = offered(text)
    end
    vim.cmd("bwipeout!")
    reset_editor()
    local outer = "as_float,as_int,in,items,next"
    local inner = "depth,label"
    for text, want in pairs({
      ["o->"] = outer,
      ["o."] = "fix " .. outer,
      ["o->next->"] = inner,
      ["o->items[n + 1]."] = inner,
      -- A pointer subscripted is its element: the `.` is right as it is.
      ["o[0]."] = outer,
      ["aliased->in.la"] = inner,
      ["local."] = inner,
      ["the_global->"] = outer,
      ["((OUTER *)o)->"] = "none",
      ["nothing->"] = "none",
      ["outer_"] = "outer_new",
      ["COLOUR_"] = "COLOUR_BLUE,COLOUR_RED",
    }) do
      expect(seen[text] == want, ("after %q: %s"):format(text, tostring(seen[text])))
    end
  end)

  -- A header changed since GTAGS was made, a struct put in above the one
  -- looked for: the struct at the line GTAGS gives was another one, and its
  -- members were offered. The struct or typedef of that name is looked for.
  check("completion: the members of a type moved in a header GTAGS has not seen", function()
    need("gtags", "global")
    local dir = temp_dir()
    write(dir .. "/s.h", { "struct alpha { int a_one; };", "typedef struct { int t_one; } TEE;" })
    write(dir .. "/use.c", { '#include "s.h"', "void f(struct alpha *p, TEE *t)", "{", "    ;", "}" })
    run({ "gtags" }, dir)
    write(dir .. "/s.h", {
      "struct beta { int b_one; };",
      "typedef struct { int u_one; } YOU;",
      "struct alpha { int a_one; };",
      "typedef struct { int t_one; } TEE;",
    })
    vim.uv.fs_utime(dir .. "/s.h", os.time() + 10, os.time() + 10)
    vim.cmd.edit(dir .. "/use.c")
    local complete = require("taka.gtags.complete")
    local function offered(text)
      vim.api.nvim_buf_set_lines(0, 3, 4, false, { text })
      local result, finished
      complete.candidates(0, 3, #text, function(r)
        result, finished = r, true
      end)
      vim.wait(10000, function()
        return finished
      end, 10)
      return result
          and table.concat(
            vim.tbl_map(function(item)
              return item.label
            end, result.items),
            ","
          )
        or "none"
    end
    local struct, typedef = offered("    p->"), offered("    t->")
    vim.cmd("bwipeout!")
    reset_editor()
    expect(struct == "a_one", "after p->: " .. struct)
    expect(typedef == "t_one", "after t->: " .. typedef)
  end)

  -- A language server that completes knows the types the GTAGS completion
  -- reads from declarations: with one attached, the GTAGS source steps aside,
  -- and answers again once it is gone.
  check("completion: steps aside for a language server that completes", function()
    local dir = temp_dir()
    write(dir .. "/a.c", { "int main(void) { return 0; }" })
    vim.cmd.edit(dir .. "/a.c")
    local buf = vim.api.nvim_get_current_buf()
    local source = require("taka.gtags.blink").new()
    local before = source:enabled()
    -- A server in this process that says it completes, and does nothing else.
    local closing = false
    local id = vim.lsp.start({
      name = "completes",
      root_dir = dir,
      cmd = function(dispatchers)
        return {
          request = function(method, _, callback)
            if method == "initialize" then
              callback(nil, { capabilities = { completionProvider = {} } })
            elseif callback then
              callback(nil, nil)
            end
            return true, 1
          end,
          notify = function()
            return true
          end,
          is_closing = function()
            return closing
          end,
          terminate = function()
            closing = true
            dispatchers.on_exit(0, 15)
          end,
        }
      end,
    }, { bufnr = buf })
    local attached = vim.wait(5000, function()
      return #vim.lsp.get_clients({ bufnr = buf, method = "textDocument/completion" }) > 0
    end, 20)
    local during = source:enabled()
    vim.lsp.stop_client(id, true)
    vim.wait(5000, function()
      return source:enabled()
    end, 20)
    local after = source:enabled()
    vim.cmd("bwipeout!")
    reset_editor()
    expect(attached, "the server did not attach")
    expect(
      before and not during and after,
      ("enabled before/with/after the server: %s/%s/%s"):format(tostring(before), tostring(during), tostring(after))
    )
  end)

  check("status: what runs in the background is shown, then cleared", function()
    local activity = require("taka.lib.activity")
    -- The check before leaves its result on show for two seconds, and a result
    -- is a line that does not move.
    local idle = vim.wait(6000, function()
      return vim.g.background_activity == nil
    end, 50)
    expect(idle, "an earlier check is still shown as running: " .. tostring(vim.g.background_activity))
    local finished = activity.begin("test: something slow")
    local frames = {}
    vim.wait(700, function()
      frames[tostring(vim.g.background_activity)] = true
      return false
    end, 20)
    finished("done")
    local result = tostring(vim.g.background_activity)
    local cleared = vim.wait(4000, function()
      return vim.g.background_activity == nil
    end, 50)
    expect(vim.tbl_count(frames) >= 3, "the spinner did not move")
    expect(result:find("%(done%)"), "the result was not shown: " .. result)
    expect(cleared, "the statusline was not cleared")
  end)
end

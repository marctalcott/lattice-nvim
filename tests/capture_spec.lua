-- :LatticeCapture: a new inbox note, only inside the notes root.
local H = require("helpers")
local lattice = H.lattice
local test, eq, write, notes, reset = H.test, H.eq, H.write, H.notes, H.reset

local function with_input(value, fn)
  local saved, asked = vim.ui.input, 0
  vim.ui.input = function(_, callback)
    asked = asked + 1
    callback(value)
  end
  local saved_cwd = vim.fn.getcwd()
  local ok, err = pcall(fn)
  vim.ui.input = saved
  vim.cmd.cd(vim.fn.fnameescape(saved_cwd))
  if not ok then
    error(err, 0)
  end
  return asked
end

local function lines()
  return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end

local today = os.date("%Y-%m-%d")

test("capture: Enter accepts <today>-scratch-1, saves it empty and opens it in insert mode", function()
  local root = notes()
  vim.fn.mkdir(root .. "/Inbox", "p")
  vim.fn.mkdir(root .. "/Projects", "p")
  reset(root)
  local offered
  with_input(nil, function()
    vim.ui.input = function(opts, callback)
      offered = opts.default
      callback(opts.default)
    end
    vim.cmd.cd(vim.fn.fnameescape(root .. "/Projects"))
    lattice.capture()
  end)
  vim.cmd.stopinsert()
  eq(offered, today .. "-scratch-1.md")
  eq(vim.api.nvim_buf_get_name(0), root .. "/Inbox/" .. today .. "-scratch-1.md")
  eq(lines(), { "" })
  eq(vim.bo.modified, false)
  eq(vim.uv.fs_stat(root .. "/Inbox/" .. today .. "-scratch-1.md").size, 0)
  -- Saved, so the dashboard's INBOX group lists it.
  local listed = H.scanner.list_inbox(root, "Inbox", {})
  eq(#listed, 1)
end)

test("capture: the counter is one more than today's highest, ignoring other days", function()
  local root = notes()
  write(root, "Inbox/" .. today .. "-scratch-1.md", "a")
  write(root, "Inbox/" .. today .. "-scratch-4.md", "b")
  write(root, "Inbox/2001-01-01-scratch-9.md", "c")
  write(root, "Inbox/" .. today .. "-scratch-x.md", "d")
  reset(root)
  local capture = require("lattice.capture")
  eq(capture.default_name(root .. "/Inbox"), today .. "-scratch-5.md")
  -- An unsaved buffer counts too, so two captures in a row don't collide.
  vim.cmd.edit(vim.fn.fnameescape(root .. "/Inbox/" .. today .. "-scratch-5.md"))
  eq(capture.default_name(root .. "/Inbox"), today .. "-scratch-6.md")
end)

test("capture: a typed name replaces the default; .md is optional; blank means the default", function()
  local root = notes()
  vim.fn.mkdir(root .. "/Inbox", "p")
  reset(root)
  with_input("Etna: call guide", function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  vim.cmd.stopinsert()
  eq(vim.api.nvim_buf_get_name(0), root .. "/Inbox/Etna call guide.md")
  with_input("  ", function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  vim.cmd.stopinsert()
  eq(vim.api.nvim_buf_get_name(0), root .. "/Inbox/" .. today .. "-scratch-1.md")
end)

test("capture: a typed name ending in .md doesn't get a second extension", function()
  local root = notes()
  vim.fn.mkdir(root .. "/Inbox", "p")
  reset(root)
  with_input("Hekla notes.md", function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  vim.cmd.stopinsert()
  eq(vim.api.nvim_buf_get_name(0), root .. "/Inbox/Hekla notes.md")
end)

test("capture: a full path puts the note there instead of the inbox", function()
  local root, other = notes(), notes()
  vim.fn.mkdir(root .. "/Inbox", "p")
  vim.fn.mkdir(root .. "/Projects", "p")
  reset(root)
  with_input(root .. "/Projects/Etna plan", function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  vim.cmd.stopinsert()
  eq(vim.api.nvim_buf_get_name(0), root .. "/Projects/Etna plan.md")
  assert(vim.uv.fs_stat(root .. "/Projects/Etna plan.md"), "full-path note is saved too")
  with_input(other .. "/Hekla.md", function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  vim.cmd.stopinsert()
  eq(vim.api.nvim_buf_get_name(0), other .. "/Hekla.md")
end)

test("capture: a path starting with ~ is a full path", function()
  local root = notes()
  vim.fn.mkdir(root .. "/Inbox", "p")
  vim.fn.mkdir(root .. "/Areas", "p")
  reset(root)
  local home = vim.env.HOME
  vim.env.HOME = root
  local ok, err = pcall(with_input, "~/Areas/Fuji", function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  vim.env.HOME = home
  assert(ok, err)
  vim.cmd.stopinsert()
  eq(vim.api.nvim_buf_get_name(0), root .. "/Areas/Fuji.md")
end)

test("capture: a full path into a missing folder creates nothing", function()
  local root = notes()
  vim.fn.mkdir(root .. "/Inbox", "p")
  reset(root)
  with_input(root .. "/Nowhere/Note", function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  eq(vim.api.nvim_buf_get_name(0), "")
  eq(vim.fn.isdirectory(root .. "/Nowhere"), 0)
  assert(H.last_notify().message:find("is not an existing folder", 1, true), H.last_notify().message)
end)

test("capture: a name with / that isn't a full path stays in the inbox", function()
  local root = notes()
  vim.fn.mkdir(root .. "/Inbox", "p")
  reset(root)
  with_input("Projects/Etna", function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  vim.cmd.stopinsert()
  eq(vim.api.nvim_buf_get_name(0), root .. "/Inbox/Projects Etna.md")
end)

test("capture: a typed name that exists gets a number instead of opening the old note", function()
  local root = notes()
  write(root, "Inbox/Idea.md", "# Idea\n")
  reset(root)
  with_input("Idea", function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  vim.cmd.stopinsert()
  eq(vim.api.nvim_buf_get_name(0), root .. "/Inbox/Idea 2.md")
  eq(H.read(root .. "/Inbox/Idea.md"), "# Idea\n")
end)

test("capture: honors inbox.path from .lattice.json", function()
  local root = notes()
  write(root, ".lattice.json", '{ "version": 1, "inbox": { "path": "Captures" } }')
  vim.fn.mkdir(root .. "/Captures", "p")
  reset(root)
  with_input("Kilauea", function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  vim.cmd.stopinsert()
  eq(vim.api.nvim_buf_get_name(0), root .. "/Captures/Kilauea.md")
end)

test("capture: refuses outside the notes root, without asking or creating anything", function()
  local root, other = notes(), notes()
  vim.fn.mkdir(root .. "/Inbox", "p")
  reset(root)
  local asked = with_input("Nope", function()
    vim.cmd.cd(vim.fn.fnameescape(other))
    lattice.capture()
  end)
  eq(asked, 0)
  eq(vim.api.nvim_buf_get_name(0), "")
  assert(H.last_notify().message:find("not inside the notes root", 1, true), H.last_notify().message)
end)

test("capture: refuses when the inbox folder doesn't exist, and never creates it", function()
  local root = notes()
  reset(root)
  local asked = with_input("Nope", function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  eq(asked, 0)
  eq(vim.fn.isdirectory(root .. "/Inbox"), 0)
  assert(H.last_notify().message:find("no Inbox/ folder", 1, true), H.last_notify().message)
end)

test("capture: refuses with no notes root", function()
  reset(nil)
  eq(with_input("Nope", lattice.capture), 0)
  assert(H.last_notify().message:find("no notes root", 1, true), H.last_notify().message)
end)

test("capture: cancelling the prompt opens nothing", function()
  local root = notes()
  vim.fn.mkdir(root .. "/Inbox", "p")
  reset(root)
  with_input(nil, function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  eq(vim.api.nvim_buf_get_name(0), "")
end)

-- A sidebar like the Snacks explorer: a nofile buffer whose BufWinEnter
-- autocmd puts its own buffer back and shows the newcomer in a file
-- window if there is one, or (scheduled) in a split if not. Before the
-- fix, the save then hit the sidebar's buffer (E382).
local function sidebar()
  vim.cmd("topleft vnew")
  local win, buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
  vim.bo[buf].buftype = "nofile"
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "Inbox/", "Projects/" }) -- so :edit can't reuse it
  local group = vim.api.nvim_create_augroup("lattice_test_sidebar", { clear = true })
  vim.api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    nested = true,
    callback = function()
      if not vim.api.nvim_win_is_valid(win) then
        return true
      end
      local other = vim.api.nvim_win_get_buf(win)
      if other == buf then
        return
      end
      vim.api.nvim_win_set_buf(win, buf)
      for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if w ~= win and vim.bo[vim.api.nvim_win_get_buf(w)].buftype == "" then
          -- As with the real Snacks explorer, focus stays on the sidebar.
          vim.api.nvim_win_set_buf(w, other)
          return
        end
      end
      vim.schedule(function()
        vim.cmd("sbuffer " .. other)
      end)
    end,
  })
  return win, buf, function()
    vim.api.nvim_del_augroup_by_id(group)
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end
end

test("capture: from a focused explorer sidebar, the note opens in the file window and is saved", function()
  local root = notes()
  vim.fn.mkdir(root .. "/Inbox", "p")
  reset(root)
  local main = vim.api.nvim_get_current_win()
  local win, buf, close = sidebar()
  local ok, err = pcall(with_input, "Etna", function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  vim.cmd.stopinsert()
  local path = root .. "/Inbox/Etna.md"
  local shown_in_sidebar = vim.api.nvim_win_get_buf(win)
  local current_win, current = vim.api.nvim_get_current_win(), vim.api.nvim_buf_get_name(0)
  close()
  assert(ok, err)
  assert(vim.uv.fs_stat(path), "the note is saved")
  eq(shown_in_sidebar, buf)
  eq(current_win, main)
  eq(current, path)
end)

test("capture: with only an explorer and a terminal-like window, the note gets a new split and is saved", function()
  local root = notes()
  vim.fn.mkdir(root .. "/Inbox", "p")
  reset(root)
  vim.bo.buftype = "nofile" -- the only other window is not a file window
  local win, buf, close = sidebar()
  local ok, err = pcall(with_input, "Hekla", function()
    vim.cmd.cd(vim.fn.fnameescape(root))
    lattice.capture()
  end)
  vim.cmd.stopinsert()
  local path = root .. "/Inbox/Hekla.md"
  local shown_in_sidebar = vim.api.nvim_win_get_buf(win)
  local current = vim.api.nvim_buf_get_name(0)
  close()
  assert(ok, err)
  assert(vim.uv.fs_stat(path), "the note is saved")
  eq(shown_in_sidebar, buf)
  eq(current, path)
end)

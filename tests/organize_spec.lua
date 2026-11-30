-- :LatticeOrganize: move inbox notes by their front matter folder: key,
-- only when the user saves the review buffer.
local H = require("helpers")
local lattice = H.lattice
local test, eq, write, read, notes, reset = H.test, H.eq, H.write, H.read, H.notes, H.reset
local organize = require("lattice.organize")

local function lines()
  return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end

local function moves()
  local out = {}
  for _, line in ipairs(lines()) do
    if line ~= "" and line:sub(1, 1) ~= "#" then
      out[#out + 1] = line
    end
  end
  return out
end

local function exists(path)
  return vim.uv.fs_stat(path) ~= nil
end

local ETNA = "---\nfolder: Projects/Etna\n---\n# Call the Etna guide\n"

test("organize: lists notes with folder:, leaves the rest, and moves nothing until :w", function()
  local root = notes()
  write(root, "Inbox/etna.md", ETNA)
  write(root, "Inbox/sub/stromboli.md", "---\nfolder: 'Areas/Stromboli/'\n---\nlava\n")
  write(root, "Inbox/loose.md", "# No front matter\n")
  write(root, "Inbox/other-key.md", "---\nproject: Etna\n---\nx\n")
  vim.fn.mkdir(root .. "/Projects/Etna", "p")
  vim.fn.mkdir(root .. "/Areas/Stromboli", "p")
  reset(root)
  lattice.organize()
  eq(vim.api.nvim_buf_get_name(0), "lattice://organize")
  local listed = moves()
  table.sort(listed)
  eq(listed, { "Inbox/etna.md -> Projects/Etna", "Inbox/sub/stromboli.md -> Areas/Stromboli/" })
  local text = table.concat(lines(), "\n")
  assert(text:find("#   Inbox/loose.md", 1, true), text)
  assert(text:find("#   Inbox/other-key.md", 1, true), text)
  eq(exists(root .. "/Inbox/etna.md"), true)

  vim.cmd("write")
  eq(exists(root .. "/Inbox/etna.md"), false)
  eq(read(root .. "/Projects/Etna/etna.md"), ETNA) -- unchanged, front matter kept
  eq(exists(root .. "/Areas/Stromboli/stromboli.md"), true)
  eq(exists(root .. "/Inbox/loose.md"), true)
  eq(moves(), {})
  eq(vim.bo.modified, false)
end)

test("organize: deleting a line keeps the note; an edited folder is used instead", function()
  local root = notes()
  write(root, "Inbox/etna.md", ETNA)
  write(root, "Inbox/vesuvius.md", "---\nfolder: Projects/Etna\n---\nx\n")
  vim.fn.mkdir(root .. "/Projects/Etna", "p")
  vim.fn.mkdir(root .. "/Resources", "p")
  reset(root)
  lattice.organize()
  local buf_lines = lines()
  for i, line in ipairs(buf_lines) do
    if line == "Inbox/etna.md -> Projects/Etna" then
      buf_lines[i] = ""
    elseif line == "Inbox/vesuvius.md -> Projects/Etna" then
      buf_lines[i] = "Inbox/vesuvius.md -> Resources"
    end
  end
  vim.api.nvim_buf_set_lines(0, 0, -1, false, buf_lines)
  vim.cmd("write")
  eq(exists(root .. "/Inbox/etna.md"), true)
  eq(exists(root .. "/Resources/vesuvius.md"), true)
end)

test("organize: never creates folders, overwrites files or leaves the root", function()
  local root = notes()
  write(root, "Inbox/a.md", "---\nfolder: Projects/Missing\n---\n")
  write(root, "Inbox/b.md", "---\nfolder: Projects/Etna\n---\nnew\n")
  write(root, "Projects/Etna/b.md", "old\n")
  write(root, "Inbox/c.md", "---\nfolder: ../outside\n---\n")
  write(root, "Inbox/d.md", "---\nfolder: Inbox/sub\n---\n")
  vim.fn.mkdir(root .. "/Inbox/sub", "p")
  reset(root)
  lattice.organize()
  local before = moves()
  vim.cmd("write")
  eq(#moves(), #before) -- all four stay listed
  eq(vim.fn.isdirectory(root .. "/Projects/Missing"), 0)
  eq(read(root .. "/Projects/Etna/b.md"), "old\n")
  for _, name in ipairs({ "a", "b", "c", "d" }) do
    eq(exists(root .. "/Inbox/" .. name .. ".md"), true)
  end
end)

test("organize: only inbox notes move; unsaved buffers block their move; open buffers follow", function()
  local root = notes()
  write(root, "Inbox/open.md", ETNA)
  write(root, "Inbox/dirty.md", ETNA:gsub("Call", "Ring"))
  write(root, "Projects/keep.md", "x\n")
  vim.fn.mkdir(root .. "/Projects/Etna", "p")
  vim.fn.mkdir(root .. "/Resources", "p")
  reset(root)
  vim.cmd.edit(vim.fn.fnameescape(root .. "/Inbox/dirty.md"))
  vim.api.nvim_buf_set_lines(0, -1, -1, false, { "unsaved" })
  vim.cmd("split " .. vim.fn.fnameescape(root .. "/Inbox/open.md"))
  local open_win = vim.api.nvim_get_current_win()
  vim.cmd("wincmd j")
  vim.cmd("enew")
  lattice.organize()
  local buf_lines = lines()
  buf_lines[#buf_lines + 1] = "Projects/keep.md -> Resources"
  vim.api.nvim_buf_set_lines(0, 0, -1, false, buf_lines)
  vim.cmd("write")
  eq(exists(root .. "/Projects/Etna/open.md"), true)
  eq(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(open_win)), root .. "/Projects/Etna/open.md")
  eq(exists(root .. "/Inbox/dirty.md"), true)
  eq(exists(root .. "/Projects/keep.md"), true)
  local left = moves()
  table.sort(left)
  eq(left, { "Inbox/dirty.md -> Projects/Etna", "Projects/keep.md -> Resources" })
end)

test("organize: says why when nothing has a folder: key or there is no inbox", function()
  local root = notes()
  write(root, "Inbox/loose.md", "x\n")
  reset(root)
  local before = vim.api.nvim_get_current_buf()
  lattice.organize()
  eq(vim.api.nvim_get_current_buf(), before)
  local root2 = notes()
  reset(root2)
  lattice.organize()
  eq(vim.api.nvim_get_current_buf() ~= vim.fn.bufnr("lattice://organize"), true)
end)

test("organize: parse skips comments and blanks and flags malformed lines", function()
  local found, bad = organize.parse({ "# c", "", "Inbox/a b.md -> Projects/X", "nonsense" })
  eq(found, { { rel = "Inbox/a b.md", folder = "Projects/X", line = 3 } })
  eq(#bad, 1)
end)

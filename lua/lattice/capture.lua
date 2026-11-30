-- :LatticeCapture: a new note in the inbox folder. It works only
-- when Neovim's working directory is inside the notes root and the
-- `inbox.path` folder exists, so it does nothing in other projects. It
-- saves the new, empty note at once so the dashboard lists it: the one
-- place Lattice writes a file without the user's :write (AGENTS.md).
local config = require("lattice.config")
local process = require("lattice.inbox_process")

local M = {}

local function inside(path, dir)
  return path == dir or vim.startswith(path, dir .. "/")
end

--- The inbox folder (a real path), or nil and the reason it can't be used.
function M.inbox_dir()
  local root = config.options.root
  local real_root = root and vim.uv.fs_realpath(root)
  if not real_root then
    return nil, "no notes root is set up (setup({ root = … }))"
  end
  local cwd = vim.uv.fs_realpath(vim.fn.getcwd()) or vim.fn.getcwd()
  if not inside(cwd, real_root) then
    return nil, ("the working directory is not inside the notes root %s"):format(vim.fn.fnamemodify(root, ":~"))
  end
  local cfg, _, err = config.load(real_root)
  if not cfg then
    return nil, err
  end
  local folder = cfg.inbox.path
  local real_dir = vim.uv.fs_realpath(real_root .. "/" .. folder)
  local stat = real_dir and vim.uv.fs_stat(real_dir)
  if not (stat and stat.type == "directory" and inside(real_dir, real_root)) then
    return nil, ("there is no %s/ folder in the notes root"):format(folder)
  end
  return real_dir
end

--- The default file name, `<today>-scratch-<n>.md`, where n is one
--- more than the highest n already in the inbox folder for today (or in an
--- open buffer there).
function M.default_name(dir)
  local prefix = os.date("%Y-%m-%d") .. "-scratch-"
  local pattern = "^" .. vim.pesc(prefix) .. "(%d+)%.md$"
  local highest = 0
  local function consider(name)
    local n = tonumber(name:match(pattern))
    if n and n > highest then
      highest = n
    end
  end
  for name in vim.fs.dir(dir) do
    consider(name)
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local path = vim.api.nvim_buf_get_name(buf)
    if vim.fs.dirname(path) == dir then
      consider(vim.fs.basename(path))
    end
  end
  return prefix .. (highest + 1) .. ".md"
end

-- Where a typed answer puts the note: `dir` and the file name without
-- ".md". A full path (starting with "/" or "~") goes where it says, but
-- only into a folder that exists; anything else is a name in the inbox.
local function target(answer, inbox, default)
  answer = vim.trim(answer):gsub("%.md$", "")
  if answer == "" then
    return inbox, (default:gsub("%.md$", ""))
  end
  local first = answer:sub(1, 1)
  if first ~= "/" and first ~= "~" then
    return inbox, answer
  end
  local path = vim.fs.normalize(answer)
  local dir, name = vim.fs.dirname(path), vim.fs.basename(path)
  if vim.fn.isdirectory(dir) == 0 then
    return nil, ("%s is not an existing folder"):format(vim.fn.fnamemodify(dir, ":~"))
  end
  if name == "" then
    return nil, "the path has no file name"
  end
  return vim.uv.fs_realpath(dir) or dir, name
end

-- A window that can show a file: not a float, not a special buffer
-- (a file explorer, terminal or Lattice view), not 'winfixbuf'.
local function file_window(win)
  local buf = vim.api.nvim_win_get_buf(win)
  return vim.api.nvim_win_get_config(win).relative == ""
    and vim.bo[buf].buftype == ""
    and not vim.wo[win].winfixbuf
end

-- Opens `path` in a file window and returns its buffer. A sidebar such as
-- the Snacks explorer may be current; editing there makes the sidebar
-- move the file elsewhere (or close itself), and the save then hit the
-- sidebar's own buffer. So use the current window only if it shows a
-- file, else another one on this tab, else a new split.
local function open(path)
  local current = vim.api.nvim_get_current_win()
  local target = file_window(current) and current or nil
  if not target then
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if file_window(win) then
        target = win
        break
      end
    end
  end
  if target then
    vim.api.nvim_set_current_win(target)
    vim.cmd.edit(vim.fn.fnameescape(path))
  else
    vim.cmd("botright vsplit " .. vim.fn.fnameescape(path))
  end
  return vim.fn.bufadd(path)
end

-- Asks for a file name, offering the default: Enter accepts it, or type
-- another. A plain name goes in the inbox; a full path ("/…" or "~/…")
-- goes in that folder, which must exist. The note is always Markdown:
-- ".md" is added when the name lacks it. The empty note is saved, then
-- opened in insert mode. A name that is already taken gets " 2", " 3",
-- …, so no existing file is overwritten.
function M.new_note()
  local dir, reason = M.inbox_dir()
  if not dir then
    vim.notify("Lattice: no inbox note created: " .. reason, vim.log.levels.WARN)
    return
  end
  local default = M.default_name(dir)
  vim.ui.input({ prompt = "Inbox note: ", default = default }, function(answer)
    if answer == nil then
      return
    end
    local folder, name = target(answer, dir, default)
    if not folder then
      vim.notify("Lattice: no note created: " .. name, vim.log.levels.WARN)
      return
    end
    local path = process.free_path(folder, process.file_stem(name))
    local buf = open(path)
    local ok, err = pcall(vim.api.nvim_buf_call, buf, function()
      vim.cmd("silent write")
    end)
    if not ok then
      vim.notify(("Lattice: couldn't save %s: %s"):format(vim.fn.fnamemodify(path, ":~"), err), vim.log.levels.ERROR)
    end
    local win = vim.fn.bufwinid(buf)
    if win ~= -1 then
      vim.api.nvim_set_current_win(win)
    end
    vim.cmd.startinsert()
  end)
end

return M

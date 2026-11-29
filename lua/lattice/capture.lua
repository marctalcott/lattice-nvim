-- :LatticeCapture: a new, unsaved note in the inbox folder. It works only
-- when Neovim's working directory is inside the notes root and the
-- `inbox.path` folder exists, so it does nothing in other projects.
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

-- Asks for a file name, offering the default: Enter accepts it, or type
-- another. The note is always Markdown: ".md" is added when the typed name
-- lacks it. Opens `<inbox>/<name>.md` empty, in insert mode. A name that is
-- already taken gets " 2", " 3", …. Nothing is written until the user saves.
function M.new_note()
  local dir, reason = M.inbox_dir()
  if not dir then
    vim.notify("Lattice: no inbox note created: " .. reason, vim.log.levels.WARN)
    return
  end
  local default = M.default_name(dir)
  vim.ui.input({ prompt = "Inbox note: ", default = default }, function(name)
    if name == nil then
      return
    end
    name = vim.trim(name):gsub("%.md$", "")
    if name == "" then
      name = default:gsub("%.md$", "")
    end
    local path = process.free_path(dir, process.file_stem(name))
    vim.cmd.edit(vim.fn.fnameescape(path))
    vim.cmd.startinsert()
  end)
end

return M

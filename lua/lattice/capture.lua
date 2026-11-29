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

-- Opens `<inbox>/<title>.md` (or `<title> 2.md`, …) with a `# <title>`
-- line. An empty title uses the date and time. Nothing is written until
-- the user saves.
function M.new_note()
  local dir, reason = M.inbox_dir()
  if not dir then
    vim.notify("Lattice: no inbox note created: " .. reason, vim.log.levels.WARN)
    return
  end
  vim.ui.input({ prompt = "Inbox note title: " }, function(title)
    if title == nil then
      return
    end
    title = vim.trim(title)
    if title == "" then
      title = os.date("Note %Y-%m-%d %H%M")
    end
    local path = process.free_path(dir, process.file_stem(title))
    vim.cmd.edit(vim.fn.fnameescape(path))
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "# " .. title, "", "" })
    vim.api.nvim_win_set_cursor(0, { 3, 0 })
  end)
end

return M

-- :LatticeOrganize: file the notes in the inbox folder by their front matter
-- `folder:` key (LATTICE_INBOX_SPEC Amendment 2). It opens a review buffer
-- listing `<note> -> <folder>`; the user's :w of that buffer is the commit
-- point, and only then are the files moved, byte for byte. Notes without a
-- `folder:` key stay in the inbox. Lattice never creates a folder and never
-- overwrites a file.
local config = require("lattice.config")
local keywords = require("lattice.keywords")
local scanner = require("lattice.scanner")

local M = {}

local BUFFER_NAME = "lattice://organize"
local ARROW = " -> "

local function inside(path, dir)
  return path == dir or vim.startswith(path, dir .. "/")
end

-- The real notes root, its inbox folder (relative and real), or nil and why.
local function locate()
  local root = config.options.root
  local real_root = root and vim.uv.fs_realpath(root)
  if not real_root then
    return nil, "no notes root is set up (setup({ root = … }))"
  end
  local cfg, _, err = config.load(real_root)
  if not cfg then
    return nil, err
  end
  local folder = cfg.inbox.path
  local real_inbox = vim.uv.fs_realpath(real_root .. "/" .. folder)
  local stat = real_inbox and vim.uv.fs_stat(real_inbox)
  if not (stat and stat.type == "directory" and inside(real_inbox, real_root)) then
    return nil, ("there is no %s/ folder in the notes root"):format(folder)
  end
  return { root = real_root, inbox = folder, real_inbox = real_inbox }
end

-- The loaded buffer for `path` (compared by real path), or nil.
local function buffer_for(path)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    if name ~= "" and vim.api.nvim_buf_is_loaded(buf) then
      if name == path or vim.uv.fs_realpath(name) == path then
        return buf
      end
    end
  end
end

-- A note's lines: its open buffer when loaded (it may be unsaved, as a
-- scan reads it), else the file.
local function note_lines(path)
  local buf = buffer_for(path)
  if buf then
    return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  end
  local file = io.open(path, "r")
  if not file then
    return nil
  end
  local text = file:read("*a") or ""
  file:close()
  return vim.split(text, "\n", { plain = true })
end

--- The inbox notes, split by whether their front matter names a folder.
--- @return { moves: {rel: string, folder: string}[], staying: string[] }|nil, string|nil
function M.plan()
  local where, err = locate()
  if not where then
    return nil, err
  end
  local plan = { moves = {}, staying = {}, inbox = where.inbox }
  for _, capture in ipairs(scanner.list_inbox(where.root, where.inbox, {}) or {}) do
    local lines = note_lines(capture.path)
    local folder = lines and keywords.front_matter_scalar(lines, "folder")
    if folder then
      plan.moves[#plan.moves + 1] = { rel = capture.rel, folder = folder }
    else
      plan.staying[#plan.staying + 1] = capture.rel
    end
  end
  return plan
end

--- The review buffer's lines for a plan.
function M.render(plan)
  local lines = {
    ("# Organize %s/ — :w moves each note to its folder; nothing moves until then."):format(plan.inbox),
    "# Delete a line to leave that note in place, or edit its folder. q closes.",
    "",
  }
  for _, move in ipairs(plan.moves) do
    lines[#lines + 1] = move.rel .. ARROW .. move.folder
  end
  if #plan.staying > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = ("# Staying in %s/ (no folder: in front matter):"):format(plan.inbox)
    for _, rel in ipairs(plan.staying) do
      lines[#lines + 1] = "#   " .. rel
    end
  end
  return lines
end

--- Parses the review buffer: the `<note> -> <folder>` lines, skipping
--- blank lines and `#` comments. Returns the moves (with their line
--- numbers) and a list of lines that could not be read.
function M.parse(lines)
  local moves, bad = {}, {}
  for i, line in ipairs(lines) do
    local text = vim.trim(line)
    if text ~= "" and text:sub(1, 1) ~= "#" then
      local rel, folder = text:match("^(.*%S)%s+%->%s+(.-)$")
      if rel and folder ~= "" then
        moves[#moves + 1] = { rel = rel, folder = folder, line = i }
      else
        bad[#bad + 1] = { line = i, message = ("line %d is not <note> -> <folder>"):format(i) }
      end
    end
  end
  return moves, bad
end

-- A relative path inside the root, without "./" or a trailing "/", or nil.
local function clean(rel)
  rel = vim.trim(rel):gsub("/+$", ""):gsub("^%./", "")
  local first = rel:sub(1, 1)
  if rel == "" or first == "/" or first == "~" or ("/" .. rel .. "/"):find("/../", 1, true) then
    return nil
  end
  return rel
end

-- Checks one move. Returns the source and target paths, or nil and why.
local function check(move, where, claimed)
  local rel = clean(move.rel)
  local source = rel and vim.uv.fs_realpath(where.root .. "/" .. rel)
  if not source then
    return nil, ("%s: no such note"):format(move.rel)
  end
  if not inside(source, where.real_inbox) or source == where.real_inbox then
    return nil, ("%s: only notes in %s/ can be organized"):format(move.rel, where.inbox)
  end
  local folder = clean(move.folder)
  if not folder then
    return nil, ("%s: folder %q must be a folder inside the notes root"):format(move.rel, move.folder)
  end
  local dir = vim.uv.fs_realpath(where.root .. "/" .. folder)
  local stat = dir and vim.uv.fs_stat(dir)
  if not (stat and stat.type == "directory") then
    return nil, ("%s: there is no %s/ folder (Lattice never creates folders)"):format(move.rel, folder)
  end
  if not inside(dir, where.root) then
    return nil, ("%s: %s/ is outside the notes root"):format(move.rel, folder)
  end
  if inside(dir, where.real_inbox) then
    return nil, ("%s: %s/ is in the inbox folder"):format(move.rel, folder)
  end
  local target = dir .. "/" .. vim.fs.basename(source)
  if vim.uv.fs_lstat(target) or buffer_for(target) or claimed[target] then
    return nil, ("%s: %s/%s already exists; rename one of them"):format(move.rel, folder, vim.fs.basename(source))
  end
  local buf = buffer_for(source)
  if buf and vim.bo[buf].modified then
    return nil, ("%s has unsaved changes; save or discard them first"):format(move.rel)
  end
  return { source = source, target = target, buf = buf }
end

-- Moves a note and points its open buffer, if any, at the new path.
local function move_file(item)
  local ok, err = vim.uv.fs_rename(item.source, item.target)
  if not ok then
    return false, err
  end
  local buf = item.buf
  if buf and vim.api.nvim_buf_is_valid(buf) then
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      pcall(vim.api.nvim_win_call, win, function()
        vim.cmd.edit(vim.fn.fnameescape(item.target))
      end)
    end
    if #vim.fn.win_findbuf(buf) == 0 then
      pcall(vim.api.nvim_buf_delete, buf, {})
    end
  end
  return true
end

--- Applies the moves listed in `lines`. Returns the lines to keep in the
--- review buffer (comments, and moves that failed), how many notes moved,
--- and the problems found.
function M.apply(lines)
  local where, err = locate()
  if not where then
    return lines, 0, { err }
  end
  local moves, bad = M.parse(lines)
  local problems = vim.tbl_map(function(b)
    return b.message
  end, bad)
  local done, claimed, sources = {}, {}, {}
  local moved, last_target = 0, nil
  for _, move in ipairs(moves) do
    local item, why = check(move, where, claimed)
    if item and sources[item.source] then
      item, why = nil, ("%s is listed more than once"):format(move.rel)
    end
    if item then
      local ok, rename_err = move_file(item)
      if ok then
        moved = moved + 1
        done[move.line] = true
        claimed[item.target], sources[item.source] = true, true
        last_target = item.target
      else
        problems[#problems + 1] = ("%s: %s"):format(move.rel, rename_err)
      end
    else
      problems[#problems + 1] = why
    end
  end
  if last_target then
    -- An open dashboard rescans once, dropping the moved notes from INBOX.
    require("lattice.dashboard").on_note_saved(last_target)
  end
  local kept = {}
  for i, line in ipairs(lines) do
    if not done[i] then
      kept[#kept + 1] = line
    end
  end
  return kept, moved, problems
end

local function on_write(buf)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local kept, moved, problems = M.apply(lines)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, kept)
  vim.bo[buf].modified = false
  local summary = ("Lattice: moved %d note%s"):format(moved, moved == 1 and "" or "s")
  if #problems > 0 then
    vim.notify(summary .. "; left in place:\n" .. table.concat(problems, "\n"), vim.log.levels.WARN)
  else
    vim.notify(summary)
  end
end

-- A window that can show a normal buffer: not a float, not a sidebar or
-- special buffer, not 'winfixbuf'.
local function usable(win)
  local b = vim.api.nvim_win_get_buf(win)
  return vim.api.nvim_win_get_config(win).relative == "" and vim.bo[b].buftype == "" and not vim.wo[win].winfixbuf
end

local function show(buf)
  local existing = vim.fn.bufwinid(buf)
  if existing ~= -1 then
    vim.api.nvim_set_current_win(existing)
    return
  end
  local win = vim.api.nvim_get_current_win()
  if not usable(win) then
    win = nil
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if usable(w) then
        win = w
        break
      end
    end
  end
  if win then
    vim.api.nvim_set_current_win(win)
    vim.api.nvim_win_set_buf(win, buf)
  else
    vim.cmd("botright vsplit")
    vim.api.nvim_win_set_buf(0, buf)
  end
end

--- Opens the review buffer for the inbox folder.
function M.open()
  local plan, err = M.plan()
  if not plan then
    vim.notify("Lattice: nothing to organize: " .. err, vim.log.levels.WARN)
    return
  end
  if #plan.moves == 0 then
    local msg = #plan.staying == 0 and ("Lattice: %s/ is empty"):format(plan.inbox)
      or ("Lattice: no note in %s/ has a folder: in its front matter (%d left in place)"):format(
        plan.inbox,
        #plan.staying
      )
    vim.notify(msg)
    return
  end
  local buf = vim.fn.bufnr(BUFFER_NAME)
  if buf == -1 then
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, BUFFER_NAME)
    vim.bo[buf].buftype = "acwrite"
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].swapfile = false
    vim.bo[buf].filetype = "lattice-organize"
    vim.api.nvim_create_autocmd("BufWriteCmd", {
      buffer = buf,
      callback = function()
        on_write(buf)
      end,
    })
    vim.keymap.set("n", "q", function()
      if vim.bo[buf].modified then
        vim.notify("Lattice: unsaved changes; :w moves the notes, :bwipeout! discards", vim.log.levels.WARN)
        return
      end
      vim.api.nvim_buf_delete(buf, {})
    end, { buffer = buf, desc = "Lattice: close organize" })
  end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, M.render(plan))
  vim.bo[buf].modified = false
  show(buf)
  vim.api.nvim_win_set_cursor(0, { math.min(4, vim.api.nvim_buf_line_count(buf)), 0 })
end

return M

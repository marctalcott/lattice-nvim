-- Assignee, tags and properties on the heading under the cursor
-- (<leader>o@, <leader>oq, <leader>oP). Fictional volcanoes and people.
local H = require("helpers")
local test, eq, write, notes, reset = H.test, H.eq, H.write, H.notes, H.reset
local lattice, config = H.lattice, H.config
local mutate = require("lattice.mutate")

local DEFAULT = config.defaults()

local function L(text)
  return vim.split(text, "\n", { plain = true })
end

local function T(lines)
  return table.concat(lines, "\n")
end

-- Opens `text` as a note with the cursor on line `row`, answers each
-- prompt in turn from `answers`, runs `fn`, and returns the buffer text
-- and the prompts' { prompt, default } pairs.
local function run(text, row, answers, fn)
  local root = notes()
  local path = write(root, "a.md", text)
  reset(root)
  vim.cmd.edit(vim.fn.fnameescape(path))
  vim.api.nvim_win_set_cursor(0, { row, 0 })
  local saved, asked = vim.ui.input, {}
  vim.ui.input = function(opts, callback)
    asked[#asked + 1] = { opts.prompt, opts.default }
    callback(table.remove(answers, 1))
  end
  local ok, err = pcall(fn)
  vim.ui.input = saved
  assert(ok, err)
  return T(vim.api.nvim_buf_get_lines(0, 0, -1, false)), asked
end

-- Pure edits -------------------------------------------------------------------

test("read_tags accepts spaces, colons or commas, drops repeats, refuses bad characters", function()
  eq(mutate.read_tags("etna design"), { "etna", "design" })
  eq(mutate.read_tags(":etna:design:"), { "etna", "design" })
  eq(mutate.read_tags("etna, design etna"), { "etna", "design" })
  eq(mutate.read_tags(""), {})
  local list, err = mutate.read_tags("etna fuji-2")
  eq(list, nil)
  assert(err:find('"fuji-2"', 1, true), err)
end)

test("set_tags replaces only the heading's own tags, after state, priority and title", function()
  local function tags(text, list, line)
    return T(assert(mutate.set_tags(L(text), DEFAULT, line or 1, list)))
  end
  eq(tags("## TODO [#A] Review architecture", { "etna", "design" }), "## TODO [#A] Review architecture :etna:design:")
  eq(tags("## TODO Review architecture :old:", { "new" }), "## TODO Review architecture :new:")
  eq(tags("## TODO Review architecture :old:", {}), "## TODO Review architecture")
  eq(tags("## Notes", { "x" }), "## Notes :x:")
  eq(tags("## TODO", { "x" }), "## TODO :x:")
  eq(tags("## TODO :x:", {}), "## TODO")
  -- An inherited tag is not written again (§6.3).
  local out, skipped = mutate.set_tags(L("# Etna :engineering:\n## TODO Review"), DEFAULT, 2, { "engineering", "design" })
  eq(T(out), "# Etna :engineering:\n## TODO Review :design:")
  eq(skipped, { "engineering" })
  eq(mutate.own_tags(L("# Etna :engineering:\n## TODO Review :design:"), DEFAULT, 2), { "design" })
end)

test("property reads the heading's own value, not an inherited one", function()
  local lines = L("# Etna\n:PROPERTIES:\n:ASSIGNED: Elira Voss\n:END:\n## TODO Review\n:PROPERTIES:\n:Effort: 2:00\n:END:")
  eq(mutate.property(lines, 1, "assigned"), "Elira Voss")
  eq(mutate.property(lines, 5, "ASSIGNED"), nil)
  eq(mutate.property(lines, 5, "EFFORT"), "2:00")
  local value, err = mutate.property(lines, 2, "X")
  eq(value, nil)
  eq(err, "no heading on this line")
end)

-- Commands ---------------------------------------------------------------------

test("<leader>o@ adds :ASSIGNED:, offers the current person, changes and removes it", function()
  local text, asked = run("# Etna\n\n## TODO Review architecture\nbody", 3, { "@Elira Voss" }, lattice.assign)
  eq(text, "# Etna\n\n## TODO Review architecture\n:PROPERTIES:\n:ASSIGNED: Elira Voss\n:END:\nbody")
  eq(asked, { { "Assigned to (empty removes): ", "" } })
  text, asked = run("## TODO Review\n:PROPERTIES:\n:ASSIGNED: Elira Voss\n:EFFORT: 1:00\n:END:", 1, { "Tavren Solis" }, lattice.assign)
  eq(asked[1][2], "Elira Voss")
  eq(text, "## TODO Review\n:PROPERTIES:\n:ASSIGNED: Tavren Solis\n:EFFORT: 1:00\n:END:")
  text = run("## TODO Review\n:PROPERTIES:\n:ASSIGNED: Elira Voss\n:END:\nbody", 1, { "" }, lattice.assign)
  eq(text, "## TODO Review\nbody")
end)

test("<leader>o@ goes after the planning line, and the dashboard reads the person", function()
  local text = run("## WAITING Venue reply\nDEADLINE: <2026-11-20 Fri>", 1, { "Elira Voss" }, lattice.assign)
  eq(text, "## WAITING Venue reply\nDEADLINE: <2026-11-20 Fri>\n:PROPERTIES:\n:ASSIGNED: Elira Voss\n:END:")
  local parsed = H.parse(text)
  eq(parsed.tasks[1].person, "Elira Voss")
end)

test("<leader>oq sets tags, offering the heading's own; an inherited one is reported, not added", function()
  local text, asked = run("# Etna :engineering:\n## TODO Review :old:", 2, { "engineering design" }, lattice.set_tags)
  eq(asked, { { "Tags (space-separated; empty removes): ", "old" } })
  eq(text, "# Etna :engineering:\n## TODO Review :design:")
  assert(H.last_notify().message:find("already inherited, so not added: engineering", 1, true), H.last_notify().message)
  text = run("## TODO Review :old:", 1, { "bad-tag" }, lattice.set_tags)
  eq(text, "## TODO Review :old:")
  assert(H.last_notify().message:find("nothing changed", 1, true), H.last_notify().message)
end)

test("<leader>oP asks for a name, then the value with the current one offered", function()
  local text, asked = run("## TODO Review\n:PROPERTIES:\n:Effort: 1:00\n:END:", 1, { "effort", "2:30" }, lattice.set_property)
  eq(asked, { { "Property: ", nil }, { ":effort: (empty removes): ", "1:00" } })
  eq(text, "## TODO Review\n:PROPERTIES:\n:Effort: 2:30\n:END:") -- keeps the spelling
  text = run("## TODO Review", 1, { ":ID:", "etna-review-001" }, lattice.set_property)
  eq(text, "## TODO Review\n:PROPERTIES:\n:ID: etna-review-001\n:END:")
  text = run("## TODO Review\n:PROPERTIES:\n:ID: x\n:END:", 1, { "ID", "" }, lattice.set_property)
  eq(text, "## TODO Review")
end)

test("<leader>oP refuses names that aren't drawer properties, or have spaces", function()
  local text = run("## TODO Review", 1, { "deadline", "x" }, lattice.set_property)
  eq(text, "## TODO Review")
  assert(H.last_notify().message:find(":LatticeDeadline", 1, true), H.last_notify().message)
  text = run("## TODO Review", 1, { "two words", "x" }, lattice.set_property)
  eq(text, "## TODO Review")
  assert(H.last_notify().message:find("no spaces or colons", 1, true), H.last_notify().message)
end)

test("assignee, tags and property need the cursor on a heading", function()
  for _, fn in ipairs({ lattice.assign, lattice.set_tags, lattice.set_property }) do
    local text, asked = run("## TODO Review\nbody", 2, { "x", "y" }, fn)
    eq(text, "## TODO Review\nbody")
    eq(#asked, 0)
    assert(H.last_notify().message:find("put the cursor on a heading", 1, true), H.last_notify().message)
  end
end)

test("cancelling the prompt changes nothing", function()
  for _, fn in ipairs({ lattice.assign, lattice.set_tags, lattice.set_property }) do
    eq((run("## TODO Review :x:", 1, {}, fn)), "## TODO Review :x:")
  end
end)

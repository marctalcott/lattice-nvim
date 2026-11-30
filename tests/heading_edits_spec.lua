-- Assignee, tags and properties on the heading under the cursor
-- (:LatticeAssign, :LatticeSetTags, :LatticeSetProperty).
local H = require("helpers")
local lattice = H.lattice
local test, eq, reset = H.test, H.eq, H.reset

-- Answers each vim.ui.input prompt in turn, recording what was prefilled.
local function answering(answers, fn)
  local saved, prompts = vim.ui.input, {}
  vim.ui.input = function(opts, callback)
    prompts[#prompts + 1] = { prompt = opts.prompt, default = opts.default }
    callback(table.remove(answers, 1))
  end
  local ok, err = pcall(fn)
  vim.ui.input = saved
  if not ok then
    error(err, 0)
  end
  return prompts
end

local function note(text, row)
  reset(nil)
  vim.cmd("enew!")
  vim.bo.filetype = "markdown"
  vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.split(text, "\n", { plain = true }))
  vim.api.nvim_win_set_cursor(0, { row, 0 })
end

local function text()
  return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
end

-- Assignee (<leader>o@) ------------------------------------------------------

test("assign: adds an :ASSIGNED: drawer after the planning line", function()
  note("## TODO Book the Etna guide\nDEADLINE: <2026-12-04 Fri>\nnotes", 1)
  local prompts = answering({ "Elira Voss" }, lattice.assign)
  eq(prompts[1].default, nil)
  eq(text(), "## TODO Book the Etna guide\nDEADLINE: <2026-12-04 Fri>\n:PROPERTIES:\n:ASSIGNED: Elira Voss\n:END:\nnotes")
end)

test("assign: prefills the current assignee and replaces it in the drawer", function()
  note("## WAITING Hekla permit\n:PROPERTIES:\n:EFFORT: 1h\n:Assigned: Elira Voss\n:END:", 1)
  local prompts = answering({ "Tomas Brandt" }, lattice.assign)
  eq(prompts[1].default, "Elira Voss")
  eq(text(), "## WAITING Hekla permit\n:PROPERTIES:\n:EFFORT: 1h\n:Assigned: Tomas Brandt\n:END:")
end)

test("assign: an empty answer removes it, and a drawer left empty goes too", function()
  note("## TODO Fuji ropes\n:PROPERTIES:\n:ASSIGNED: Elira Voss\n:END:\nbody", 1)
  answering({ "" }, lattice.assign)
  eq(text(), "## TODO Fuji ropes\nbody")
end)

test("assign: off a heading, nothing is asked or changed", function()
  note("## TODO Fuji ropes\nbody", 2)
  eq(#answering({ "Elira Voss" }, lattice.assign), 0)
  eq(text(), "## TODO Fuji ropes\nbody")
  assert(H.last_notify().message:find("put the cursor on a heading", 1, true))
end)

test("assign: cancelling changes nothing", function()
  note("## TODO Fuji ropes", 1)
  answering({ nil }, lattice.assign)
  eq(text(), "## TODO Fuji ropes")
end)

test("assign: a note edited while the prompt was open is not changed", function()
  note("## TODO Fuji ropes", 1)
  local saved = vim.ui.input
  vim.ui.input = function(_, callback)
    vim.api.nvim_buf_set_lines(0, 1, 1, false, { "typed meanwhile" })
    callback("Elira Voss")
  end
  local ok, err = pcall(lattice.assign)
  vim.ui.input = saved
  assert(ok, err)
  eq(text(), "## TODO Fuji ropes\ntyped meanwhile")
end)

-- Tags (<leader>o:) ----------------------------------------------------------

test("tags: adds tags after the title, keeping state and priority", function()
  note("## TODO [#A] Etna survey", 1)
  local prompts = answering({ "field  volcano" }, lattice.set_tags)
  eq(prompts[1].default, "")
  eq(text(), "## TODO [#A] Etna survey :field:volcano:")
end)

test("tags: prefills the current tags and replaces them", function()
  note("## TODO Etna survey :field:volcano:", 1)
  local prompts = answering({ "field, urgent:field" }, lattice.set_tags)
  eq(prompts[1].default, "field volcano")
  eq(text(), "## TODO Etna survey :field:urgent:")
end)

test("tags: an empty answer removes them", function()
  note("## TODO Etna survey :field:", 1)
  answering({ "" }, lattice.set_tags)
  eq(text(), "## TODO Etna survey")
end)

test("tags: an invalid tag is refused and nothing changes", function()
  note("## TODO Etna survey", 1)
  answering({ "ok bad-tag" }, lattice.set_tags)
  eq(text(), "## TODO Etna survey")
  assert(H.last_notify().message:find('"bad-tag" is not a valid tag', 1, true), H.last_notify().message)
end)

test("tags: the parser reads the tags that were written", function()
  note("## TODO Etna survey", 1)
  answering({ "field" }, lattice.set_tags)
  local result = H.parse(text())
  eq(result.tasks[1].tags, { "field" })
end)

-- Any property (<leader>oP) -------------------------------------------------

test("property: asks for a name, then a value, and adds it", function()
  note("## TODO Kilauea samples", 1)
  local prompts = answering({ "EFFORT", "2h" }, lattice.set_property)
  eq(prompts[1].prompt, "Property name: ")
  eq(prompts[2].prompt, "EFFORT (empty removes): ")
  eq(text(), "## TODO Kilauea samples\n:PROPERTIES:\n:EFFORT: 2h\n:END:")
end)

test("property: an existing value is prefilled; its spelling is kept; colons around the name are dropped", function()
  note("## TODO Kilauea samples\n:PROPERTIES:\n:Effort: 1h\n:END:", 1)
  local prompts = answering({ ":EFFORT:", "3h" }, lattice.set_property)
  eq(prompts[2].default, "1h")
  eq(text(), "## TODO Kilauea samples\n:PROPERTIES:\n:Effort: 3h\n:END:")
end)

test("property: an empty value removes it", function()
  note("## TODO Kilauea samples\n:PROPERTIES:\n:EFFORT: 1h\n:ASSIGNED: Elira Voss\n:END:", 1)
  answering({ "effort", "" }, lattice.set_property)
  eq(text(), "## TODO Kilauea samples\n:PROPERTIES:\n:ASSIGNED: Elira Voss\n:END:")
end)

test("property: a name with spaces, a trailing + or PROPERTIES/END is refused", function()
  for _, name in ipairs({ "two words", "TAGS+", "end", "Properties" }) do
    note("## TODO Kilauea samples", 1)
    local prompts = answering({ name, "x" }, lattice.set_property)
    eq(#prompts, 1)
    eq(text(), "## TODO Kilauea samples")
  end
end)

test("property: an empty name asks nothing more", function()
  note("## TODO Kilauea samples", 1)
  eq(#answering({ "", "x" }, lattice.set_property), 1)
  eq(text(), "## TODO Kilauea samples")
end)

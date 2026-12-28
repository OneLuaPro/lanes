-- Pandoc filter for lanes.html. It adds the reference in docs/index.html, the
-- file of the original project, to docs/oneluapro/lanes.md.in and brings it
-- into the form of the other OneLuaPro manuals: one heading for each function,
-- the chapters in the order of CHAPTERS below. A dead link, an unknown part of
-- index.html and a function or option that is missing in the page or in the
-- source code are errors and stop the build.
--
-- After a merge of the original project: a new section of index.html belongs
-- into CHAPTERS or DROPPED. A box with a blue background there (#E0E0FF) is a
-- signature and gets a heading, a yellow one (#FFFFE0) is an example.
--
-- Metadata: reference = docs/index.html, src = folder of the source code

local stringify = pandoc.utils.stringify

-- Comment in lanes.md.in that is replaced by the reference
local REFERENCE = "<!-- reference -->"

-- The chapters and the sections of index.html (h2 or h3) they consist of. A
-- section with "" gets no heading of its own.
local CHAPTERS = {
   { "Configuration", "configuration", { { "initialization", "" } } },
   { "Starting lanes", "starting-lanes",
     { { "creation", "" }, { "coroutines", "Coroutine lanes" },
       { "free-running-lanes", "Lanes without a handle" } } },
   { "Status and results", "status-and-results",
     { { "status", "" }, { "results", "" }, { "error_trace_level", "" },
       { "tracking", "" } } },
   { "Ending lanes", "ending-lanes",
     { { "cancelling", "" }, { "finalizers", "" },
       { "cancelling_cancel", "pcall and cancellation" } } },
   { "Lindas", "linda-objects",
     { { "lindas", "" }, { "keepers", "One linda or several" } } },
   { "Timers and time", "timers-and-time", { { "timers", "" } } },
   { "Locks and counters", "locks-and-counters", { { "locks", "" } } },
   { "Priority and CPU cores", "priority-and-cpu-cores",
     { { "priority", "" }, { "affinity", "" } } },
   { "Passing data", "passing-data",
     { { "limitations-on-data-passing", "What can be passed" },
       { "function_notes", "C functions and userdata" },
       { "lane-handles-dont-travel", "Lane handles" },
       { "beware-with-print-and-file-output", "print and files" },
       { "performance", "Performance" } } },
   { "For authors of C modules", "for-authors-of-c-modules",
     { { "required-of-module-makers", "Initialization of a module" },
       { "clonable_userdata", "Clonable userdata" },
       { "deep_userdata", "Deep userdata" } } },
}

-- Sections of index.html that are not in the page: replaced by lanes.md.in or
-- of no use in OneLuaPro, where Lanes is already built and installed
local DROPPED = {
   description = true, features = true, limitations = true, systems = true,
   installing = true, apicheatsheet = true, embedding = true, other = true,
   changes = true,
}

-- Links in index.html to places that have another name in the page
local MOVED = { limitations = "limitations-on-data-passing",
                other = "limitations-on-data-passing",
                generator_settings = "lanes.gen",
                finally = "lanes.finally" }

-- In the source code, but not for use in scripts
local INTERNAL = { ["lanes.set_singlethreaded"] = true }

local COLOR_SIGNATURE, COLOR_EXAMPLE = "#E0E0FF", "#FFFFE0"

local function check (condition, ...)
   if not condition then
      error("lanes docs: " .. table.concat({ ... }), 0)
   end
   return condition
end

local function readFile (name)
   local file = check(io.open(name, "r"), "cannot read ", name)
   local text = file:read("a")
   file:close()
   return text
end

-- Code of index.html: tabs to blanks, without the common indentation
local function cleanCode (text)
   text = text:gsub("\t", "   "):gsub("[ ]+\n", "\n")
   text = text:gsub("^\n+", ""):gsub("%s+$", "")
   local indent
   for line in (text .. "\n"):gmatch("(.-)\n") do
      if line:find("%S") then
         local width = #line:match("^ *")
         indent = math.min(indent or width, width)
      end
   end
   return (("\n" .. text):gsub("\n" .. (" "):rep(indent or 0), "\n"):sub(2))
end

-- One name for the same thing: lane_h, linda_h and h -> lane and linda
local function unifyNames (text)
   text = text:gsub("%f[%w_]lane_h%f[^%w_]", "lane")
   text = text:gsub("%f[%w_]linda_h%f[^%w_]", "linda")
   text = text:gsub("%f[%w_]h:resume", "lane:resume")
   text = text:gsub("%f[%w_]h:", "linda:")
   return (text:gsub("^h = lanes%.linda", "linda = lanes.linda"))
end

local function codeLanguage (text)
   if text:find("lua_State", 1, true) or text:find("class ", 1, true) then
      return "cpp"
   end
   return "lua"
end

local function eachCell (tab, visit)
   for _, body in ipairs(tab.bodies) do
      for _, row in ipairs(body.body) do
         visit(row.cells, row)
      end
   end
end

-- The names of the functions and fields in a signature, as in the headings
local function signatureNames (text)
   local names, known = pandoc.List(), {}
   local function add (name)
      if not known[name] then
         known[name] = true
         names:insert(name)
      end
   end
   for line in (text .. "\n"):gmatch("(.-)\n") do
      line = line:gsub("%-%-.*", ""):gsub("lanes%.cancel_error", "")
      for object, sign, name in line:gmatch("([%a_]+)([.:])([%a_]+)") do
         if object == "lane" then
            add("lane" .. sign .. name)
         elseif object == "linda" then
            add("linda" .. sign .. name)
         elseif object == "lanes" then
            add("lanes." .. name)
         end
      end
      if line:find("lane[1]", 1, true) then
         add("lane[n]")
      end
      for _, name in ipairs({ "cancel_test", "set_finalizer" }) do
         if line:find("%f[%w_]" .. name .. "%(") then
            add(name)
         end
      end
   end
   return names
end

-- "lane:join" -> "lane:join()", fields stay as they are
local FIELDS = { ["lane.status"] = true, ["linda.status"] = true,
                 ["lane.error_trace_level"] = true, ["lane[n]"] = true }

local function functionHeadings (text)
   local result = pandoc.Blocks({})
   local names = signatureNames(text)
   if #names == 0 then
      return result                       -- no function, a declaration in C++
   end
   local inlines = pandoc.Inlines({})
   for i, name in ipairs(names) do
      if i > 1 then
         inlines:extend({ pandoc.Str(","), pandoc.Space() })
      end
      local label = FIELDS[name] and name or name .. "()"
      inlines:insert(pandoc.Code(label))
      -- The heading has the anchor of the first name. The others stand in front
      -- of it, inside they would also get into the table of contents.
      if i > 1 then
         result:insert(pandoc.Plain(pandoc.Span({}, pandoc.Attr(name))))
      end
   end
   result:insert(pandoc.Header(2, inlines, pandoc.Attr(names[1])))
   return result
end

local convertBlocks

-- A table with options: name, values, description
local function optionList (tab, prefix)
   local items = pandoc.List()
   eachCell(tab, function (cells, row)
      local names = stringify(cells[1].contents):gsub("%s+", " ")
      local term = pandoc.Inlines({})
      for name in names:gmatch("%.([%w_]+)") do
         if #term > 0 then
            term:extend({ pandoc.Str(","), pandoc.Space() })
         end
         term:insert(pandoc.Span(pandoc.Code(name),
                                 pandoc.Attr(prefix .. name)))
      end
      local comma = { pandoc.Str(","), pandoc.Space() }
      local values = pandoc.utils.blocks_to_inlines(cells[2].contents, comma)
      values = values:walk({ LineBreak = function () return comma end })
      term:insert(pandoc.Span(values, pandoc.Attr("", { "values" })))
      items:insert({ term, { convertBlocks(cells[3].contents) } })
   end)
   return pandoc.DefinitionList(items)
end

local function valueTable (tab)
   local rows = {}
   eachCell(tab, function (cells)
      local name = stringify(cells[1].contents):match("^%s*(.-)%s*$")
      local meaning = stringify(cells[#cells].contents)
      -- libraries of other Lua versions
      if not meaning:find("(LuaJIT)", 1, true)
         and not meaning:find("(Lua 5.1 and 5.2)", 1, true) then
         rows[#rows + 1] = { pandoc.Blocks(pandoc.Plain(pandoc.Code(name))),
                             pandoc.Blocks(cells[#cells].contents) }
      end
   end)
   return pandoc.utils.from_simple_table(pandoc.SimpleTable(
      "", { pandoc.AlignLeft, pandoc.AlignLeft }, { 0, 0 },
      { pandoc.Blocks(pandoc.Plain("Name")),
        pandoc.Blocks(pandoc.Plain("Meaning")) },
      rows))
end

-- A table without borders: a remark in each row
local function remarks (tab)
   local result = pandoc.Blocks({})
   eachCell(tab, function (cells)
      result:insert(pandoc.BlockQuote(convertBlocks(cells[#cells].contents)))
   end)
   return result
end

local function convertTable (tab)
   local color = tab.attributes.bgcolor
   if color == COLOR_SIGNATURE or color == COLOR_EXAMPLE then
      local parts = pandoc.List()
      eachCell(tab, function (cells)
         for _, block in ipairs(cells[1].contents) do
            check(block.t == "CodeBlock", "unknown box: ",
                  stringify(cells[1].contents))
            parts:insert(unifyNames(cleanCode(block.text)))
         end
      end)
      local text = table.concat(parts, "\n")
      local result = pandoc.Blocks({})
      local class = codeLanguage(text)
      if color == COLOR_SIGNATURE then
         result = functionHeadings(text)
         if #result > 0 then
            local attr = pandoc.Attr("", { class, "signature" })
            result:insert(pandoc.CodeBlock(text, attr))
            return result
         end
      end
      result:insert(pandoc.CodeBlock(text, pandoc.Attr("", { class })))
      return result
   elseif tab.classes:includes("striped") then
      local title = stringify(tab.bodies[1].body[1].cells[1].contents)
      if title:find("^%.") then
         local isConfigure = title == ".allocator"
         return optionList(tab, isConfigure and "" or ".")
      end
      return valueTable(tab)
   end
   return remarks(tab)
end

function convertBlocks (blocks)
   local result = pandoc.Blocks({})
   for _, block in ipairs(blocks) do
      if block.t == "Table" then
         result:extend(pandoc.Blocks(convertTable(block)))
      elseif block.t == "BulletList" or block.t == "OrderedList" then
         for i, item in ipairs(block.content) do
            block.content[i] = convertBlocks(item)
         end
         result:insert(block)
      elseif block.t == "Div" then
         result:extend(convertBlocks(block.content))
      elseif block.t == "Para" or block.t == "Plain" then
         -- a line break in the middle of a paragraph starts a new one
         local parts, current = {}, pandoc.Inlines({})
         for _, inline in ipairs(block.content) do
            if inline.t == "LineBreak" then
               parts[#parts + 1], current = current, pandoc.Inlines({})
            else
               current:insert(inline)
            end
         end
         parts[#parts + 1] = current
         for _, part in ipairs(parts) do
            while #part > 0
               and (part[1].t == "Space" or part[1].t == "SoftBreak") do
               part:remove(1)
            end
            if #part > 0 then
               local kind = #parts > 1 and "Para" or block.t
               result:insert(pandoc[kind](part))
            end
         end
      elseif block.t ~= "HorizontalRule" then
         result:insert(block)
      end
   end
   return result
end

-- Splits index.html into its sections, id -> blocks without the heading
local function readSections (name)
   local doc = pandoc.read(readFile(name), "html")
   local sections, order, current = {}, pandoc.List(), nil
   for _, block in ipairs(doc.blocks) do
      if block.t == "Header" then
         current = pandoc.Blocks({})
         check(not sections[block.identifier], "two sections with the id ",
               block.identifier)
         sections[block.identifier] = current
         order:insert(block.identifier)
      elseif current then
         current:insert(block)
      end
   end
   return sections, order
end

local function buildReference (name)
   local result = pandoc.Blocks({})
   local sections, order = readSections(name)
   local used = {}
   for _, chapter in ipairs(CHAPTERS) do
      result:insert(pandoc.Header(1, chapter[1], pandoc.Attr(chapter[2])))
      for _, part in ipairs(chapter[3]) do
         local id, title = part[1], part[2]
         local blocks = check(sections[id], "no section ", id, " in index.html")
         used[id] = true
         if title ~= "" then
            result:insert(pandoc.Header(2, title, pandoc.Attr(id)))
         else
            MOVED[id] = MOVED[id] or chapter[2]
         end
         result:extend(convertBlocks(blocks):walk({
            Code = function (code)
               code.text = unifyNames(code.text)
               return code
            end,
            -- a link to the chapter that one is reading is of no use
            Link = function (link)
               if link.target == "#" .. id then
                  return link.content
               end
            end
         }))
      end
   end
   for _, id in ipairs(order) do
      check(used[id] or DROPPED[id], "unknown section ", id, " in index.html")
   end
   return result
end

-- Names of the functions, methods and options in the source code
local function sourceNames (folder)
   local names, options = {}, {}
   local lua = readFile(folder .. "/lanes.lua")
   local body = check(lua:match("\n(    lanes%.cancel_error = .-)\n"
                                .. "    return lanes\n"),
                      "no list of the functions in lanes.lua")
   for name in body:gmatch("\n?    lanes%.([%w_]+) = ") do
      names["lanes." .. name] = true
   end
   names["lanes.configure"] = true

   local function methods (file, object)
      local text = readFile(folder .. "/" .. file)
      local list = check(text:match('{ "__close", LG_' .. object
                                    .. "_close }(.-)\n        };"),
                         "no list of the methods in ", file)
      for name in list:gmatch('{ "(%l[%w_]*)", LG_') do
         names[object .. ":" .. name] = true
      end
   end
   methods("lane.cpp", "lane")
   methods("linda.cpp", "linda")

   for _, list in ipairs({ { "param_checkers", "" },
                           { "opt_validators", "." } }) do
      local text = check(lua:match("local " .. list[1] .. " =\n(%b{})"),
                         "no ", list[1], " in lanes.lua")
      for name in text:gmatch("\n    ([%l_]+) = ") do
         options[list[2] .. name] = true
      end
   end
   return names, options
end

local function collectIds (blocks)
   local ids = {}
   local function add (element)
      local id = element.identifier
      if id ~= "" then
         check(not ids[id], "two places with the id ", id)
         ids[id] = true
      end
   end
   blocks:walk({ Header = add, Span = add, Div = add })
   return ids
end

-- A function needs a heading or at least a mention in the reference; the
-- overview in lanes.md.in alone is not enough
local function compareNames (reference, ids, folder)
   local names, options = sourceNames(folder)
   local missing = pandoc.List()
   local code = {}
   reference:walk({ Code = function (element)
      code[element.text:gsub("%(.*", "")] = true
   end })
   for name in pairs(names) do
      if not ids[name] and not INTERNAL[name] and not code[name] then
         missing:insert(name)
      end
   end
   for name in pairs(options) do
      if not ids[name] then
         missing:insert("option " .. name)
      end
   end
   for id in pairs(ids) do
      if (id:find("^lanes%.") or id:find("^lane:") or id:find("^linda:"))
         and not names[id] then
         missing:insert(id .. " (only in the documentation)")
      end
   end
   missing:sort()
   check(#missing == 0, "not documented: ", table.concat(missing, ", "))
end

local function fixLinks (blocks, ids)
   return blocks:walk({
      Link = function (link)
         local id = link.target:match("^#(.+)$")
         if id then
            id = MOVED[id] or id
            check(ids[id], "no place for the link #", id)
            link.target = "#" .. id
         end
         link.attributes = {}
         return link
      end
   })
end

function Pandoc (doc)
   local new = buildReference(stringify(doc.meta.reference))
   local result, done = pandoc.Blocks({}), false
   for _, block in ipairs(doc.blocks) do
      if block.t == "RawBlock" and block.text:find(REFERENCE, 1, true) then
         result:extend(new)
         done = true
      else
         if block.t == "Table" then
            block.classes:insert("overview")
         end
         result:insert(block)
      end
   end
   check(done, "no place for the reference")
   local ids = collectIds(result)
   compareNames(new, ids, stringify(doc.meta.src))
   doc.blocks = fixLinks(result, ids)
   doc.meta.reference, doc.meta.src = nil, nil
   return doc
end

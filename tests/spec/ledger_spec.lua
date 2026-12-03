-- The release-1 frame (docs/v1-design.md, section 3) held to one text.
-- tests/fixtures/ledger.lua is that text; this spec checks it three ways:
--
-- 1. Against the contract: the tables of sections 3.1 to 3.10 are read from
--    docs/v1-design.md and must say what the ledger says, so the ledger
--    cannot drift from the contract (or the contract from the ledger
--    unnoticed).
-- 2. Against the Lua that answers for the frame: surface.lua's variables,
--    events and conditionals, texts.lua's words, actions.lua's actions and
--    commands, proxy.lua's binding, inputs.lua's table.
-- 3. Against src/awol_projector/driver.xml: the proxy, connections,
--    capabilities, properties, actions, events, conditionals and commands.
--    Until the coordinator's driver.xml carries a section, its test is
--    pending with the reason, never skipped in silence.
--
-- Connections, commands, events and LIST items can be added in a later
-- release but never changed or removed (FUND
-- 14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md); the
-- variables keep their order (API 36_variable/_1-AddVariable.md).

local LEDGER = require("fixtures.ledger")
local surface = require("projector.surface")
local texts = require("projector.texts")
local actions = require("projector.actions")
local proxy = require("projector.proxy")

local function read(path)
	local file = assert(io.open(path), "cannot read " .. path)
	local text = file:read("*a")
	file:close()
	return text
end

local function trim(s)
	return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function plain(s)
	return trim((tostring(s or ""):gsub("`", "")))
end

-- The contract's tables -------------------------------------------------------------

local CONTRACT = read("docs/v1-design.md")

-- The first table after the heading that starts with `heading`: a list of
-- rows, each a list of raw cells (backticks kept).
local function contract_table(heading)
	local start = CONTRACT:find("\n" .. heading, 1, true)
	assert(start, "docs/v1-design.md has no heading " .. heading)
	local rows, in_table = {}, false
	for line in CONTRACT:sub(start + 1):gmatch("([^\n]*)\n") do
		if line:match("^|") then
			in_table = true
			local cells = {}
			for cell in line:sub(2):gmatch("([^|]*)|") do
				cells[#cells + 1] = trim(cell)
			end
			if not (cells[1] or ""):match("^%-%-%-") then
				rows[#rows + 1] = cells
			end
		elseif in_table then
			break
		end
	end
	table.remove(rows, 1) -- the header
	return rows
end

-- "`On`, `Off`, `Toggle`" -> { "On", "Off", "Toggle" }
local function ticked(cell)
	local out = {}
	for item in tostring(cell):gmatch("`([^`]+)`") do
		out[#out + 1] = item
	end
	return out
end

-- The coordinator's corrections of the contract (ledger.contract_corrections),
-- applied to a list of items read from one section's table. Returns the list
-- and whether a correction was needed.
local function corrected(section_no, list)
	local needed = false
	for i, item in ipairs(list) do
		for _, c in ipairs(LEDGER.contract_corrections or {}) do
			if c.section == section_no and item == c.from then
				list[i], needed = c.to, true
			end
		end
	end
	return list, needed
end

local function names(list, field)
	local out = {}
	for _, row in ipairs(list) do
		out[#out + 1] = row[field or "name"]
	end
	return out
end

local function by(list, field)
	local out = {}
	for _, row in ipairs(list) do
		out[row[field]] = row
	end
	return out
end

describe("the ledger against the contract (docs/v1-design.md section 3)", function()
	it("3.1: the header, the script, the documentation and the proxy", function()
		local rows = by((function()
			local out = {}
			for _, cells in ipairs(contract_table("### 3.1 ")) do
				out[#out + 1] = { element = cells[1], value = cells[2], status = cells[3] }
			end
			return out
		end)(), "element")
		local h = LEDGER.header
		assert.same({ h.file }, ticked(rows["file"].value))
		local quoted = {}
		for q in rows["`<name>`, `<model>`, `<manufacturer>`, `<creator>`, `<copyright>`"].value:gmatch('"([^"]+)"') do
			quoted[#quoted + 1] = q
		end
		assert.same({ h.name, h.model, h.manufacturer }, { quoted[1], quoted[2], quoted[3] })
		local methods = rows["`<control>` / `<controlmethod>` / `<driver>`"].value
		assert.same({ h.control, h.controlmethod, h.driver }, ticked(methods))
		assert.equal(h.composer_categories, ticked(rows["`<composer_categories>`"].value)[1])
		assert.equal(h.minimum_os_version, ticked(rows["`<minimum_os_version>`"].value)[1])
		assert.truthy(rows['`<script jit="1" file="driver.lua"/>`'], "the script row")
		assert.truthy(rows['`<documentation file="www/documentation.html"/>`'], "the documentation row")
		assert.truthy(rows["`<combo>`"].value:find("removed", 1, true))
		local p = rows["`<proxies>`"]
		local binding, primary, name, kind = p.value:match('proxybindingid="(%d+)" primary="(%a+)" name="([^"]+)">(%a+)<')
		assert.same({ LEDGER.proxy.binding, LEDGER.proxy.primary, LEDGER.proxy.name, LEDGER.proxy.proxy },
			{ tonumber(binding), primary, name, kind })
		assert.truthy(p.status:find("pending K12", 1, true))
	end)

	it("3.2: every capability with its value, and what is never declared", function()
		local want = by(LEDGER.capabilities, "name")
		local seen = {}
		for _, cells in ipairs(contract_table("### 3.2 ")) do
			local value = plain(cells[2]):match("^(%S+)")
			for _, name in ipairs(ticked(cells[1])) do
				name = name:gsub("^<(.-)>$", "%1")
				if value == "not" then
					assert.truthy(({ throttled_vol_ms_rate = true, has_feedback = true, transports = true })[name],
						name .. " is not declared")
					seen[name] = "absent"
				else
					assert.is_not_nil(want[name], "the ledger lacks " .. name)
					assert.equal(value, want[name].value, name)
					local pending = cells[3]:match("^pending ([%w%s+]+)")
					if pending then
						assert.truthy(want[name].status:find("pending", 1, true), name .. " is pending in the contract")
					end
					seen[name] = true
				end
			end
		end
		for _, name in ipairs(LEDGER.capabilities_absent) do
			assert.equal("absent", seen[name], name)
		end
		-- "every bass, treble, balance and loudness flag" is the only row that names none.
		for _, cap in ipairs(LEDGER.capabilities) do
			if not seen[cap.name] then
				assert.truthy(cap.name:find("bass") or cap.name:find("treble") or cap.name:find("balance")
					or cap.name:find("loudness"), cap.name .. " is not in section 3.2")
				assert.equal("False", cap.value)
			end
		end
	end)

	it("3.3: every connection: id, type, name, classes, consumer; 4001 left out", function()
		local want = by(LEDGER.connections, "id")
		local count = 0
		for _, cells in ipairs(contract_table("### 3.3 ")) do
			local first, last = cells[1]:match("^(%d+)–(%d+)$")
			local ids = first and {} or { tonumber(cells[1]) }
			if first then
				for id = tonumber(first), tonumber(last) do ids[#ids + 1] = id end
			end
			local row_names = {}
			for name in (plain(cells[3]) .. ","):gmatch("%s*([^,]+),") do row_names[#row_names + 1] = trim(name) end
			local classes = {}
			for _, class in ipairs(ticked(cells[4])) do
				if class:match("^[A-Z_]+$") then classes[#classes + 1] = class end
			end
			for i, id in ipairs(ids) do
				if cells[7]:find("left out", 1, true) then
					assert.same(LEDGER.connections_absent, { id })
				else
					count = count + 1
					local c = want[id]
					assert.is_not_nil(c, "the ledger lacks connection " .. id)
					assert.equal(tonumber(cells[2]:match("^(%d+)")), c.type, "type of " .. id)
					assert.equal(row_names[i] or row_names[1], c.name, "name of " .. id)
					assert.same(classes, c.classes, "classes of " .. id)
					assert.equal(cells[5] == "True", c.consumer, "consumer of " .. id)
					assert.equal(cells[7]:match("^final") and "final" or "pending", c.status:match("^(%a+)"), "status of " .. id)
				end
			end
		end
		assert.equal(#LEDGER.connections, count)
	end)

	it("3.4: the input table: binding ids, names and PJLink codes", function()
		local rows = {}
		for _, cells in ipairs(contract_table("### 3.4 ")) do
			rows[#rows + 1] = { video = tonumber(cells[1]), audio = tonumber(cells[2]), name = cells[3],
				pj = ticked(cells[4])[1] }
		end
		assert.same(LEDGER.inputs, rows)
	end)

	it("3.5: the properties in order, with types and which are writable", function()
		local rows, optional = {}, {}
		for _, cells in ipairs(contract_table("### 3.5 ")) do
			local row = { name = cells[2], type = cells[3]:match("^(%u+)"), writable = cells[5]:match("^yes") ~= nil }
			if tonumber(cells[1]) then
				row.n = tonumber(cells[1])
				if cells[3]:find("<password>true</password>", 1, true) then row.password = true end
				if row.type == "LIST" then row.items = ticked(cells[4]) end
				rows[#rows + 1] = row
			else
				optional[#optional + 1] = row
			end
		end
		local want = {}
		for _, p in ipairs(LEDGER.properties) do
			want[#want + 1] = { n = p.n, name = p.name, type = p.type, writable = p.writable, password = p.password,
				items = p.items and { p.items[1], p.items[2] } or nil }
		end
		for _, row in ipairs(rows) do
			if row.items then row.items = { row.items[1], row.items[2] } end
		end
		assert.same(want, rows)
		assert.same(names(LEDGER.properties_optional), names(optional))
	end)

	it("3.6: the actions, their commands and sort order", function()
		local rows = {}
		for _, cells in ipairs(contract_table("### 3.6 ")) do
			rows[#rows + 1] = { order = tonumber(cells[1]), name = cells[2], command = ticked(cells[3])[1] }
		end
		assert.same(LEDGER.actions, rows)
	end)

	it("3.7: the events, ids final", function()
		local rows = {}
		for _, cells in ipairs(contract_table("### 3.7 ")) do
			rows[#rows + 1] = { id = tonumber(cells[1]), name = cells[2] }
		end
		local want = {}
		for _, e in ipairs(LEDGER.events) do want[#want + 1] = { id = e.id, name = e.name } end
		assert.same(want, rows)
	end)

	it("3.8: the variables, order final", function()
		local rows = {}
		for _, cells in ipairs(contract_table("### 3.8 ")) do
			rows[#rows + 1] = { order = tonumber(cells[1]), name = cells[2], type = cells[3] }
		end
		assert.same(LEDGER.variables, rows)
		for _, cells in ipairs(contract_table("### 3.8 ")) do
			local values = LEDGER.variable_values[cells[2]]
			if values and cells[2] == "CURRENT_INPUT" then
				assert.same(values, (corrected("3.8", ticked(cells[4]))))
			end
		end
	end)

	it("3.9: the conditionals: names, types and LIST items final", function()
		local rows = {}
		for _, cells in ipairs(contract_table("### 3.9 ")) do
			local items = corrected("3.9", ticked(cells[3]))
			rows[#rows + 1] = { name = cells[1], type = cells[2], items = #items > 0 and items or nil }
		end
		local want = {}
		for _, c in ipairs(LEDGER.conditionals) do want[#want + 1] = { name = c.name, type = c.type, items = c.items } end
		assert.same(want, rows)
	end)

	it("the coordinator's corrections of 2026-12-02 are in the contract's tables", function()
		local open = {}
		for _, c in ipairs(LEDGER.contract_corrections or {}) do
			local heading = "### " .. c.section .. " "
			for _, cells in ipairs(contract_table(heading)) do
				for _, cell in ipairs(cells) do
					for _, item in ipairs(ticked(cell)) do
						if item == c.from then
							open[#open + 1] = "section " .. c.section .. " still says " .. c.from .. " for " .. c.to
						end
					end
				end
			end
		end
		if #open > 0 then
			pending("contract correction pending (coordinator): " .. table.concat(open, "; "))
		end
	end)

	it("3.10: the programming commands: names, parameters, LIST items and status", function()
		local rows = {}
		for _, cells in ipairs(contract_table("### 3.10 ")) do
			local param, kind = cells[3]:match("^(%S+) %((%u+)%)$")
			rows[#rows + 1] = { order = tonumber(cells[1]), name = cells[2], param = param, type = kind,
				items = ticked(cells[4]), status = cells[5]:match("^(final)") or cells[5]:match("^(pending %w+)") }
		end
		local want = {}
		for _, c in ipairs(LEDGER.commands) do
			want[#want + 1] = { order = c.order, name = c.name, param = c.param, type = c.type, items = c.items,
				status = c.status }
		end
		assert.same(want, rows)
	end)
end)

describe("the ledger against the Lua that answers for it", function()
	it("surface adds the variables of section 3.8 in order, with their types", function()
		local got = {}
		for i, v in ipairs(surface.VARIABLES) do got[#got + 1] = { order = i, name = v.name, type = v.type } end
		assert.same(LEDGER.variables, got)
	end)

	it("surface fires the events of section 3.7 by their final ids", function()
		local named = {
			powered_on = "Powered On", powered_off = "Powered Off", on_outside = "Turned On Outside Control4",
			off_outside = "Turned Off Outside Control4", on_failed = "Power On Failed", off_failed = "Power Off Failed",
			input_changed = "Input Changed", command_failed = "Command Failed", needs_attention = "Needs Attention",
			attention_cleared = "Attention Cleared",
		}
		local ids = by(LEDGER.events, "name")
		local count = 0
		for key, id in pairs(surface.EVENTS) do
			assert.equal(ids[named[key]].id, id, key)
			count = count + 1
		end
		assert.equal(#LEDGER.events, count)
	end)

	it("surface answers the conditionals of section 3.9 with their types, items and BOOL texts", function()
		for _, c in ipairs(LEDGER.conditionals) do
			local mine = surface.CONDITIONALS[c.name]
			assert.is_not_nil(mine, c.name)
			assert.equal(c.type, mine.type)
			assert.same(c.items, mine.items)
			assert.equal(c.true_text, mine.true_text)
			assert.equal(c.false_text, mine.false_text)
		end
	end)

	it("the Power State words are the same in the row, the variable and the conditional (AV A67)", function()
		local words = {}
		for _, word in pairs(texts.POWER) do words[#words + 1] = word end
		table.sort(words)
		local items = { unpack(surface.CONDITIONALS.POWER_STATE.items) }
		table.sort(items)
		local values = { unpack(LEDGER.variable_values.POWER_STATE) }
		table.sort(values)
		assert.same(items, words)
		assert.same(values, words)
	end)

	it("every CURRENT_INPUT item is a value the variable takes", function()
		local values = {}
		for _, v in ipairs(LEDGER.variable_values.CURRENT_INPUT) do values[v] = true end
		for _, item in ipairs(surface.CONDITIONALS.CURRENT_INPUT.items) do
			assert.is_true(values[item], item)
		end
		for _, row in ipairs(LEDGER.inputs) do
			assert.equal(row.name, texts.input_var({ name = row.name, var = row.name }))
		end
		assert.equal("Android home or app", texts.input_var("android"))
		assert.equal("Other", texts.input_var("other"))
		assert.equal("Unknown", texts.input_var(nil))
	end)

	it("actions registers the actions and programming commands of sections 3.6 and 3.10", function()
		assert.same(LEDGER.actions, actions.ACTIONS)
		for i, c in ipairs(LEDGER.commands) do
			local mine = actions.COMMANDS[i]
			assert.same({ c.order, c.name, c.param, c.items }, { mine.order, mine.name, mine.param, mine.items })
		end
		for _, item in ipairs(LEDGER.commands[2].items) do
			assert.is_string(actions.KEY_IDS[item], item)
		end
	end)

	it("Send Key's items name keys the keys module has", function()
		local ok, keys = pcall(require, "projector.keys")
		if not ok then
			pending("projector/keys.lua does not load yet: " .. tostring(keys))
			return
		end
		for _, item in ipairs(LEDGER.commands[2].items) do
			assert.is_table(keys.KEYS[actions.KEY_IDS[item]], item)
		end
	end)

	it("the proxy glue is on the ledger's proxy binding", function()
		assert.equal(LEDGER.proxy.binding, proxy.BINDING)
		assert.equal(LEDGER.proxy.binding, by(LEDGER.connections, "type")[2].id)
	end)

	it("inputs.lua's table has the ledger's binding ids, names and codes", function()
		local ok, inputs = pcall(require, "projector.inputs")
		if not ok then
			pending("projector/inputs.lua does not load yet: " .. tostring(inputs))
			return
		end
		local got = {}
		for _, row in ipairs(inputs.TABLE) do
			got[#got + 1] = { video = row.video, audio = row.audio, name = row.name, pj = row.pj }
		end
		assert.same(LEDGER.inputs, got)
	end)
end)

-- driver.xml -------------------------------------------------------------------------

local XML = read("src/awol_projector/driver.xml"):gsub("<!%-%-.-%-%->", "")
local RELEASE_XML = read("src/awol_projector/driver.xml")
	:gsub("<!%-%- DEV%-ONLY BEGIN.-<!%-%- DEV%-ONLY END %-%->", ""):gsub("<!%-%-.-%-%->", "")

local function field(body, tag)
	local v = body and body:match("<" .. tag .. ">(.-)</" .. tag .. ">")
	return v and trim(v) or nil
end

local function each(body, tag)
	local out = {}
	for inner in (body or ""):gmatch("<" .. tag .. "[^>]*>(.-)</" .. tag .. ">") do out[#out + 1] = inner end
	return out
end

local function section(xml, tag)
	return xml:match("<" .. tag .. ">(.-)</" .. tag .. ">")
end

local function items(body)
	local out = {}
	for _, item in ipairs(each(section(body or "", "items"), "item")) do out[#out + 1] = trim(item) end
	return out
end

-- The test of one section of driver.xml, pending while the coordinator's
-- driver.xml does not carry it yet.
local function xml_it(what, has, fn)
	it(what, function()
		if not has() then
			pending("driver.xml has no " .. what .. " yet: the coordinator's integration adds it (section 3)")
			return
		end
		fn()
	end)
end

describe("the ledger against driver.xml", function()
	xml_it("tv proxy on 5001", function()
		return XML:find('proxybindingid="5001"', 1, true) ~= nil
	end, function()
		local attrs, kind = XML:match("<proxy%s([^>]*)>(.-)</proxy>")
		assert.equal(LEDGER.proxy.proxy, trim(kind))
		assert.equal(tostring(LEDGER.proxy.binding), attrs:match('proxybindingid="(%d+)"'))
		assert.equal(LEDGER.proxy.primary, attrs:match('primary="(%a+)"'))
		assert.equal(LEDGER.proxy.name, attrs:match('name="([^"]+)"'))
		assert.is_nil(XML:find("<combo>", 1, true), "the scaffold's combo element is removed")
		assert.equal(LEDGER.header.minimum_os_version, field(XML, "minimum_os_version"))
		assert.equal(LEDGER.header.control, field(XML, "control"))
		assert.equal(LEDGER.header.composer_categories, field(section(XML, "composer_categories") or "", "category"))
	end)

	xml_it("connections", function()
		return section(XML, "connections") ~= nil
	end, function()
		local got = {}
		for _, body in ipairs(each(section(XML, "connections"), "connection")) do
			local classes = {}
			for _, class in ipairs(each(section(body, "classes"), "class")) do
				classes[#classes + 1] = field(class, "classname")
			end
			got[#got + 1] = { id = tonumber(field(body, "id")), type = tonumber(field(body, "type")),
				name = field(body, "connectionname"), classes = classes, consumer = field(body, "consumer") == "True" }
		end
		local want = {}
		for _, c in ipairs(LEDGER.connections) do
			want[#want + 1] = { id = c.id, type = c.type, name = c.name, classes = c.classes, consumer = c.consumer }
		end
		local function sorted(list)
			table.sort(list, function(a, b) return a.id < b.id end)
			return list
		end
		assert.same(sorted(want), sorted(got))
	end)

	xml_it("capabilities", function()
		return section(XML, "capabilities") ~= nil
	end, function()
		local caps = section(XML, "capabilities")
		for _, cap in ipairs(LEDGER.capabilities) do
			assert.equal(cap.value, field(caps, cap.name), cap.name)
		end
		for _, name in ipairs(LEDGER.capabilities_absent) do
			assert.is_nil(caps:find("<" .. name .. ">", 1, true), name .. " is never declared")
		end
	end)

	xml_it("release properties (Status and the rest of section 3.5)", function()
		return RELEASE_XML:find("<name>Status</name>", 1, true) ~= nil
	end, function()
		local got = {}
		for _, body in ipairs(each(section(RELEASE_XML, "properties"), "property")) do
			got[#got + 1] = { name = field(body, "name"), type = field(body, "type"),
				writable = field(body, "readonly") ~= "true", password = field(body, "password") == "true" or nil }
		end
		local want = {}
		for _, p in ipairs(LEDGER.properties) do
			want[#want + 1] = { name = p.name, type = p.type, writable = p.writable, password = p.password }
		end
		-- Power Off Method ships only if H7 says so (V24): accepted after the 16, nothing else.
		if #got > #want and got[#got].name == "Power Off Method" then
			table.remove(got)
		end
		assert.same(want, got)
		local debug = each(section(RELEASE_XML, "properties"), "property")[2]
		assert.same(LEDGER.properties[2].items, items(debug))
		assert.equal(LEDGER.properties[2].default, field(debug, "default"))
	end)

	xml_it("actions", function()
		return section(XML, "actions") ~= nil
	end, function()
		local got, orders = {}, {}
		for _, body in ipairs(each(section(RELEASE_XML, "actions"), "action")) do
			local order = tonumber(field(body, "sort_order"))
			assert.is_nil(orders[order], "sort_order " .. tostring(order) .. " used twice")
			orders[order or -1] = true
			got[#got + 1] = { order = order, name = field(body, "name"), command = field(body, "command") }
		end
		assert.same(LEDGER.actions, got)
	end)

	xml_it("events", function()
		return section(XML, "events") ~= nil
	end, function()
		local got = {}
		for _, body in ipairs(each(section(XML, "events"), "event")) do
			local id = tonumber(field(body, "id"))
			assert.equal(id, tonumber(field(body, "sort_order")), "sort_order of event " .. tostring(id))
			assert.truthy((field(body, "description") or ""):find("NAME", 1, true), "NAME in event " .. tostring(id))
			got[#got + 1] = { id = id, name = field(body, "name") }
		end
		local want = {}
		for _, e in ipairs(LEDGER.events) do want[#want + 1] = { id = e.id, name = e.name } end
		assert.same(want, got)
	end)

	xml_it("conditionals", function()
		return section(XML, "conditionals") ~= nil
	end, function()
		local got = {}
		for _, body in ipairs(each(section(XML, "conditionals"), "conditional")) do
			local list = items(body)
			assert.truthy((field(body, "description") or ""):find("NAME", 1, true), field(body, "name"))
			got[#got + 1] = { id = tonumber(field(body, "id")), name = field(body, "name"), type = field(body, "type"),
				items = #list > 0 and list or nil, true_text = field(body, "true_text"),
				false_text = field(body, "false_text") }
		end
		local want = {}
		for _, c in ipairs(LEDGER.conditionals) do
			want[#want + 1] = { id = c.id, name = c.name, type = c.type, items = c.items, true_text = c.true_text,
				false_text = c.false_text }
		end
		assert.same(want, got)
	end)

	xml_it("programming commands", function()
		return section(XML, "commands") ~= nil
	end, function()
		local got = {}
		for _, body in ipairs(each(section(XML, "commands"), "command")) do
			local params = each(section(body, "params"), "param")
			assert.equal(1, #params, field(body, "name"))
			local description = field(body:gsub("<params>.-</params>", ""), "description") or ""
			assert.truthy(description:find("NAME", 1, true) and description:find("PARAM1", 1, true), field(body, "name"))
			got[#got + 1] = { order = tonumber(field(body, "sort_order")), name = field(body:gsub("<params>.-</params>", ""),
				"name"), param = field(params[1], "name"), type = field(params[1], "type"), items = items(params[1]) }
		end
		local want = {}
		for _, c in ipairs(LEDGER.commands) do
			want[#want + 1] = { order = c.order, name = c.name, param = c.param, type = c.type, items = c.items }
		end
		assert.same(want, got)
	end)
end)

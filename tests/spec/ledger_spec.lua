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
-- 3. Against src/awol_ltv3500/driver.xml: the proxy, connections,
--    capabilities, properties, actions, events, conditionals and commands.
--    Until the coordinator's driver.xml carries a section, its test is
--    pending with the reason, never skipped in silence.
--
-- Connections, commands, events and LIST items can be added in a later
-- release but never changed or removed (FUND
-- 14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md); the
-- variables keep their order (API 36_variable/_1-AddVariable.md).
--
-- Amended 2026-12-04 (release 2.0, docs/projector-driver-design.md): the
-- package is awol_ltv3500.c4z on the projector proxy. The rows that contract
-- amends (P1, P2, P4, P6, F1, F2, F4: ledger.release_2_amends) are held to its
-- tables and to driver.xml with 2.0's values, and docs/v1-design.md section 3
-- is held to 1.0's values of the same rows (ledger.release_1); every other row
-- is 1.0's and still held to docs/v1-design.md. The control method must be
-- lower case (P4), and the Navigator icons of F4 must be declared as the
-- ledger lists them, each a PNG of its size under the package's www/.
--
-- Amended 2026-12-06 (#68, beta 5): the HDMI inputs' audio inputs 3000 to
-- 3002 are removed and audio_consumer_count is 1 (F6). docs/v1-design.md
-- sections 3.2 to 3.4 are held to their 1.0 values (ledger.release_1 and the
-- count's own release_1), or to 2.0's where they were amended in place; F6's
-- row in the 2.0 contract is pending until that contract has it.
--
-- Amended 2026-12-03 (v1 V59, the frame commit): the contract's tables now
-- carry the icon pair (3.1), the fallback audio frame with the eARC output
-- 4001 (3.2, 3.3, 3.12), properties 17 to 20 with their range, default and
-- tooltip (3.5) and Use This Address (3.6). The property type is read with
-- '^([%u_]+)' so RANGED_INTEGER is not RANGED; a ledger row's min, max,
-- default and tooltip are held to the contract's text and to driver.xml;
-- AUDIO_FRAME and the delay maxima of projector/config.lua are held to the
-- XML once config.lua has them. An action whose handler is not in
-- actions.lua yet is the ledger's `actions_dormant`, reported as pending.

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
-- Release 2.0's contract: the rows that amend 1.0's frame.
local CONTRACT_2_PATH = "docs/projector-driver-design.md"
local CONTRACT_2 = read(CONTRACT_2_PATH)

-- The first table after the heading that starts with `heading` in `text`
-- (the file `path`): a list of rows, each a list of raw cells (backticks
-- kept).
local function table_after(text, path, heading)
	local start = text:find("\n" .. heading, 1, true)
	assert(start, path .. " has no heading " .. heading)
	local rows, in_table = {}, false
	for line in text:sub(start + 1):gmatch("([^\n]*)\n") do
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

local function contract_table(heading)
	return table_after(CONTRACT, "docs/v1-design.md", heading)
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
		local h, r1 = LEDGER.header, LEDGER.release_1
		-- The file, the name and the control method are 1.0's here: 2.0 amends them (P1, P2, P4).
		assert.same({ r1.file }, ticked(rows["file"].value))
		local quoted = {}
		for q in rows["`<name>`, `<model>`, `<manufacturer>`, `<creator>`, `<copyright>`"].value:gmatch('"([^"]+)"') do
			quoted[#quoted + 1] = q
		end
		assert.same({ r1.name, h.model, h.manufacturer }, { quoted[1], quoted[2], quoted[3] })
		assert.truthy(rows["`<name>`, `<model>`, `<manufacturer>`, `<creator>`, `<copyright>`"].value:find(
			"`" .. h.creator .. "`", 1, true), "the creator")
		local methods = rows["`<control>` / `<controlmethod>` / `<driver>`"].value
		assert.same({ h.control, r1.controlmethod, h.driver }, ticked(methods))
		assert.equal(h.composer_categories, ticked(rows["`<composer_categories>`"].value)[1])
		assert.equal(h.minimum_os_version, ticked(rows["`<minimum_os_version>`"].value)[1])
		assert.truthy(rows['`<script jit="1" file="driver.lua"/>`'], "the script row")
		assert.truthy(rows['`<documentation file="www/documentation.html"/>`'], "the documentation row")
		assert.truthy(rows["`<combo>`"].value:find("removed", 1, true))
		local p = rows["`<proxies>`"]
		local binding, primary, name, kind = p.value:match('proxybindingid="(%d+)" primary="(%a+)" name="([^"]+)">(%a+)<')
		assert.same({ LEDGER.proxy.binding, LEDGER.proxy.primary, LEDGER.proxy.name, r1.proxy },
			{ tonumber(binding), primary, name, kind })
		assert.truthy(p.status:find(r1.proxy_status, 1, true))
		-- The icon pair (V55): the paths of the header's two elements and the proxy's
		-- two attributes are the contract's, and the proxy row says it also carries them.
		-- They are 1.0's names here: 2.0 renames both files after its own (P6).
		local icons = rows["icons"]
		assert.truthy(icons, "the icons row")
		for _, path in ipairs({ r1.small, r1.large }) do
			assert.truthy(icons.value:find(path, 1, true), path)
		end
		for _, path in ipairs({ h.small, h.large }) do
			assert.falsy(icons.value:find(path, 1, true), path .. " is 2.0's name (P6), not 1.0's")
		end
		for _, attr in ipairs({ 'image_source="' .. h.image_source .. '"', 'small_image="' .. r1.small .. '"',
			'large_image="' .. r1.large .. '"' }) do
			assert.truthy(icons.value:find(attr, 1, true), attr)
		end
		assert.same({ LEDGER.proxy.image_source, LEDGER.proxy.small_image, LEDGER.proxy.large_image },
			{ h.image_source, h.small, h.large })
		assert.truthy(p.status:find("icon attributes", 1, true), "the proxies row points at the icon attributes")
		-- Not declared, pending PTK2 (the native power delay); and in 1.0 not K17's Navigator set either,
		-- which 2.0 declares (F4).
		local config = rows["`<config>`"]
		assert.truthy(config and config.status:find("pending PTK2", 1, true))
		for _, element in ipairs(LEDGER.config_absent) do
			assert.truthy(config.value:find("`<" .. element .. ">`", 1, true), element)
		end
		local nav = rows["`navigator_display_option`, `display_icons`"]
		assert.truthy(nav and nav.value:find("not declared", 1, true) and nav.status:find("pending K17", 1, true))
		for _, capability in ipairs(r1.navigator_absent) do
			assert.truthy(nav.element:find("`" .. capability .. "`", 1, true), capability)
		end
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
					-- A row 2.0 amended (audio_consumer_count, #68 F6) is held to its 1.0 value here, or to 2.0's
					-- where the contract was amended in place.
					local cap = want[name]
					if cap.release_1 and value ~= cap.value then cap = cap.release_1 end
					assert.equal(value, cap.value, name)
					local pending = cells[3]:match("^pending ([%w%s+]+)")
					if pending then
						assert.truthy(cap.status:find("pending", 1, true), name .. " is pending in the contract")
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

	-- The contract's wording of a port's flags, built from the ledger's: the four that are False in
	-- one phrase, the one that is True after it ("each with `auto_connect`, `monitor_connection`,
	-- `keep_connection` and `keep_alive` False and `suppress_connection_events` True").
	local function port_flags_phrase(flags)
		local off, on = {}, {}
		for _, flag in ipairs({ "auto_connect", "monitor_connection", "keep_connection", "keep_alive",
			"suppress_connection_events" }) do
			local list = flags[flag] and on or off
			list[#list + 1] = "`" .. flag .. "`"
		end
		local last = table.remove(off)
		return "each with " .. table.concat(off, ", ") .. " and " .. last .. " False and "
			.. table.concat(on, " and ") .. " True"
	end

	it("3.3: every connection: id, type, name, classes, consumer, binding, ports; 4001 declared", function()
		local want = by(LEDGER.connections, "id")
		-- 1.0's connections that 2.0 removed (3000 to 3002, #68 F6): held to their 1.0 values where the
		-- contract still lists them, counted apart.
		local removed = by(LEDGER.release_1.connections, "id")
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
					local c = want[id]
					if c ~= nil then count = count + 1 else c = removed[id] end
					assert.is_not_nil(c, "the ledger lacks connection " .. id)
					assert.equal(tonumber(cells[2]:match("^(%d+)")), c.type, "type of " .. id)
					assert.equal(row_names[i] or row_names[1], c.name, "name of " .. id)
					assert.same(classes, c.classes, "classes of " .. id)
					assert.equal(cells[5] == "True", c.consumer, "consumer of " .. id)
					-- The Notes cell: where it names the proxy binding, the ledger has it.
					local stated = cells[6]:match('proxybindingid="(%d+)"')
					if stated then
						assert.equal(tonumber(stated), c.binding, "proxybindingid of " .. id)
					end
					-- The Class cell of a network connection: its ports, in order, each with the
					-- same five flags (v1 section 3.3: "each with `auto_connect`, ... False and
					-- `suppress_connection_events` True"; "no delimiter").
					if c.ports then
						local ports = {}
						for n in (cells[4]:match("ports (.-), each with") or ""):gmatch("%d+") do
							ports[#ports + 1] = tonumber(n)
						end
						assert.same(c.ports, ports, "ports of " .. id)
						assert.truthy(cells[4]:find(port_flags_phrase(c.port_flags), 1, true),
							"the port flags of " .. id .. " are not the contract's")
						assert.truthy(cells[4]:find("no delimiter", 1, true), "the contract says 6001 has no delimiter")
					else
						assert.is_nil(c.port_flags, "port_flags on " .. id)
					end
					-- 1.0's status where 2.0 amends it (F2: 5001's class is reported, release_1 keeps K12).
					local status = (c.release_1 and c.release_1.status) or c.status
					assert.equal(cells[7]:match("^final") and "final" or "pending", status:match("^(%a+)"), "status of " .. id)
				end
			end
		end
		assert.equal(#LEDGER.connections, count)
	end)

	it("3.4: the input table: binding ids, names and PJLink codes", function()
		-- The Audio id column is 1.0's: an HDMI row's id there is the alias 2.0 keeps (#68), or, where the
		-- contract was amended in place, no id at all.
		local rows, want = {}, {}
		for i, cells in ipairs(contract_table("### 3.4 ")) do
			local audio = tonumber(cells[2]:match("^(%d+)"))
			local r = LEDGER.inputs[i] or {}
			rows[#rows + 1] = { video = tonumber(cells[1]), audio = audio, name = cells[3], pj = ticked(cells[4])[1] }
			want[#want + 1] = { video = r.video, audio = (audio ~= nil and audio == r.alias) and r.alias or r.audio,
				name = r.name, pj = r.pj }
		end
		assert.equal(#LEDGER.inputs, #rows)
		assert.same(want, rows)
	end)

	-- What the Values cell of a property row says is its default: "`Off` (default)",
	-- "`On` (default; ...)" or "default `text`; then ..." (a LIST's, then a STRING's).
	local function contract_default(values)
		return values:match("`([^`]+)` %(default") or values:match("^default `([^`]+)`")
	end

	it("3.5: the properties in order, with types, ranges, defaults and which are writable", function()
		local rows, optional = {}, {}
		for _, cells in ipairs(contract_table("### 3.5 ")) do
			local row = { name = cells[2], type = cells[3]:match("^([%u_]+)"), writable = cells[5]:match("^yes") ~= nil }
			if tonumber(cells[1]) then
				row.n = tonumber(cells[1])
				if cells[3]:find("<password>true</password>", 1, true) then row.password = true end
				if row.type == "LIST" then row.items = ticked(cells[4]) end
				if row.type == "RANGED_INTEGER" then
					local lo, hi, default = cells[4]:match("^(%d+) to (%d+), default (%d+)")
					row.min, row.max, row.default = tonumber(lo), tonumber(hi), tonumber(default)
				else
					row.default = contract_default(cells[4])
				end
				row.pending = cells[5]:match("pending (%u+%d)")
				rows[#rows + 1] = row
			else
				optional[#optional + 1] = row
			end
		end
		-- section 3.5 as v1 wrote it: beta 4's renamed rows under their v1 labels, H4's none text as v1's, and the
		-- three hidden old rows (section 12 H5) left out, since they are those v1 rows
		local want = {}
		for _, p in ipairs(LEDGER.properties) do
			if not p.hidden then
				want[#want + 1] = { n = p.n, name = p.v1_name or p.name, type = p.type, writable = p.writable,
					password = p.password, items = p.items and { p.items[1], p.items[2] } or nil, min = p.min, max = p.max,
					default = p.v1_default or p.default, pending = p.status and p.status:match("^pending (%u+%d)") or nil }
			end
		end
		for _, row in ipairs(rows) do
			if row.items then row.items = { row.items[1], row.items[2] } end
		end
		assert.same(want, rows)
		assert.same(names(LEDGER.properties_optional), names(optional))
	end)

	it("3.5: each tooltip of the ledger is the contract's text", function()
		local flat = CONTRACT:gsub("%s+", " ")
		local checked = 0
		for _, p in ipairs(LEDGER.properties) do
			if p.tooltip and not p.hidden then
				checked = checked + 1
				assert.truthy(flat:find(p.tooltip, 1, true), p.name .. ": the tooltip is not in docs/v1-design.md")
			end
		end
		assert.equal(3, checked, "rows 17 to 19 carry a tooltip")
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

-- Release 2.0 (docs/projector-driver-design.md) ---------------------------------------

-- The 2.0 contract's table after `heading`, by its first cell (P1, F4, ...).
local function contract_2_rows(heading)
	local out = {}
	for _, cells in ipairs(table_after(CONTRACT_2, CONTRACT_2_PATH, heading)) do
		out[cells[1]] = cells
	end
	return out
end

describe("the ledger against the 2.0 contract (docs/projector-driver-design.md sections 2 and 3)", function()
	local h, r1 = LEDGER.header, LEDGER.release_1
	local P = contract_2_rows("## 2. ")
	local F = contract_2_rows("## 3. ")

	it("names a row of the contract for every amendment, and every amendment changes 1.0's value", function()
		local rows, lagging = { P = P, F = F }, {}
		for _, a in ipairs(LEDGER.release_2_amends) do
			if a.issue and not rows[a.row:sub(1, 1)][a.row] then
				-- An amendment made after the contract (#68's F6): pending until the contract has its row.
				lagging[#lagging + 1] = a.row .. " (#" .. a.issue .. ")"
			else
				assert.truthy(rows[a.row:sub(1, 1)][a.row], a.row .. " is a row of " .. CONTRACT_2_PATH)
			end
			assert.are_not.equal(a.from, a.to, a.row .. ": " .. a.what .. " is not changed")
		end
		if #lagging > 0 then
			pending(CONTRACT_2_PATH .. " has no row " .. table.concat(lagging, ", ") .. " yet")
		end
	end)

	it("P1: the file, after its directory", function()
		local value = P["P1"][3]
		assert.same(h.file, ticked(value)[1])
		assert.truthy(value:find("`src/" .. h.file:gsub("%.c4z$", "") .. "/`", 1, true), "the directory")
		assert.are_not.equal(r1.file, h.file)
	end)

	it("P2: the Composer name, which differs from 1.0's", function()
		assert.equal(h.name, ticked(P["P2"][3])[1])
		assert.are_not.equal(r1.name, h.name)
		assert.truthy(P["P2"][4]:find('"' .. r1.name .. '"', 1, true), "the row names 1.0's name it must differ from")
	end)

	it("P3: the manufacturer, creator and model are 1.0's", function()
		assert.truthy(P["P3"][3]:find("unchanged from 1.0", 1, true))
		for _, tag in ipairs({ "manufacturer", "creator", "model" }) do
			assert.truthy(P["P3"][2]:find("`<" .. tag .. ">`", 1, true), tag)
		end
	end)

	it("P4: the control method, lower case", function()
		local value = P["P4"][3]
		assert.equal(h.controlmethod, ticked(value)[1])
		assert.equal(h.controlmethod:lower(), h.controlmethod, "the ledger's control method is lower case")
		assert.truthy(value:find("lower case", 1, true), "the contract says lower case")
		assert.are_not.equal(r1.controlmethod, h.controlmethod)
		assert.equal(r1.controlmethod:lower(), h.controlmethod, "the same method, 1.0's in upper case")
	end)

	it("P5: neither <search_type> nor <replaces>", function()
		for _, tag in ipairs(LEDGER.header_absent) do
			assert.truthy(P["P5"][2]:find("`<" .. tag .. ">`", 1, true), tag)
		end
	end)

	it("P6: the Composer icon pair, 1.0's files renamed after the package", function()
		local named = ticked(P["P6"][3])
		assert.same({ h.small, h.large }, { named[1], named[2] })
		local base = h.file:gsub("%.c4z$", "")
		local old = r1.file:gsub("%.c4z$", "")
		assert.same({ "images/devices_sm/" .. base .. "_16.png", "images/devices_lg/" .. base .. "_32.png" },
			{ h.small, h.large }, "2.0's pair is named after its own file")
		assert.same({ "images/devices_sm/" .. old .. "_16.png", "images/devices_lg/" .. old .. "_32.png" },
			{ r1.small, r1.large }, "1.0's pair was named after 1.0's file")
		assert.truthy(P["P6"][3]:find("renamed", 1, true), "the contract says the pair is renamed")
	end)

	it("F1: the projector proxy on 5001, with 1.0's binding, name and icon attributes", function()
		local value = F["F1"][3]
		local binding, primary, name, source, kind = value:match(
			'proxybindingid="(%d+)" primary="(%a+)" name="([^"]+)" image_source="([^"]+)".->(%a+)</proxy>')
		assert.same({ LEDGER.proxy.binding, LEDGER.proxy.primary, LEDGER.proxy.name, LEDGER.proxy.image_source,
			LEDGER.proxy.proxy }, { tonumber(binding), primary, name, source, kind })
		assert.are_not.equal(r1.proxy, LEDGER.proxy.proxy)
		assert.truthy(F["F1"][4]:find("O1", 1, true) and LEDGER.proxy.status:find("^final"), "decided by O1")
	end)

	it("F2: 5001's class TV, reported", function()
		local c = by(LEDGER.connections, "id")[LEDGER.proxy.binding]
		assert.same(c.classes, { ticked(F["F2"][3])[1] })
		assert.truthy(F["F2"][4]:find("^REPORTED"), "the contract's status")
		assert.truthy(c.status:find("^reported"), "the ledger's status")
		assert.equal(r1.proxy_status, c.release_1.status, "1.0's status of 5001 was its proxy's")
	end)

	it("F3 and F5: 1.0's capabilities and every id, item for item", function()
		assert.truthy(F["F3"][3]:find("1.0's fallback frame, item for item", 1, true))
		assert.truthy(F["F5"][3]:find("as in 1.0, ids unchanged", 1, true))
	end)

	it("F4: the Navigator icons, one a size, inside <capabilities>", function()
		local value, nav = F["F4"][3], LEDGER.navigator
		assert.truthy(value:find("inside `<capabilities>`", 1, true))
		local opening = "<" .. nav.element .. ' proxybindingid="(%d+)"><' .. nav.group .. ">"
		assert.equal(tostring(nav.binding), value:match(opening))
		local template = value:match('<Icon width="N" height="N">([^<]+)</Icon>')
		assert.truthy(template, "the Icon template")
		local sizes = {}
		for n in (value:match("for N = ([%d, ]+)$") or ""):gmatch("%d+") do sizes[#sizes + 1] = tonumber(n) end
		local want_sizes, want_addresses, addresses = {}, {}, {}
		for _, icon in ipairs(nav.icons) do
			want_sizes[#want_sizes + 1] = icon.size
			want_addresses[#want_addresses + 1] = nav.prefix .. icon.path
		end
		for _, n in ipairs(sizes) do addresses[#addresses + 1] = (template:gsub("_N%.png$", "_" .. n .. ".png")) end
		assert.same(want_sizes, sizes)
		assert.same(want_addresses, addresses)
		assert.equal("controller://driver/" .. h.file:gsub("%.c4z$", "") .. "/", nav.prefix,
			"the address names the package's own file name")
	end)

	it("F6: the HDMI inputs' audio inputs 3000 to 3002 removed, audio_consumer_count 1 (#68)", function()
		-- The ledger: 1.0's three rows are gone from 2.0's connections, each was an HDMI audio input of an
		-- HDMI video input of the same name that the input table keeps the id of as its alias, and the
		-- count follows the audio inputs left (3003).
		local now, video = by(LEDGER.connections, "id"), by(LEDGER.inputs, "video")
		local aliases = {}
		for _, r in ipairs(LEDGER.inputs) do
			if r.alias then aliases[r.alias] = r end
		end
		local ids = {}
		for _, c in ipairs(r1.connections) do
			ids[#ids + 1] = c.id
			assert.is_nil(now[c.id], c.id .. " is not a connection of 2.0")
			assert.same({ 6, true, { "HDMI" } }, { c.type, c.consumer, c.classes }, c.id .. " was an HDMI audio input")
			assert.equal(c.name, aliases[c.id] and aliases[c.id].name, c.id .. " is its HDMI input's alias")
			assert.is_nil(aliases[c.id].audio, c.id .. ": its HDMI input has no audio input")
		end
		assert.same({ 3000, 3001, 3002 }, ids)
		local inputs = 0
		for _, c in ipairs(LEDGER.connections) do
			if c.type == 6 and c.consumer then inputs = inputs + 1 end
		end
		local cap = by(LEDGER.capabilities, "name").audio_consumer_count
		assert.same({ tostring(inputs), "4" }, { cap.value, cap.release_1.value })
		assert.equal(3003, video[1003].audio, "AV In keeps its audio input")
		-- The 2.0 contract's row, once it has one: it names the ids and the issue.
		local row = F["F6"]
		if not row then
			pending(CONTRACT_2_PATH .. " has no row F6 for #68 yet")
			return
		end
		local text = table.concat(row, " | ")
		for _, needle in ipairs({ "3000", "3002", "#68" }) do
			assert.truthy(text:find(needle, 1, true), "row F6 names " .. needle)
		end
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
		local dormant, live = {}, {}
		for _, a in ipairs(LEDGER.actions) do
			if LEDGER.actions_dormant[a.command] then
				dormant[#dormant + 1] = a.command
			else
				live[#live + 1] = a
			end
		end
		local got = {}
		for _, a in ipairs(actions.ACTIONS) do got[#got + 1] = a.command end
		if #got == #LEDGER.actions then
			-- actions.lua carries the whole frame: the lists, orders included, are one.
			assert.same(LEDGER.actions, actions.ACTIONS)
			dormant = {}
		else
			-- Until then every row but the dormant ones is there, in the ledger's order; the
			-- orders are the ledger's once actions.lua renumbers (the dormant row shifted them).
			local want = {}
			for _, a in ipairs(live) do want[#want + 1] = a.command end
			assert.same(want, got)
			for i, a in ipairs(live) do assert.equal(a.name, actions.ACTIONS[i].name) end
		end
		for i, c in ipairs(LEDGER.commands) do
			local mine = actions.COMMANDS[i]
			assert.same({ c.order, c.name, c.param, c.items }, { mine.order, mine.name, mine.param, mine.items })
		end
		for _, item in ipairs(LEDGER.commands[2].items) do
			assert.is_string(actions.KEY_IDS[item], item)
		end
		if #dormant > 0 then
			local why = {}
			for _, command in ipairs(dormant) do why[#why + 1] = command .. ": " .. LEDGER.actions_dormant[command] end
			pending("declared in the frame, not in actions.lua yet: " .. table.concat(why, "; "))
		end
	end)

	it("every action actions.lua lists is registered with a handler to run (no row without its RUN entry)", function()
		-- Actions:register builds one closure per row of M.ACTIONS over `run`, the handler its RUN table
		-- names for the command; a row whose RUN entry is missing registers anyway and a click then
		-- raises inside dispatch's pcall, which logs an error and leaves no outcome record (AC1). The
		-- closure's upvalue `run` is the handler, so the row and its entry have to land together:
		-- the pull request that gives UseThisAddress its M.ACTIONS row must give it RUN.UseThisAddress.
		-- (A test-only use of Lua 5.1's debug library; no driver code calls it.)
		local dispatch = { actions = {}, commands = {} }
		actions.new({}):register(dispatch)
		for _, a in ipairs(actions.ACTIONS) do
			local closure = dispatch.actions[a.command]
			assert.is_function(closure, a.command .. " is registered with dispatch")
			local run
			for i = 1, 16 do
				local name, value = debug.getupvalue(closure, i)
				if name == nil then break end
				if name == "run" then run = value end
			end
			assert.is_function(run, a.command .. " is in M.ACTIONS but has no entry in RUN")
		end
		for _, c in ipairs(actions.COMMANDS) do
			assert.is_function(dispatch.commands[c.name:gsub("%s+", "_")], c.name .. " is registered with dispatch")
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
			got[#got + 1] = { video = row.video, audio = row.audio, alias = row.alias, name = row.name, pj = row.pj }
		end
		assert.same(LEDGER.inputs, got)
	end)
end)

-- driver.xml -------------------------------------------------------------------------

local XML = read("src/awol_ltv3500/driver.xml"):gsub("<!%-%-.-%-%->", "")
local RELEASE_XML = read("src/awol_ltv3500/driver.xml")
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
	xml_it("header (2.0: P1 to P5)", function()
		return field(XML, "name") ~= nil
	end, function()
		local h = LEDGER.header
		for _, tag in ipairs({ "name", "model", "manufacturer", "creator", "control", "driver" }) do
			assert.equal(h[tag], field(XML, tag), tag)
		end
		-- P4: a value Composer knows, so lower case, whatever the ledger says.
		local method = field(XML, "controlmethod")
		assert.equal(h.controlmethod, method)
		assert.equal(method:lower(), method, "<controlmethod> is lower case (P4)")
		assert.equal(1, #each(XML, "controlmethod"), "one <controlmethod>")
		for _, tag in ipairs(LEDGER.header_absent) do
			assert.is_nil(XML:find("<" .. tag .. "[%s>/]"), "<" .. tag .. "> is not declared (P5)")
		end
	end)

	xml_it("projector proxy on 5001 (F1)", function()
		return XML:find('proxybindingid="5001"', 1, true) ~= nil
	end, function()
		local attrs, kind = XML:match("<proxy%s([^>]*)>(.-)</proxy>")
		assert.equal(LEDGER.proxy.proxy, trim(kind))
		assert.equal(tostring(LEDGER.proxy.binding), attrs:match('proxybindingid="(%d+)"'))
		assert.equal(LEDGER.proxy.primary, attrs:match('primary="(%a+)"'))
		assert.equal(LEDGER.proxy.name, attrs:match('name="([^"]+)"'))
		assert.same({ LEDGER.proxy.image_source, LEDGER.proxy.small_image, LEDGER.proxy.large_image },
			{ attrs:match('image_source="([^"]*)"'), attrs:match('small_image="([^"]*)"'),
				attrs:match('large_image="([^"]*)"') })
		assert.is_nil(XML:find("<combo>", 1, true), "the scaffold's combo element is removed")
		assert.equal(LEDGER.header.minimum_os_version, field(XML, "minimum_os_version"))
		assert.equal(LEDGER.header.control, field(XML, "control"))
		assert.equal(LEDGER.header.composer_categories, field(section(XML, "composer_categories") or "", "category"))
	end)

	xml_it("icon pair (V55)", function()
		return XML:find("<small", 1, true) ~= nil
	end, function()
		-- The header's two elements and the proxy's two attributes name the same two files,
		-- written as FUND 19 writes them for a c4z; and the Q11 marker of the old "no icons"
		-- comment is gone. (The Navigator icons are F4's, below.)
		local h = LEDGER.header
		assert.equal(h.small, trim(each(XML, "small")[1]))
		assert.equal(h.large, trim(each(XML, "large")[1]))
		assert.equal(1, #each(XML, "small"), "one small")
		assert.equal(1, #each(XML, "large"), "one large")
		assert.equal(h.image_source, XML:match('<small%s+image_source="([^"]*)"'))
		assert.equal(h.image_source, XML:match('<large%s+image_source="([^"]*)"'))
		local attrs = XML:match("<proxy%s([^>]*)>")
		assert.equal(h.small, attrs:match('small_image="([^"]*)"'))
		assert.equal(h.large, attrs:match('large_image="([^"]*)"'))
		assert.is_nil(read("src/awol_ltv3500/driver.xml"):find("PENDING Q11", 1, true), "the Q11 marker is removed")
		-- Both files exist below the package's www folder (FUND 19_driver_icon_management/
		-- _1-DRIVERICONMANAGEMENT.md: the path is relative to it) and are PNG files. A driver.xml that
		-- names an icon the package lacks leaves every device created from it on Composer's default
		-- icon for good (icons-design I2), so a missing file fails here as well as in tools/build.sh.
		-- That the files are tracked by git, which build.sh packs, is the coordinator's `git add`.
		for _, path in ipairs({ h.small, h.large }) do
			local file = io.open("src/awol_ltv3500/www/" .. path, "rb")
			assert.truthy(file, "driver.xml names " .. path .. " but src/awol_ltv3500/www/ has no such file")
			assert.equal("\137PNG\r\n\026\n", file:read(8), path .. " is a PNG file")
			file:close()
		end
	end)

	-- The width and height of a PNG file, from its IHDR chunk (PNG specification, section 11.2.2:
	-- the first chunk, its width and height big-endian after the signature, the length and the
	-- type), or nil and the reason.
	local function png_size(path)
		local file = io.open(path, "rb")
		if not file then return nil, "no such file" end
		local head = file:read(24) or ""
		file:close()
		if #head < 24 or head:sub(1, 8) ~= "\137PNG\r\n\026\n" or head:sub(13, 16) ~= "IHDR" then
			return nil, "not a PNG file"
		end
		local function u32(at)
			local a, b, c, d = head:byte(at, at + 3)
			return ((a * 256 + b) * 256 + c) * 256 + d
		end
		return u32(17), u32(21)
	end

	xml_it("Navigator icons (F4, N1)", function()
		return section(XML, "capabilities") ~= nil
	end, function()
		-- One navigator_display_option, inside <capabilities>, on the proxy's binding; its
		-- display_icons hold the ledger's Icons in order, each controller://driver/<the package's
		-- own file name>/<a file under www/> whose width and height are the PNG's (research 12
		-- section 3.3; tools/build.sh refuses the same in the package, N4). No state group.
		local nav = LEDGER.navigator
		local caps = section(XML, "capabilities")
		local count = select(2, XML:gsub("<" .. nav.element .. "[%s>]", ""))
		assert.equal(1, count, "one " .. nav.element)
		local attrs, body = caps:match("<" .. nav.element .. "(%s[^>]*)>(.-)</" .. nav.element .. ">")
		assert.truthy(body, nav.element .. " is inside <capabilities>")
		assert.equal(tostring(nav.binding), attrs:match('proxybindingid="(%d+)"'))
		assert.equal(tostring(LEDGER.proxy.binding), attrs:match('proxybindingid="(%d+)"'), "the proxy's binding")
		local group = section(body, nav.group)
		assert.truthy(group, nav.group)
		assert.is_nil(group:find("<state", 1, true), "no state group")
		local got = {}
		for icon_attrs, address in group:gmatch("<Icon(%s[^>]*)>(.-)</Icon>") do
			got[#got + 1] = { width = tonumber(icon_attrs:match('width="(%d+)"')),
				height = tonumber(icon_attrs:match('height="(%d+)"')), address = trim(address) }
		end
		local want = {}
		for _, icon in ipairs(nav.icons) do
			want[#want + 1] = { width = icon.size, height = icon.size, address = nav.prefix .. icon.path }
		end
		assert.same(want, got)
		assert.equal("controller://driver/" .. LEDGER.header.file:gsub("%.c4z$", "") .. "/", nav.prefix)
		for _, icon in ipairs(nav.icons) do
			local path = "src/awol_ltv3500/www/" .. icon.path
			local width, height = png_size(path)
			assert.truthy(width, "driver.xml names " .. icon.path .. " but " .. path .. " is " .. tostring(height))
			assert.same({ icon.size, icon.size }, { width, height }, path .. " is " .. icon.size .. " px square")
		end
	end)

	xml_it("config without the native power delay (pending PTK2)", function()
		return section(XML, "config") ~= nil
	end, function()
		local config = section(XML, "config")
		for _, name in ipairs(LEDGER.config_absent) do
			assert.is_nil(config:find("<" .. name .. ">", 1, true), name .. " is not declared")
		end
	end)

	xml_it("connections", function()
		return section(XML, "connections") ~= nil
	end, function()
		-- Everything a connection freezes (v1 section 3.3 and the ledger's columns): id, type, name,
		-- classes, consumer, the proxybindingid attribute, the three audio/video/line flags, and for
		-- the network connection its ports in order with their five flags and no delimiter.
		local function flag(body, name)
			local value = field(body, name)
			assert.truthy(value == "True" or value == "False", name .. " is True or False, not " .. tostring(value))
			return value == "True"
		end
		local PORT_FLAGS = { "auto_connect", "monitor_connection", "keep_connection", "keep_alive",
			"suppress_connection_events" }
		local got, port_flags = {}, {}
		for attrs, body in section(XML, "connections"):gmatch("<connection([^>]*)>(.-)</connection>") do
			local entry = { id = tonumber(field(body, "id")), type = tonumber(field(body, "type")),
				name = field(body, "connectionname"), classes = {}, consumer = flag(body, "consumer"),
				binding = tonumber(attrs:match('proxybindingid="(%d+)"')), audiosource = flag(body, "audiosource"),
				videosource = flag(body, "videosource"), linelevel = flag(body, "linelevel") }
			for _, class in ipairs(each(section(body, "classes"), "class")) do
				entry.classes[#entry.classes + 1] = field(class, "classname")
				for port in class:gmatch("<port>(.-)</port>") do
					entry.ports = entry.ports or {}
					entry.ports[#entry.ports + 1] = tonumber(field(port, "number"))
					local flags = {}
					for _, name in ipairs(PORT_FLAGS) do flags[name] = flag(port, name) end
					port_flags[entry.id] = port_flags[entry.id] or {}
					table.insert(port_flags[entry.id], flags)
				end
			end
			assert.is_nil(body:find("<delimiter", 1, true), "connection " .. entry.id .. " declares no delimiter")
			got[#got + 1] = entry
		end
		local want = {}
		for _, c in ipairs(LEDGER.connections) do
			want[#want + 1] = { id = c.id, type = c.type, name = c.name, classes = c.classes, consumer = c.consumer,
				binding = c.binding, audiosource = c.audiosource, videosource = c.videosource,
				linelevel = c.linelevel, ports = c.ports }
			-- Each port of the connection carries the ledger's five flags.
			for i, flags in ipairs(port_flags[c.id] or {}) do
				assert.same(c.port_flags, flags, "port " .. tostring(c.ports[i]) .. " of " .. c.id .. ": flags")
			end
			assert.equal(c.ports and #c.ports or 0, #(port_flags[c.id] or {}), "ports of " .. c.id)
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

	xml_it("one audio frame, never a mix (section 3.12)", function()
		return section(XML, "capabilities") ~= nil
	end, function()
		-- The fallback frame is all False, the audio frame has_audio, the volume steps and the mute
		-- toggle True (the discrete mute False if K19 picks the toggle only); no level exists in
		-- either, and both declare the same audio counts, 4001 included, and 3003 the only audio
		-- input since beta 5 (#68).
		local caps = section(XML, "capabilities")
		local audio = field(caps, "has_audio") == "True"
		assert.equal("False", field(caps, "has_discrete_volume_control"))
		local expect = audio and "True" or "False"
		assert.equal(expect, field(caps, "has_up_down_volume_control"))
		assert.equal(expect, field(caps, "has_toggle_mute_control"))
		if not audio then assert.equal("False", field(caps, "has_discrete_mute_control")) end
		assert.equal("1", field(caps, "audio_consumer_count"))
		assert.equal("2", field(caps, "audio_provider_count"))
		-- AV A31: each count is the number of connections of its kind (type 5 video, 6 audio; consumer or not).
		local counted = { video_consumer_count = 0, video_provider_count = 0, audio_consumer_count = 0,
			audio_provider_count = 0 }
		for body in section(XML, "connections"):gmatch("<connection[^>]*>(.-)</connection>") do
			local kind = ({ ["5"] = "video", ["6"] = "audio" })[field(body, "type")]
			if kind then
				local name = kind .. (field(body, "consumer") == "True" and "_consumer_count" or "_provider_count")
				counted[name] = counted[name] + 1
			end
		end
		for name, n in pairs(counted) do
			assert.equal(tostring(n), field(caps, name), name .. " counts its connections")
		end
	end)

	it("config.lua mirrors what the XML freezes: AUDIO_FRAME and the delay maxima (sections 3.12, 6.4)", function()
		local config = require("projector.config")
		local caps = section(XML, "capabilities")
		local bodies = {}
		for _, body in ipairs(each(section(RELEASE_XML, "properties"), "property")) do bodies[field(body, "name")] = body end
		local absent = {}
		if config.AUDIO_FRAME == nil then
			absent[#absent + 1] = "AUDIO_FRAME"
		else
			assert.equal(field(caps, "has_audio") == "True", config.AUDIO_FRAME, "AUDIO_FRAME mirrors has_audio")
		end
		for constant, property in pairs({ REPORT_DELAY_MAX_S = "Power On Delay (s)",
			INPUT_DELAY_MAX_S = "Input Delay (s)" }) do
			if config[constant] == nil then
				absent[#absent + 1] = constant
			else
				assert.equal(tonumber(field(bodies[property], "maximum")), config[constant], constant)
			end
		end
		table.sort(absent)
		if #absent > 0 then
			pending("config.lua has no " .. table.concat(absent, ", ") .. " yet: the coordinator's wave-0 config.lua "
				.. "adds them at their defaults (section 6.4), and this case then holds them to the XML")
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
		-- The columns a ledger row carries: the XML says the same (V59: range and default).
		local bodies = {}
		for _, body in ipairs(each(section(RELEASE_XML, "properties"), "property")) do bodies[field(body, "name")] = body end
		for _, p in ipairs(LEDGER.properties) do
			local body = bodies[p.name]
			if p.items then assert.same(p.items, items(body), p.name .. ": items") end
			if p.min then assert.equal(tostring(p.min), field(body, "minimum"), p.name .. ": minimum") end
			if p.max then assert.equal(tostring(p.max), field(body, "maximum"), p.name .. ": maximum") end
			if p.default ~= nil then assert.equal(tostring(p.default), field(body, "default"), p.name .. ": default") end
			if p.tooltip then assert.equal(p.tooltip, field(body, "tooltip"), p.name .. ": tooltip") end
			if p.tooltip_h5 then assert.equal(p.tooltip_h5, field(body, "tooltip"), p.name .. ": tooltip") end
			if p.type == "RANGED_INTEGER" then
				assert.truthy(p.min and p.max and p.default ~= nil, p.name .. ": a ranged row has min, max and default")
				assert.is_true(p.min <= p.default and p.default <= p.max, p.name .. ": default inside the range")
			end
		end
		-- Rows 18 and 19 are marked PENDING PTK1 and PTK2 where they are declared (V59), and row 17
		-- PENDING K3 (V46: its tooltip tells what the driver does once the address flags are on). The
		-- comment is the one right before the row's <property>, and names the check as a whole token
		-- ("PENDING K3" is not "PENDING K3a").
		local raw = read("src/awol_ltv3500/driver.xml")
		for _, p in ipairs(LEDGER.properties) do
			local check = p.marker or (p.status and p.status:match("^pending (%u+%d)"))
			if check then
				local before = raw:match("(.-)<name>" .. p.name:gsub("%p", "%%%0") .. "</name>")
				local marker = before:match(".*(<!%-%-.-%-%->)%s*<property>%s*$")
				assert.truthy(marker and marker:find("PENDING " .. check .. "[^%w]"),
					p.name .. " is marked PENDING " .. check)
			end
		end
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

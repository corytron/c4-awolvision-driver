-- What Composer and programming see (docs/v1-design.md, sections 3.5 to 3.9,
-- 4.15 and 6.5): the read-only property rows, the five variables, the ten
-- events and the four conditionals. Rows and variables are written only when
-- their value changes; events fire only for real changes, and at start-up
-- only when the state differs from the persisted awol.seen (EC L12, L14).
-- The words come from projector/texts.lua.
--
-- Every C4 call goes through ctx.c4 and runs under pcall: a failed write is
-- logged and never breaks the state machine that asked for it.
--
--   surface.add_variables(c4, seen, by_code)  -- OnDriverInit: section 3.8 in order, seeded from awol.seen
--   local sf = surface.new({ c4 = C4, log = log, seen = <awol.seen>, by_code = inputs.by_code })
--   sf:row(name, text)  sf:var(name, value)  sf:event(id)  sf:binding_status(online)
--   sf:test_condition(name, params) -> bool
--   sf:power(new, old, { outside = bool })  sf:input(current, since)  sf:picture(state)
--   sf:attention(items)  sf:outcome(record) -> text  sf:status(s)  sf:counts()  sf:history()  sf:stop()
--   sf:timing(text)  sf:found(text)  sf:address_outcome(record) -> text  sf:address_history()
--
-- The outcome history (section 4.15): sf:outcome numbers each record (record.seq: 1, 2, ... per
-- runtime start, no gaps), keeps the last config.HISTORY_MAX of them, each with its Last Action
-- text (record.text), and logs one line per record in the fixed form
-- "Outcome #<seq> <cmd> <result> <reason>: <Last Action text>" (reason "-" when there is none;
-- warn for failed, info otherwise). sf:history() returns copies, oldest first: one Control4
-- command, one new record, is what makes AC1 countable.
--
-- The address records (address-follow section 12.5, v1 section 10.6; V46): sf:address_outcome writes what
-- the address module did and what the dealer did to the address (record.cmd = "address": adopted,
-- followed, undone, edit, forgotten). They are not command outcomes. They never take a number from
-- the outcome sequence, never count in sf:counts() (AC10), never enter the history of sf:history()
-- (AC1) and fire no event; they have a ring of their own, the last config.ADDRESS_HISTORY_MAX records
-- with their texts (sf:address_history(), copies, oldest first, numbered 1, 2, ... per runtime start),
-- and one log line each, "Address #<n> <what>: <Last Action text>", at warn: the default log threshold is
-- warn, and these records are the only trace of the driver changing (or refusing to change) the address by
-- itself while Debug Mode is off; they are rare. Both kinds write the one Last Action row. The caller's
-- record is not changed. The Use This Address row of section 10.6 is an action's record and goes through
-- sf:outcome like every other action.
--
-- sf:timing(text) is the Power-On Timing row and sf:found(text) the Found Projectors row, each written
-- only when its text changes, and left as it is for nil (rows.found answers nil until a search has run, and
-- the Find Projector action's text must stay). sf:status(s) writes texts.status(s) of the table rows.status
-- builds (the address states of section 10.6 are fields of it: find, following, changed_at).

local texts = require("projector.texts")

local M = {}

M.NETWORK_BINDING = 6001

-- Section 3.8, in the order AddVariable must always see them (API
-- 36_variable/_1-AddVariable.md: ids are handed out in order, programming
-- refers to ids).
M.VARIABLES = {
	{ name = "POWER_STATE", type = "STRING" },
	{ name = "IS_ON", type = "BOOL" },
	{ name = "CURRENT_INPUT", type = "STRING" },
	{ name = "PICTURE_BLANKED", type = "BOOL" },
	{ name = "ATTENTION", type = "STRING" },
}

-- Section 3.7: ids final.
M.EVENTS = {
	powered_on = 1, powered_off = 2, on_outside = 3, off_outside = 4, on_failed = 5, off_failed = 6,
	input_changed = 7, command_failed = 8, needs_attention = 9, attention_cleared = 10,
}

-- Section 3.9: names, types and LIST items final. A BOOL conditional's
-- TestCondition VALUE is its <true_text> or <false_text> (FUND
-- 10_conditionals/_8-XMLINABOOLEANTYPECONDITIONAL.md); driver.xml must carry
-- these texts (tests/fixtures/ledger.lua).
M.CONDITIONALS = {
	IS_ON = { type = "BOOL", var = "IS_ON", true_text = "True", false_text = "False" },
	POWER_STATE = { type = "LIST", var = "POWER_STATE",
		items = { "Off", "Waking", "Starting", "On", "Turning Off", "Not Answering", "Unknown" } },
	CURRENT_INPUT = { type = "LIST", var = "CURRENT_INPUT",
		items = { "HDMI 1", "HDMI 2", "HDMI 3", "AV In", "Android home or app" } },
	PICTURE_BLANKED = { type = "BOOL", var = "PICTURE_BLANKED", true_text = "True", false_text = "False" },
}

-- Who sent a record: a Control4 command unless the driver itself did.
local NOT_CONTROL4 = { power = true, seq = true, poll = true, driver = true, start = true }
-- The commands Command Failed covers (section 3.7, event 8): the ones v1 has
-- (no picture mode, no volume: the coordinator's decision (5) of 2026-12-02).
local OTHER_COMMANDS = { input = true, blank = true, key = true }
-- awol.seen.power -> what counts for the power events.
local SETTLED = { on = "on", off = "off", unreachable = "off" }

local function bool01(v)
	if v == true then
		return "1"
	elseif v == false then
		return "0"
	end
	return v
end

-- The variables' values seeded from awol.seen (section 3.11), so a start shows
-- no change (EC T9). by_code is inputs.by_code: without it CURRENT_INPUT
-- starts Unknown rather than guess the input table.
function M.seed(seen, by_code)
	seen = type(seen) == "table" and seen or {}
	local input = "Unknown"
	if seen.input ~= nil and type(by_code) == "function" then
		local ok, current = pcall(by_code, tostring(seen.input))
		if ok then
			input = texts.input_var(current)
		end
	end
	return {
		POWER_STATE = texts.power(seen.power),
		IS_ON = seen.power == "on" and "1" or "0",
		CURRENT_INPUT = input,
		PICTURE_BLANKED = tostring(seen.blank) == "11" and "1" or "0",
		ATTENTION = "",
	}
end

-- OnDriverInit (FUND 28_api_specific_info/_2-DRIVERINIT.md: variables there,
-- nothing else): every variable of section 3.8, read-only, in order. Returns
-- one { name, ok } per variable.
function M.add_variables(c4, seen, by_code)
	local values = M.seed(seen, by_code)
	local results = {}
	for _, v in ipairs(M.VARIABLES) do
		-- API 36_variable/_1-AddVariable.md: AddVariable(identifier, strValue, strVarType, bReadOnly, bHidden).
		local ok, added = pcall(c4.AddVariable, c4, v.name, values[v.name], v.type, true, false)
		results[#results + 1] = { name = v.name, ok = ok and added ~= false }
	end
	return results
end

local Surface = {}
Surface.__index = Surface

function M.new(ctx)
	ctx = ctx or {}
	local seen = type(ctx.seen) == "table" and ctx.seen or {}
	local self = setmetatable({
		c4 = ctx.c4,
		log = ctx.log or require("common.log"),
		texts = ctx.texts or texts,
		rows = {},
		vars = M.seed(seen, ctx.by_code),
		binding = nil,
		settled = SETTLED[seen.power],
		attention_keys = {},
		attention_any = false,
		tally = {},
		seq = 0,
		records = {},
		history_max = (ctx.config or require("projector.config")).HISTORY_MAX or 50,
		address_seq = 0,
		address_records = {},
		address_history_max = (ctx.config or require("projector.config")).ADDRESS_HISTORY_MAX or 10,
		stopped = false,
	}, Surface)
	local input = self.vars.CURRENT_INPUT
	self.last_input = input ~= "Unknown" and input or nil
	return self
end

function Surface:stop()
	self.stopped = true
end

local function call(self, method, ...)
	local c4 = self.c4
	local fn = c4 and c4[method]
	if type(fn) ~= "function" then
		self.log.error("C4:%s is not available", method)
		return false
	end
	local ok, err = pcall(fn, c4, ...)
	if not ok then
		self.log.error("C4:%s failed: %s", method, tostring(err))
	end
	return ok
end

-- A read-only row, written only when it changes (API 24_properties/_5-UpdateProperty.md).
function Surface:row(name, text)
	if self.stopped then
		return false
	end
	text = tostring(text == nil and "" or text)
	if self.rows[name] == text then
		return false
	end
	if call(self, "UpdateProperty", name, text) then
		self.rows[name] = text
		return true
	end
	return false
end

-- A variable, set only when it changes (API 36_variable/_7-SetVariable.md);
-- BOOL values as "1" and "0".
function Surface:var(name, value)
	if self.stopped then
		return false
	end
	value = tostring(bool01(value) == nil and "" or bool01(value))
	if self.vars[name] == value then
		return false
	end
	if call(self, "SetVariable", name, value) then
		self.vars[name] = value
		return true
	end
	return false
end

local EVENT_NAMES = {}
for name, id in pairs(M.EVENTS) do
	EVENT_NAMES[id] = name
end

-- API 7_event/_4-FireEventByID.md.
function Surface:event(id)
	if self.stopped then
		return false
	end
	id = tonumber(id)
	if id == nil or EVENT_NAMES[id] == nil then
		self.log.error("no event %s in this driver", tostring(id))
		return false
	end
	self.log.info("event %d (%s)", id, EVENT_NAMES[id])
	return call(self, "FireEventByID", id)
end

-- The network binding's indicator (API 32_serial_network_device/_17-SetBindingStatus.md), on change.
function Surface:binding_status(online)
	if self.stopped then
		return false
	end
	local status = online and "online" or "offline"
	if self.binding == status then
		return false
	end
	if call(self, "SetBindingStatus", M.NETWORK_BINDING, status) then
		self.binding = status
		return true
	end
	return false
end

-- TestCondition (FUND 10_conditionals/_4-USINGTHETESTCONDITIONFUNCTION.md):
-- a BOOL's VALUE is its true or false text (absent: "is it true"); a LIST's
-- VALUE is an item, with LOGIC EQUAL or NOT_EQUAL. The answer comes from the
-- same values as the variables (AV A67).
local TRUE_WORDS = { ["true"] = true, ["1"] = true, on = true, yes = true }
local FALSE_WORDS = { ["false"] = true, ["0"] = true, off = true, no = true }

local function param(params, key)
	if type(params) ~= "table" then
		return nil
	end
	local v = params[key]
	if v == nil then
		v = params[key:lower()]
	end
	return v ~= nil and tostring(v) or nil
end

function Surface:test_condition(name, params)
	local cond = M.CONDITIONALS[tostring(name)]
	if cond == nil then
		self.log.debug("TestCondition: no conditional %s", tostring(name))
		return false
	end
	local current = self.vars[cond.var]
	local logic = (param(params, "LOGIC") or "EQUAL"):upper()
	if logic ~= "EQUAL" and logic ~= "NOT_EQUAL" then
		self.log.debug("TestCondition %s: logic %s not supported", tostring(name), logic)
		return false
	end
	local value = param(params, "VALUE")
	local equal
	if cond.type == "BOOL" then
		local is = current == "1"
		local want = true
		if value ~= nil then
			local lower = value:lower()
			if value == cond.false_text or FALSE_WORDS[lower] then
				want = false
			elseif not (value == cond.true_text or TRUE_WORDS[lower]) then
				self.log.debug("TestCondition %s: value %s not understood", tostring(name), value)
				return false
			end
		end
		equal = is == want
	else
		equal = value ~= nil and current ~= nil and value:lower() == current:lower()
	end
	if logic == "NOT_EQUAL" then
		return not equal
	end
	return equal
end

-- Power (section 6.1's observed state): the Power State row, POWER_STATE,
-- IS_ON (1 in Starting and On), and events 1 to 4. Powered On fires when the
-- projector becomes ready after being off; Powered Off when silence is
-- confirmed after it was on; each with its "outside Control4" twin when
-- info.outside says no Control4 command was being carried out. A first state
-- with nothing persisted fires nothing; at start-up the persisted state is
-- what "before" means.
--
-- projector/power.lua's on_state(new, old, why) passes why.events, the ids
-- its own machine finds due at this change: when info carries them, exactly
-- those fire, so the two never disagree.
function Surface:power(new, _, info)
	if self.stopped then
		return
	end
	new = tostring(new or "UNKNOWN")
	local word = self.texts.power(new)
	self:row("Power State", word)
	self:var("POWER_STATE", word)
	self:var("IS_ON", (new == "ON" or new == "BOOTING") and "1" or "0")
	info = type(info) == "table" and info or {}
	local outside = info.outside == true
	if type(info.events) == "table" then
		for _, id in ipairs(info.events) do
			self:event(id)
		end
		self.settled = (new == "ON" and "on") or (new == "OFF" and "off") or self.settled
		return
	end
	if new == "ON" then
		if self.settled == "off" then
			self:event(M.EVENTS.powered_on)
			if outside then
				self:event(M.EVENTS.on_outside)
			end
		end
		self.settled = "on"
	elseif new == "OFF" then
		if self.settled == "on" then
			self:event(M.EVENTS.powered_off)
			if outside then
				self:event(M.EVENTS.off_outside)
			end
		end
		self.settled = "off"
	elseif new == "UNREACHABLE" and self.settled == nil then
		self.settled = "off"
	end
end

-- The current input (inputs:current()): the Current Input row, CURRENT_INPUT,
-- and Input Changed when a read shows another input than the last one shown
-- (Android and other sources included; never for "not read").
function Surface:input(current, since)
	if self.stopped then
		return
	end
	local value = self.texts.input_var(current)
	self:row("Current Input", self.texts.input(current, since))
	self:var("CURRENT_INPUT", value)
	if value == "Unknown" then
		return
	end
	if self.last_input ~= nil and self.last_input ~= value then
		self:event(M.EVENTS.input_changed)
	end
	self.last_input = value
end

-- picture:state(): the Picture row and PICTURE_BLANKED.
function Surface:picture(state)
	if self.stopped then
		return
	end
	self:row("Picture", self.texts.picture(state))
	self:var("PICTURE_BLANKED", type(state) == "table" and state.blanked == true)
end

-- The Attention items (section 10.3): the row, ATTENTION (empty when none),
-- Needs Attention when an item was added, Attention Cleared when none is left.
function Surface:attention(items)
	if self.stopped then
		return
	end
	items = type(items) == "table" and items or {}
	local keys, added = {}, false
	for _, item in ipairs(items) do
		local key = type(item) == "table" and item.key or item
		if key ~= nil then
			keys[key] = true
			if not self.attention_keys[key] then
				added = true
			end
		end
	end
	local any = next(keys) ~= nil
	local text = self.texts.attention(items)
	self:row("Attention", text)
	self:var("ATTENTION", any and text or "")
	if added then
		self:event(M.EVENTS.needs_attention)
	elseif self.attention_any and not any then
		self:event(M.EVENTS.attention_cleared)
	end
	self.attention_keys, self.attention_any = keys, any
end

local function fault(record)
	return record.result == "failed" or (record.result == "refused" and texts.FAULTS[record.reason] == true)
end

-- One outcome record (section 4.15): Last Action, the log with a running
-- count of everything not landed or accepted (AC10), and events 5, 6 and 8.
local function copy(v, depth)
	if type(v) ~= "table" or (depth or 0) > 6 then
		return v
	end
	local out = {}
	for k, x in pairs(v) do
		out[k] = copy(x, (depth or 0) + 1)
	end
	return out
end

-- One outcome record (section 4.15): its number, the history, one log line,
-- Last Action, a running count (AC10), and events 5, 6 and 8.
function Surface:outcome(record)
	if self.stopped or type(record) ~= "table" then
		return nil
	end
	self.seq = self.seq + 1
	record.seq = self.seq
	local text = self.texts.last_action(record)
	if record.reason ~= nil and self.texts.REASONS and self.texts.REASONS[record.reason] == nil then
		self.log.warn("Last Action: no phrase for the reason key %s (the generic one is shown)", tostring(record.reason))
	end
	local kept = copy(record)
	kept.text = text
	self.records[#self.records + 1] = kept
	while #self.records > self.history_max do
		table.remove(self.records, 1)
	end
	self:row("Last Action", text)
	local result = tostring(record.result or "done")
	self.tally[result] = (self.tally[result] or 0) + 1
	self.log[result == "failed" and "warn" or "info"]("Outcome #%d %s %s %s: %s", self.seq, tostring(record.cmd),
		result, tostring(record.reason or "-"), text)
	if record.event ~= nil then
		-- projector/power.lua names the event of an On or an Off (5 or 6) itself
		self:event(record.event)
	elseif record.from ~= "outside" and fault(record) then
		if record.cmd == "on" then
			self:event(M.EVENTS.on_failed)
		elseif record.cmd == "off" then
			self:event(M.EVENTS.off_failed)
		elseif OTHER_COMMANDS[record.cmd] and not NOT_CONTROL4[record.from or ""] then
			self:event(M.EVENTS.command_failed)
		end
	end
	return text
end

-- The last HISTORY_MAX records, copies, oldest first (section 4.15).
function Surface:history()
	local out = {}
	for i, r in ipairs(self.records) do
		out[i] = copy(r)
	end
	return out
end

-- texts.status(s) on the Status row (s is rows.status's table, section 10.1 and 10.6).
function Surface:status(s)
	return self:row("Status", self.texts.status(s))
end

-- The Power-On Timing row (power-timing section 10.3, texts_timing.lua's words), on change; nil leaves it as
-- it is (Surface:row would turn nil into an empty row).
function Surface:timing(text)
	if text == nil then
		return false
	end
	return self:row("Power-On Timing", text)
end

-- The Found Projectors row (section 10.4), on change; nil leaves it as it is, so that the caller can pass what
-- rows.found answered ("nothing to say") and never erase the text of a Find Projector click.
function Surface:found(text)
	if text == nil then
		return false
	end
	return self:row("Found Projectors", text)
end

-- One address record (section 10.6): Last Action and one log line, a ring of its own, no event, no
-- count. Returns the Last Action text (nil for a stopped surface or a record that is not a table).
function Surface:address_outcome(record)
	if self.stopped or type(record) ~= "table" then
		return nil
	end
	self.address_seq = self.address_seq + 1
	local text = self.texts.last_action(record)
	local kept = copy(record)
	kept.seq, kept.text = self.address_seq, text
	self.address_records[#self.address_records + 1] = kept
	while #self.address_records > self.address_history_max do
		table.remove(self.address_records, 1)
	end
	self:row("Last Action", text)
	self.log.warn("Address #%d %s: %s", self.address_seq, tostring(record.what), text)
	return text
end

-- The last ADDRESS_HISTORY_MAX address records, copies, oldest first.
function Surface:address_history()
	local out = {}
	for i, r in ipairs(self.address_records) do
		out[i] = copy(r)
	end
	return out
end

-- How many outcomes of each result since start.
function Surface:counts()
	local out = {}
	for k, v in pairs(self.tally) do
		out[k] = v
	end
	return out
end

return M

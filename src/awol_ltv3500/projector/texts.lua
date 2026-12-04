-- Every word the driver shows in Composer (docs/v1-design.md, sections 10 and 10.6):
-- Status, Last Action, Attention, the other read-only rows, and the values of
-- the variables and conditionals, so the same words are used everywhere (AV
-- A67). tests/spec/texts_spec.lua compares them exactly.
--
-- The texts are spread over small files, none above the next (V61, V66):
--   texts_reasons.lua  the phrase of every reason key, and the formatting helpers (hhmm, seconds, short_mac ...)
--   texts_timing.lua   the Power-On Timing row, the Status suffix of a held ON, two Last Action details
--   texts_records.lua  the Last Action builders of the commands (cut out of this file as a pure move)
--   texts_address.lua  Status of a device with no address, the address records, Found Projectors, the
--                      Attention templates of finding and following
--   texts_audio.lua    the Last Action texts of volume and mute (dormant until the audio frame ships)
--   texts.lua          (this file) FIELDS and the rendering of templates, Status, Attention, the other rows,
--                      and the one public surface the rest of the driver calls
--
-- Pure: no C4 call, no state between calls. Times are the controller's local
-- hh:mm of an epoch in seconds (common/num.lua refuses an absurd one).
--
-- Every text says what happened and what to do. A MAC is shown whole only on
-- the MAC Address row (the project file keeps it as the backup of the learned
-- MAC, section 3.11, EC L15) and on Found Projectors (copied by the dealer);
-- everywhere else as its last two octets. No password or digest is read from
-- any record. The driver speaks the PJLink protocol; no text claims compliance.
--
-- What `texts.status(s)` reads (the first case that applies; every field optional):
--   wrong_proxy (2.0: the proxy this device has when it is not the one this package drives, L3),
--   os_old, min_os, address, held, other_line, power (section 6.1 state), elapsed_ms, since (epoch), input (an
--   input row | "android" | "other" | nil), pjlink (PJLink health state), wake_failed_at, wake_again,
--   report_at (epoch: Control4 will be told the projector is on then; adds "; Control4 told it is on at hh:mm:ss"
--   to Starting and On), find (a device with no address: texts_address's find_status table, its `kind` and
--   fields), following (the address a follow is moving to), changed_at (epoch: the dealer changed the address
--   and the follower waits; adds a clause to Not Answering).

local num = require("common.num")
local words = require("projector.texts_reasons")
local timing = require("projector.texts_timing")
local records = require("projector.texts_records")
local addr = require("projector.texts_address")
local audio = require("projector.texts_audio")

local M = {}

M.MIN_OS = "3.3.0"
local SEP = words.SEP

-- The outcome record's reasons (section 4.15) as the phrase a Last Action line
-- ends with, the refusals that are faults, and the phrase for a key no module
-- emits: projector/texts_reasons.lua.
M.REASONS = words.REASONS
M.FAULTS = words.FAULTS
M.GENERIC = words.GENERIC

-- The power state (section 6.1) as the Composer word (section 3.5): the row,
-- POWER_STATE and the conditional's LIST item. awol.seen's words map too.
M.POWER = {
	UNKNOWN = "Unknown", OFF = "Off", WAKING = "Waking", BOOTING = "Starting", ON = "On",
	SHUTTING_DOWN = "Turning Off", UNREACHABLE = "Not Answering",
}
local SEEN_POWER = { on = "ON", off = "OFF", unreachable = "UNREACHABLE" }

M.KEY_NAMES = records.KEY_NAMES

-- Helpers (texts_reasons.lua) ---------------------------------------------------------------------

M.hhmm = words.hhmm
M.hhmmss = words.hhmmss
M.short_mac = words.short_mac
M.seconds = words.seconds
M.firmware = words.firmware
local elapsed, paren = words.elapsed, words.paren

-- The Power-On Timing row and the Status suffix (texts_timing.lua).
M.TIMING_NONE = timing.none
M.timing_row = timing.timing_row
M.told_suffix = timing.told_suffix

-- Finding and following the address (texts_address.lua).
M.find_status = addr.find_status
M.following = addr.following
M.pending_suffix = addr.pending_suffix
M.address_row = addr.address_row
M.udp_text = addr.udp_text

-- Words for the variables, conditionals and rows -------------------------------

function M.power(state)
	state = tostring(state or "UNKNOWN")
	return M.POWER[state] or M.POWER[SEEN_POWER[state:lower()] or ""] or "Unknown"
end

local function input_word(current, android, other)
	if type(current) == "table" then
		return current.name or current.var or tostring(current.video or "?")
	end
	return (current == "android" and android) or (current == "other" and other) or nil
end

-- CURRENT_INPUT (section 3.8): an input row, "android", "other" or nil. The
-- Android screen is "Android home or app" and an input not read "Unknown",
-- in the row and the variable alike (the coordinator's decisions (1) and (2)
-- of 2026-12-02, which the contract is corrected to).
function M.input_var(current)
	if type(current) == "table" then
		return current.var or current.name or "Unknown"
	end
	return input_word(current, "Android home or app", "Other") or "Unknown"
end

-- The Current Input row (section 10.4).
function M.input(current, since)
	local text = input_word(current, "Android home or app", "Other source")
	if text == nil then
		return "Unknown"
	end
	return text .. (num.timestamp(since) and (" (since " .. M.hhmm(since) .. ")") or "")
end

-- Status (section 10.1 and 10.6), the first case that applies (fields above).
local DEGRADED = {
	busy = " (PJLink busy)", resting = " (PJLink busy)", off = " (PJLink switched off)",
	auth_required = " (PJLink password needed)", auth_rejected = " (PJLink password needed)",
}

function M.status(s)
	s = type(s) == "table" and s or {}
	local address, power = s.address, s.power or "UNKNOWN"
	-- while Control4's ON is held back (the Power On Delay): when it will be told, as a clock time
	local told = timing.told_suffix(s.report_at)
	told = told and ("; " .. told) or ""
	if s.wrong_proxy then
		-- 2.0 (docs/projector-driver-design.md L3): the proxy guard; Attention says why and the way back
		local proxy = type(s.wrong_proxy) == "string" and s.wrong_proxy or "another"
		return "Stopped: this package does not drive a device with the " .. proxy .. " proxy; nothing is sent (see "
			.. "Attention)"
	elseif s.os_old then
		return "Needs controller OS " .. (s.min_os or M.MIN_OS) .. " or later"
	elseif address == nil or address == "" then
		return addr.find_status(s.find)
	elseif s.following then
		return addr.following(type(s.following) == "string" and s.following or nil)
	elseif s.held then
		return address .. " answers as another device: no command is sent (reads continue)"
	elseif s.other_line then
		return "Another AWOL projector line answers at " .. address .. ": this driver controls the LTV series"
	elseif power == "WAKING" then
		return "Waking the projector (" .. elapsed(s.elapsed_ms) .. ")"
	elseif power == "BOOTING" then
		return "Projector starting (" .. elapsed(s.elapsed_ms) .. ")" .. told
	elseif power == "ON" then
		return "On, " .. (input_word(s.input, "Android home or app", "other source") or "input not read")
			.. (DEGRADED[s.pjlink or ""] or "") .. told
	elseif power == "SHUTTING_DOWN" then
		return s.wake_again and "Turning off; will wake again" or ("Turning off (" .. elapsed(s.elapsed_ms) .. ")")
	elseif power == "OFF" then
		-- after a failed wake too: the failure is in Last Action and Attention (section 10.1)
		return "Off since " .. M.hhmm(s.since)
	elseif power == "UNREACHABLE" then
		return "Not answering as a projector at " .. address .. " since " .. M.hhmm(s.since)
			.. (s.changed_at ~= nil and addr.pending_suffix(s.changed_at) or "")
	end
	return "Reading the projector at " .. address .. "…"
end

-- Last Action (sections 10.2 and 10.6): "hh:mm <what>: <outcome>[ in <n> s][ (<detail>)]" ----
-- The builders are texts_records.lua's. These records are texts of their own files: an address record
-- (cmd "address"), the click of Use This Address, volume and mute (audio frame only) and the refusal of a volume
-- level ("steps only").

local function plug(r, d)
	local cmd = r.cmd
	if cmd == "address" then
		return addr.record_text(r, d)
	elseif cmd == "action" and r.what == "Use This Address" then
		return addr.use_text(r, d)
	elseif cmd == "volume" then
		return audio.volume_text(r, d)
	elseif cmd == "mute" then
		return audio.mute_text(r, d)
	elseif cmd == "unsupported" and r.reason == "steps_only" then
		return audio.level_text(r)
	end
	return nil
end

-- record = { cmd, what, result, reason, detail, ms, at, from } (section 4.15).
function M.last_action(record)
	return records.last_action(record, plug)
end

-- Attention (sections 10.3 and 10.6): one item per line, joined; "None" when empty ------

local ATTENTION = {
	pjlink_off = "PJLink is switched off on the projector: switch it on in Settings ▸ General ▸ PJLink "
		.. "(laser blank, Home and every read-back need it)",
	password_needed = "The projector asks for a PJLink password: enter it in PJLink Password",
	password_refused = "The PJLink password was refused: correct PJLink Password, or clear the password in "
		.. "the projector's PJLink menu",
	pjlink_held = "The projector's PJLink port is held by another system (AWOL's driver, Home Assistant or a "
		.. "scanner?); commands use its second port meanwhile",
	hung = "The projector's software is not responding; AWOL's manual says to unplug it for a minute",
	another_device = "Another device answers at {address} (MAC {seen}, not {stored}): if the projector was "
		.. "replaced, Use This Projector; else correct the address",
	settings_reset = "The projector's settings look reset{firmware}: switch PJLink on, set its PJLink remote IP "
		.. "to {controller}, check Wake-on-LAN, Default Source and CEC",
	wake_failed = "Wake-on-LAN got no answer: check Settings ▸ Network ▸ WOL, the projector's power and its cable",
	no_mac = "Switch the projector on once with its remote so the driver learns its MAC, or type its wired MAC "
		.. "in MAC Address Override",
	other_segment = "The projector is on another network segment: Wake-on-LAN cannot reach it unless the router "
		.. "relays it",
	wifi = "The projector seems to be on Wi-Fi: Wake-on-LAN is not confirmed there; use its wired network",
	notifications = "Instant updates off: set the projector's PJLink remote IP to {controller}",
	controller_moved = "This controller is now {controller}: set the projector's PJLink remote IP to it",
}
-- the items of finding and following (texts_address.lua): `moved` rewritten, `udp_taken` changed, five new
for key, template in pairs(addr.ATTENTION) do
	ATTENTION[key] = template
end
M.ATTENTION_KEYS = {}
for key in pairs(ATTENTION) do
	M.ATTENTION_KEYS[key] = true
end

-- The placeholders of the items above, from the item's fields. A placeholder with no field here renders "?"
-- (M.render), so the refresh of the Attention row never fails; the spec walks every template to prove each
-- of its placeholders has one.
local function text_or(v, none)
	if type(v) == "number" or (type(v) == "string" and v:match("%S")) then return tostring(v) end
	return none
end

local FIELDS = {
	address = function(i) return words.address(i.address, "the address") end,
	controller = function(i) return tostring(i.controller or "this controller") end,
	seen = function(i) return M.short_mac(i.seen) end,
	stored = function(i) return M.short_mac(i.stored) end,
	firmware = function(i)
		if i.old and i.new and i.old ~= i.new then
			return " (firmware " .. M.firmware(i.old) .. " → " .. M.firmware(i.new) .. ")"
		end
		return (i.new or i.old) and (" (firmware " .. M.firmware(i.new or i.old) .. ")") or ""
	end,
	-- the bound address a candidate was announced instead of
	was = function(i) return words.address(i.was, "the bound address") end,
	-- why a candidate is held back: a key (address_switched_off, pending, outside ...) for a clause of
	-- texts_address.WHY, itself a template over the fields below; or the clause already worded, which is kept
	why = function(i)
		if type(i.why) == "string" and i.why:find("[^%l%d_]") then
			return i.why
		end
		return M.render(addr.why_template(i.why), i)
	end,
	-- a count, as a whole number
	n = function(i)
		local n = num.finite(i.n)
		return n and tostring(math.floor(n)) or "?"
	end,
	-- a clock time: an epoch becomes hh:mm, a text is kept
	time = function(i)
		if type(i.time) == "string" and i.time ~= "" then
			return i.time
		end
		return num.timestamp(i.time) and M.hhmm(i.time) or "?"
	end,
	-- the address the dealer typed
	typed = function(i) return words.address(i.typed, "another address") end,
	-- 2.0 (also_controlled, udp_family, wrong_proxy): another device of the family in texts_address.family_device's
	-- words, from its id (`device`) and its file (`package`): beta 2's E3 names a 1.0 device "the 1.0 device 1201
	-- (awol_projector)"; its room as " in <room>", nothing when none is known; this device's proxy and the package to
	-- go back to (wrong_proxy names this package by its identity in its own words, never by the file it runs as)
	device = function(i) return addr.family_device(i.device, i.package) end,
	in_room = function(i)
		local room = text_or(i.room, nil)
		return room and (" in " .. room) or ""
	end,
	proxy = function(i) return text_or(i.proxy, "another") end,
	way_back = function(i) return text_or(i.way_back, "the package it was created with") end,
}
M.FIELDS = FIELDS

local function field_text(name, item)
	local fn = FIELDS[name]
	if fn == nil then
		return "?"
	end
	local ok, text = pcall(fn, item)
	return ok and tostring(text) or "?"
end

-- A template with its {placeholders} filled from `item`; one with no field (or a field that raises) is "?".
function M.render(template, item)
	item = type(item) == "table" and item or {}
	return (tostring(template):gsub("{([%w_]+)}", function(name)
		return field_text(name, item)
	end))
end

-- Every template of this file and texts_address.lua that carries a {placeholder}, for the spec that walks them.
function M.templates()
	local out = {}
	for key, template in pairs(ATTENTION) do
		out["attention." .. key] = template
	end
	for key, template in pairs(addr.WHY) do
		out["why." .. key] = template
	end
	return out
end

-- One item, { key = <above>, <its fields> } or the key alone.
function M.attention_item(item)
	item = type(item) == "string" and { key = item } or item
	if type(item) ~= "table" or item.key == nil then
		return nil
	end
	local template = ATTENTION[item.key]
	if template == nil then
		return "Something needs attention that this driver does not describe: see the Lua log"
	end
	return M.render(template, item)
end

function M.attention(items)
	local lines, seen = {}, {}
	for _, item in ipairs(type(items) == "table" and items or {}) do
		local line = M.attention_item(item)
		if line and not seen[line] then
			seen[line] = true
			lines[#lines + 1] = line
		end
	end
	return #lines == 0 and "None" or table.concat(lines, SEP)
end

-- The other rows (sections 10.4 and 10.6) ---------------------------------------------------

local PORT_WORDS = {
	unknown = "not tried yet", ok = "answering", off = "switched off", auth_required = "password needed",
	auth_rejected = "password refused", not_pjlink = "answers, but not as PJLink", refused = "refused",
	silent = "not answering", mute = "not responding",
}

-- health = { pjlink = transport:health("pjlink"), k01 = transport:health("k01"),
--            udp = listener:status() | nil, devices = hub:info().devices | nil, now = ms, epoch = s }
function M.ports(health)
	health = type(health) == "table" and health or {}
	local now, epoch = num.finite(health.now), num.finite(health.epoch)
	local pj, k, udp = health.pjlink or {}, health.k01 or {}, health.udp
	local pj_text = PORT_WORDS[pj.state or "unknown"] or tostring(pj.state)
	if pj.state == "busy" or pj.state == "resting" then
		local since = num.finite(pj.since)
		pj_text = "busy (another system" .. ((now and since) and (", " .. elapsed(now - since)) or "") .. ")"
	end
	local at
	if type(udp) == "table" then
		local last = type(udp.last) == "table" and udp.last or {}
		at = num.finite(last.epoch)
		if at == nil and num.finite(last.at) and now and epoch then
			at = epoch - (now - last.at) / 1000
		end
	end
	return "PJLink: " .. pj_text .. SEP .. "4660: " .. (PORT_WORDS[k.state or "unknown"] or tostring(k.state))
		.. SEP .. "UDP 4352: " .. addr.udp_text(udp, health.devices, at)
end

-- picture:state() = { blanked, how = "set" | "stored", at, last_known }. `last_known` is true while the laser state
-- is the one known before a 2x code (an audio mute) said nothing of it (V52, av-compliance 5.5): the row says so.
function M.picture(state)
	if type(state) ~= "table" or state.blanked == nil then
		return "Not read"
	end
	local last = state.last_known == true and "last known" or nil
	if state.blanked and state.how == "set" then
		return "Blanked by Control4 at " .. M.hhmm(state.at) .. paren(last)
	elseif state.blanked then
		return "Stored by the projector as blanked; not set by this driver" .. paren(last)
	end
	local set = (state.how == "set" and num.timestamp(state.at)) and ("set " .. M.hhmm(state.at)) or nil
	return "Shown" .. paren(set and last and (set .. "; " .. last) or set or last)
end

-- The Projector row from the identity strings { model, sver, name } (identity:info()).
function M.projector(t)
	t = type(t) == "table" and t or {}
	local parts = {}
	for _, part in ipairs({ { "", t.model }, { "firmware ", t.sver and M.firmware(t.sver) }, { "name ", t.name } }) do
		if part[2] and part[2] ~= "" then
			parts[#parts + 1] = part[1] .. part[2]
		end
	end
	return #parts == 0 and "Not read yet" or table.concat(parts, ", ")
end

-- The MAC Address row from identity:info() = { mac, how, at, stored, arp, reported, verdict }.
local HOW = {
	arp = "learned %s from the controller's ARP table", ackn = "learned %s from the projector's own report",
	k01 = "learned %s from the projector", accepted = "accepted %s with Use This Projector",
}
function M.mac(m)
	m = type(m) == "table" and m or {}
	if m.verdict == "mismatch" then
		return "stored " .. M.short_mac(m.stored or m.mac) .. SEP .. "ARP " .. (m.arp and M.short_mac(m.arp) or "none")
			.. SEP .. "projector reports " .. (m.reported and M.short_mac(m.reported) or "nothing")
	elseif not m.mac then
		return "Not known yet"
	elseif m.how == "override" then
		return tostring(m.mac) .. " (typed in MAC Address Override)"
	elseif m.how == "project" then
		return tostring(m.mac) .. " (from the saved project)"
	end
	return tostring(m.mac) .. paren(HOW[m.how] and string.format(HOW[m.how], num.date("%Y-%m-%d", m.at)))
end

-- Found Projectors: { { address | ip, mac, class, model, claimed_by, this = bool }, ... } with the finder's classes
-- (texts_address.lua), `more` further answers the list dropped.
function M.found(list, window_ms, more)
	return addr.found(list, window_ms, more)
end

-- Inputs: { { name = "HDMI 1", bound = "AV Receiver" | nil }, ... }
function M.inputs(list)
	local parts = {}
	for _, item in ipairs(type(list) == "table" and list or {}) do
		local bound = (item.bound ~= nil and item.bound ~= "") and tostring(item.bound) or "nothing bound"
		parts[#parts + 1] = tostring(item.name) .. ": " .. bound
	end
	return table.concat(parts, SEP)
end

function M.driver_version(version, os_ok, min_os)
	version = tostring(version or "")
	if os_ok == false then
		return version .. ": needs controller OS " .. (min_os or M.MIN_OS) .. " or later"
	end
	return version
end

return M

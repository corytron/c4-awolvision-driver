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
-- Beta 3 (G3, docs/projector-driver-design.md §11, #55): every read-only row fits Composer's field, WIDTH characters
-- and FIELD units wide (texts_reasons.lua says how both were measured), with each variable part at its longest;
-- tests/spec/row_width_spec.lua renders them all through M.raw, the functions without the last-resort cut
-- (texts_reasons.fit) the public ones apply, and a free-form name (a device's, a room's, a model) is cut by
-- texts_reasons.name, shorter in capitals. The rows of several items fit in their own ways: Found Projectors and
-- several Attention items (their titles, texts_reasons.join_fit) keep as many as fit and count the rest ("+2 more");
-- Inputs lists the inputs with a device first, then the free ones, and cuts the devices' names with "…" to share the
-- field; Power-On Timing keeps its stages by rank (the first answer, ready, the input, "told") and leaves out those
-- that do not fit, with no count; Control Ports keeps its three ports, each in a short word. The meaning of each
-- short text, and the advice the longer texts of 1.0 and beta 2 carried, is in the
-- manual's tables; Attention's every line goes to the log (attention_log), each Last Action line goes there with its
-- reason key (surface.lua).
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
--   report_at (epoch: Control4 will be told the projector is on then; adds "; Control4 told hh:mm:ss" to Starting
--   and On), find (a device with no address: texts_address's find_status table, its `kind` and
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
-- G3 (docs/projector-driver-design.md §11): the width every row text keeps (texts_reasons.lua says how it was
-- measured), and the helpers that keep it.
M.WIDTH = words.WIDTH
M.FIELD = words.FIELD
M.PHRASE_MAX = words.PHRASE_MAX
M.len = words.len
M.width = words.width
M.fits = words.fits
M.clip = words.clip
M.fit = words.fit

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
local elapsed, paren, clip, name_of = words.elapsed, words.paren, words.clip, words.name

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
		return name_of(current.name or current.var or tostring(current.video or "?"), 19)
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
	busy = " (PJLink busy)", resting = " (PJLink busy)", off = " (PJLink off)",
	auth_required = " (PJLink password)", auth_rejected = " (PJLink password)",
}

function M.status(s)
	s = type(s) == "table" and s or {}
	local address, power = s.address, s.power or "UNKNOWN"
	local shown = address ~= nil and clip(words.address(address, ""), 15) or nil
	-- while Control4's ON is held back (the Power On Delay): when it will be told, as a clock time
	local told = timing.told_suffix(s.report_at)
	told = told and ("; " .. told) or ""
	if s.wrong_proxy then
		-- 2.0 (docs/projector-driver-design.md L3): the proxy guard; Attention says why and the way back
		local proxy = type(s.wrong_proxy) == "string" and name_of(s.wrong_proxy, 12) or "another"
		return "Stopped: wrong proxy (" .. proxy .. "); nothing sent (see Attention)"
	elseif s.os_old then
		return "Needs controller OS " .. clip(s.min_os or M.MIN_OS, 12) .. " or later"
	elseif address == nil or address == "" then
		return addr.find_status(s.find)
	elseif s.following then
		return addr.following(type(s.following) == "string" and s.following or nil)
	elseif s.held then
		return shown .. " is another device: no command sent (reads go on)"
	elseif s.other_line then
		return "Another AWOL line at " .. shown .. ": this driver is for the LTV"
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
		return "Not answering at " .. shown .. " since " .. M.hhmm(s.since)
			.. (s.changed_at ~= nil and addr.pending_suffix(s.changed_at) or "")
	end
	return "Reading the projector at " .. shown .. "…"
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

-- Attention (sections 10.3 and 10.6): one item says what, why and what to do in one line; several are named by their
-- titles, as many as fit, then "+N more"; "None" when empty. Every item's line goes to the log (attention_log). ------

local ATTENTION = {
	pjlink_off = "PJLink off: switch it on in Settings ▸ General ▸ PJLink",
	password_needed = "PJLink asks for a password: enter it in PJLink Password",
	password_refused = "PJLink password refused: correct PJLink Password",
	pjlink_held = "PJLink held by another client: stop it; 4660 used meanwhile",
	hung = "The projector's software hangs: unplug it for a minute",
	-- {address} is the bound address, where Use This Projector takes the MAC: right only when the projector was
	-- replaced (the beta 3 review); otherwise the address is corrected, which the manual says
	another_device = "{address} is another device: replaced? Use This Projector",
	settings_reset = "Settings look reset{firmware}: redo the projector's setup",
	wake_failed = "Wake-on-LAN got no answer: check its WOL setting, power, cable",
	no_mac = "MAC unknown: switch it on by remote, or fill MAC Address Override",
	other_segment = "Projector on another subnet: Wake-on-LAN needs a router relay",
	wifi = "Projector seems on Wi-Fi: use its wired network for Wake-on-LAN",
	notifications = "Instant updates off: set its PJLink remote IP to {controller}",
	controller_moved = "Controller is now {controller}: set PJLink remote IP to it",
}
-- the items of finding and following (texts_address.lua): `moved` rewritten, `udp_taken` changed, five new
for key, template in pairs(addr.ATTENTION) do
	ATTENTION[key] = template
end
M.ATTENTION_KEYS = {}
for key in pairs(ATTENTION) do
	M.ATTENTION_KEYS[key] = true
end

-- The title of each item, for a row that holds several (the manual's Attention table lists them with their lines).
M.TITLES = {
	pjlink_off = "PJLink off", password_needed = "Password needed", password_refused = "Password refused",
	pjlink_held = "PJLink held", hung = "Projector hung", another_device = "Another device",
	settings_reset = "Settings reset", wake_failed = "Wake-on-LAN failed", no_mac = "MAC unknown",
	other_segment = "Other subnet", wifi = "On Wi-Fi", notifications = "Updates off",
	controller_moved = "Controller moved", moved = "Projector moved", several_found = "Several found",
	flapping = "Address flapping", follow_failed = "Not followed", other_unit = "Another LTV",
	wifi_offer = "Other interface", udp_taken = "UDP 4352 held", udp_family = "UDP 4352 held",
	also_controlled = "Two devices", wrong_proxy = "Wrong proxy",
}
local UNKNOWN_ITEM, UNKNOWN_TITLE = "Unknown attention item: see the Lua log", "Unknown item"

-- The placeholders of the items above, from the item's fields. A placeholder with no field here renders "?"
-- (M.render), so the refresh of the Attention row never fails; the spec walks every template to prove each
-- of its placeholders has one. Each field has a longest form (row_width_spec renders every template with it).
local function text_or(v, none)
	if type(v) == "number" or (type(v) == "string" and v:match("%S")) then return tostring(v) end
	return none
end

local FIELDS = {
	address = function(i) return clip(words.address(i.address, "the address"), 15) end,
	controller = function(i) return clip(i.controller or "this controller", 15) end,
	seen = function(i) return M.short_mac(i.seen) end,
	stored = function(i) return M.short_mac(i.stored) end,
	-- the versions themselves are the Projector row's: here only whether the firmware changed
	firmware = function(i)
		return (i.old and i.new and i.old ~= i.new) and " after an update" or ""
	end,
	-- the bound address a candidate was announced instead of
	was = function(i) return clip(words.address(i.was, "the bound address"), 15) end,
	-- why a candidate is held back: a key (address_switched_off, pending, outside ...) for a clause of
	-- texts_address.WHY, itself a template over the fields below; or the clause already worded, which is kept
	why = function(i)
		if type(i.why) == "string" and i.why:find("[^%l%d_]") then
			return name_of(i.why, 18)
		end
		return M.render(addr.why_template(i.why), i)
	end,
	-- a count, as a whole number (three characters at most: "99+" above 99)
	n = function(i)
		local n = num.finite(i.n)
		if n == nil then return "?" end
		n = math.floor(n)
		return n > 99 and "99+" or tostring(n)
	end,
	-- a clock time: an epoch becomes hh:mm, a text is kept
	time = function(i)
		if type(i.time) == "string" and i.time ~= "" then
			return clip(i.time, 5)
		end
		return num.timestamp(i.time) and M.hhmm(i.time) or "?"
	end,
	-- the address the dealer typed
	typed = function(i) return clip(words.address(i.typed, "another address"), 15) end,
	-- 2.0 (also_controlled, udp_family, wrong_proxy): another device of the family in texts_address.family_device's
	-- words, from its id (`device`) and its file (`package`): beta 2's E3 names a 1.0 device "1.0 device 1201"; its
	-- room as " in <room>" (cut to 14 characters), nothing when none is known; this device's proxy and the package to
	-- go back to (wrong_proxy names it by the file of the package; family.lua adds the release, which is the manual's)
	device = function(i) return addr.family_device(i.device, i.package) end,
	in_room = function(i)
		local room = text_or(i.room, nil)
		return room and (" in " .. name_of(room, 14)) or ""
	end,
	proxy = function(i) return name_of(text_or(i.proxy, "another"), 12) end,
	way_back = function(i)
		local way = text_or(i.way_back, nil)
		return way and name_of(way:match("^%s*(%S+)"), 20) or "its own package"
	end,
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

local function as_item(item)
	item = type(item) == "string" and { key = item } or item
	if type(item) ~= "table" or item.key == nil then
		return nil
	end
	return item
end

-- One item, { key = <above>, <its fields> } or the key alone.
function M.attention_item(item)
	item = as_item(item)
	if item == nil then
		return nil
	end
	local template = ATTENTION[item.key]
	if template == nil then
		return UNKNOWN_ITEM
	end
	return M.render(template, item)
end

-- The title of one item, for a row that holds several.
function M.attention_title(item)
	item = as_item(item)
	if item == nil then
		return nil
	end
	return ATTENTION[item.key] and M.TITLES[item.key] or UNKNOWN_TITLE
end

-- The items as { text, title } in order, a repeated line once.
local function attention_lines(items)
	local lines, seen = {}, {}
	for _, item in ipairs(type(items) == "table" and items or {}) do
		local line = M.attention_item(item)
		if line and not seen[line] then
			seen[line] = true
			lines[#lines + 1] = { text = line, title = M.attention_title(item) }
		end
	end
	return lines
end

-- The Attention row and the ATTENTION variable: the one item's line; several items' titles (a title shared by two
-- items once), as many as fit, then "+N more"; "None".
function M.attention(items)
	local lines = attention_lines(items)
	if #lines == 0 then
		return "None"
	elseif #lines == 1 then
		return lines[1].text
	end
	local titles, seen = {}, {}
	for _, line in ipairs(lines) do
		if not seen[line.title] then
			seen[line.title] = true
			titles[#titles + 1] = line.title
		end
	end
	if #titles == 1 then
		return lines[1].text
	end
	return words.join_fit(titles, SEP, words.WIDTH)
end

-- Every item's line, for the log ("None" when empty): what the row names by its title is said in full here.
function M.attention_log(items)
	local lines = attention_lines(items)
	if #lines == 0 then
		return "None"
	end
	local out = {}
	for i, line in ipairs(lines) do
		out[i] = line.text
	end
	return table.concat(out, " | ")
end

-- The other rows (sections 10.4 and 10.6) ---------------------------------------------------

-- The state of a control port in a word (twelve characters at most), in Control Ports and in Test Connection's line.
local PORT_WORDS = {
	unknown = "not tried", ok = "answering", off = "switched off", auth_required = "password set",
	auth_rejected = "bad password", not_pjlink = "not PJLink", refused = "refused", silent = "silent",
	mute = "no reply",
}
M.PORT_WORDS = PORT_WORDS

-- health = { pjlink = transport:health("pjlink"), k01 = transport:health("k01"),
--            udp = listener:status() | nil, devices = hub:info().devices | nil, now = ms, epoch = s }
-- "PJLink: answering · 4660: answering · UDP: listening, 21:02"; a busy PJLink with how long it has been busy.
function M.ports(health)
	health = type(health) == "table" and health or {}
	local now, epoch = num.finite(health.now), num.finite(health.epoch)
	local pj, k, udp = health.pjlink or {}, health.k01 or {}, health.udp
	local function word(h)
		if h.state == "busy" or h.state == "resting" then
			local since = num.finite(h.since)
			return clip("busy" .. ((now and since) and (" " .. elapsed(now - since)) or ""), 12)
		end
		return PORT_WORDS[h.state or "unknown"] or clip(h.state, 12)
	end
	local at
	if type(udp) == "table" then
		local last = type(udp.last) == "table" and udp.last or {}
		at = num.finite(last.epoch)
		if at == nil and num.finite(last.at) and now and epoch then
			at = epoch - (now - last.at) / 1000
		end
	end
	return "PJLink: " .. word(pj) .. SEP .. "4660: " .. word(k) .. SEP .. "UDP: " .. addr.udp_text(udp, health.devices, at)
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
		return "Stored as blanked by the projector, not set here" .. paren(last)
	end
	local set = (state.how == "set" and num.timestamp(state.at)) and ("set " .. M.hhmm(state.at)) or nil
	return "Shown" .. paren(set and last and (set .. "; " .. last) or set or last)
end

-- The Projector row from the identity strings { model, sver, name } (identity:info()): the model and the firmware
-- cut to 16 and 20 characters, the projector's own name to what is left of the field (names, texts_reasons.name).
function M.projector(t)
	t = type(t) == "table" and t or {}
	local parts = {}
	if t.model and t.model ~= "" then
		parts[#parts + 1] = name_of(t.model, 16)
	end
	if t.sver and t.sver ~= "" then
		parts[#parts + 1] = "firmware " .. name_of(M.firmware(t.sver), 20)
	end
	if t.name and t.name ~= "" then
		local used = table.concat(parts, ", ") .. (#parts > 0 and ", " or "") .. "name "
		parts[#parts + 1] = "name " .. clip(t.name, math.max(4, words.WIDTH - words.len(used)),
			math.max(4 * words.NAME_UNITS, words.FIELD - words.width(used)))
	end
	return #parts == 0 and "Not read yet" or table.concat(parts, ", ")
end

-- The MAC Address row from identity:info() = { mac, how, at, stored, arp, reported, verdict }.
local HOW = {
	arp = "learned %s from the controller's ARP", ackn = "learned %s from its own report",
	k01 = "learned %s from the projector", accepted = "accepted %s with Use This Projector",
}
function M.mac(m)
	m = type(m) == "table" and m or {}
	local mac = m.mac and clip(m.mac, 17) or nil
	if m.verdict == "mismatch" then
		return "stored " .. M.short_mac(m.stored or m.mac) .. SEP .. "ARP " .. (m.arp and M.short_mac(m.arp) or "none")
			.. SEP .. "projector reports " .. (m.reported and M.short_mac(m.reported) or "nothing")
	elseif not mac then
		return "Not known yet"
	elseif m.how == "override" then
		return mac .. " (typed in MAC Address Override)"
	elseif m.how == "project" then
		return mac .. " (from the saved project)"
	end
	return mac .. paren(HOW[m.how] and string.format(HOW[m.how], num.date("%Y-%m-%d", m.at)))
end

-- Found Projectors: { { address | ip, mac, class, model, claimed_by, this = bool }, ... } with the finder's classes
-- (texts_address.lua), `more` further answers the list dropped.
function M.found(list, window_ms, more)
	return addr.found(list, window_ms, more)
end

-- Inputs: { { name = "HDMI 1", bound = "AV Receiver" | nil }, ... }: "HDMI 1: AV Receiver · free: HDMI 2, HDMI 3, AV
-- In". The inputs with a device connected come first, each with the device's name, then the free ones in one list
-- (G3). The names of the devices share what the rest leaves of the field, in characters and in width (texts_reasons
-- WIDTH and FIELD: a name in capitals is wider than one in lower case): each keeps its whole name when they all fit,
-- else the longest are cut to an equal share (Composer's Connections view shows them whole).
function M.inputs(list)
	local bound, free = {}, {}
	for _, item in ipairs(type(list) == "table" and list or {}) do
		if type(item) == "table" then
			local name = clip(item.name or "?", 6)
			if item.bound ~= nil and item.bound ~= "" then
				bound[#bound + 1] = { name = name, bound = tostring(item.bound) }
			else
				free[#free + 1] = name
			end
		end
	end
	local tail = #free > 0 and ("free: " .. table.concat(free, ", ")) or nil
	-- what the names of the devices leave: "<input>: " each, the separators, the free list
	local room, units = words.WIDTH - (tail and words.len(tail) or 0), words.FIELD - (tail and words.width(tail) or 0)
	for i, it in ipairs(bound) do
		local frame = it.name .. ": " .. ((i > 1 or tail) and SEP or "")
		room, units = room - words.len(frame), units - words.width(frame)
	end
	-- shared: the narrowest names first, each takes what it needs up to an equal share of the rest
	local order = {}
	for i, it in ipairs(bound) do order[i] = it end
	table.sort(order, function(a, b) return words.width(a.bound) < words.width(b.bound) end)
	for i, it in ipairs(order) do
		local left = #order - i + 1
		it.shown = clip(it.bound, math.max(2, math.floor(room / left)),
			math.max(2 * words.NAME_UNITS, math.floor(units / left)))
		room, units = room - words.len(it.shown), units - words.width(it.shown)
	end
	local parts = {}
	for i, it in ipairs(bound) do
		parts[i] = it.name .. ": " .. it.shown
	end
	parts[#parts + 1] = tail
	return table.concat(parts, SEP)
end

function M.driver_version(version, os_ok, min_os)
	version = clip(version or "", 12)
	if os_ok == false then
		return version .. ": needs controller OS " .. clip(min_os or M.MIN_OS, 12) .. " or later"
	end
	return version
end

-- G3: every row text through texts_reasons.fit, the last resort that holds it inside Composer's field; M.raw keeps
-- the functions unfitted, so row_width_spec can prove that the words fit without it.
M.raw = {}
for _, name in ipairs({ "status", "last_action", "attention", "attention_item", "ports", "picture", "projector", "mac",
	"found", "inputs", "input", "timing_row", "address_row", "driver_version" }) do
	local fn = M[name]
	M.raw[name] = fn
	M[name] = function(...)
		local text = fn(...)
		return text ~= nil and words.fit(text) or text
	end
end

return M

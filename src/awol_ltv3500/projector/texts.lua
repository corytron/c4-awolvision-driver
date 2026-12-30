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
-- Beta 3 (G3, docs/projector-driver-design.md §11, #55), narrowed by beta 4 (H4, §12, #61: a Composer window 1280 px
-- wide): every read-only row fits Composer's field, WIDTH (40) characters and FIELD units wide (texts_reasons.lua says
-- how both were measured), with each variable part at its longest;
-- tests/spec/row_width_spec.lua renders them all through M.raw, the functions without the last-resort cut
-- (texts_reasons.fit) the public ones apply, and a free-form name (a device's, a room's, a model) is cut by
-- texts_reasons.name, shorter in capitals. The rows of several items fit in their own ways: Found Projectors and
-- several Attention items (their titles, texts_reasons.join_fit) keep as many as fit and count the rest ("+2 more");
-- Inputs lists the inputs with a device first, then the free ones, and cuts the devices' names with "…" to share the
-- field; Power-On Timing keeps its stages by rank (the first answer, ready, the input, "told") and leaves out those
-- that do not fit, with no count; Control Ports keeps its three ports, each in a short word. The meaning of each
-- short text, and the advice the longer texts of 1.0 and beta 2 carried, is in the
-- manual's tables; Attention's every line goes to the log (attention_log), each Last Action line goes there with its
-- reason key (surface.lua), and the rows whose detail no longer fits (H4) have a *_log function each that says it in
-- full, for the driver to log at info when it changes: ports_log, projector_log, mac_log, inputs_log, found_log,
-- timing_log and status_log.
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
--   report_at (epoch: Control4 will be told the projector is on then; beta 4 (H4) moved it to Power-On Timing and
--   status_log, the row no longer shows it), find (a device with no address: texts_address's find_status table, its
--   `kind` and fields), following (the address a follow is moving to), changed_at (epoch: the dealer changed the
--   address and the follower waits; adds a clause to Not Answering).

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

-- The input in Status: the Android screen is "Android home" there (the Current Input row says it whole).
local function status_input(current)
	if type(current) == "table" then
		return name_of(current.name or current.var or tostring(current.video or "?"), 14)
	end
	return (current == "android" and "Android home") or (current == "other" and "other source") or nil
end

-- Status (section 10.1 and 10.6), the first case that applies (fields above). H4: at most 40 characters; the
-- address is the Projector Address row's, and the moment Control4 is told is Power-On Timing's.
local DEGRADED = {
	busy = " (PJLink busy)", resting = " (PJLink busy)", off = " (PJLink off)",
	auth_required = " (PJLink password)", auth_rejected = " (PJLink password)",
}

function M.status(s)
	s = type(s) == "table" and s or {}
	local address, power = s.address, s.power or "UNKNOWN"
	local shown = address ~= nil and clip(words.address(address, ""), 15) or nil
	if s.wrong_proxy then
		-- 2.0 (docs/projector-driver-design.md L3): the proxy guard; Attention says the way back
		local proxy = type(s.wrong_proxy) == "string" and name_of(s.wrong_proxy, 12) or "another"
		return "Stopped: wrong proxy (" .. proxy .. ")"
	elseif s.os_old then
		return "Needs OS " .. clip(s.min_os or M.MIN_OS, 12) .. " or later"
	elseif address == nil or address == "" then
		return addr.find_status(s.find)
	elseif s.following then
		return addr.following(type(s.following) == "string" and s.following or nil)
	elseif s.held then
		return "Another device at " .. shown
	elseif s.other_line then
		return "Other AWOL line at " .. shown
	elseif power == "WAKING" then
		return "Waking the projector (" .. elapsed(s.elapsed_ms) .. ")"
	elseif power == "BOOTING" then
		return "Projector starting (" .. elapsed(s.elapsed_ms) .. ")"
	elseif power == "ON" then
		-- #124: a waiting Off names PJLink itself, so the port's own suffix gives way
		return "On, " .. (status_input(s.input) or "input not read")
			.. (s.off_waits and "; Off awaits PJLink" or (DEGRADED[s.pjlink or ""] or ""))
	elseif power == "SHUTTING_DOWN" then
		if s.off_waits then return "Turning off; projector not ready" end
		return s.wake_again and "Turning off; will wake again" or ("Turning off (" .. elapsed(s.elapsed_ms) .. ")")
	elseif power == "OFF" then
		-- after a failed wake too: the failure is in Last Action and Attention (section 10.1)
		return "Off since " .. M.hhmm(s.since)
	elseif power == "UNREACHABLE" then
		return "Not answering since " .. M.hhmm(s.since) .. (s.changed_at ~= nil and addr.pending_suffix(s.changed_at) or "")
	end
	return "Reading " .. shown .. "…"
end

-- Status in full, for the log: the row, then the address and the moment Control4 is or was told.
function M.status_log(s)
	s = type(s) == "table" and s or {}
	local told = timing.told_suffix(s.report_at)
	local find = type(s.find) == "table" and s.find or nil
	local why = find and find.kind == "not_picked" and addr.not_picked_why(find) or nil
	return "Status: " .. M.raw.status(s) .. (s.address and ("; address " .. tostring(s.address)) or "")
		.. (s.wrong_proxy and ("; proxy " .. tostring(s.wrong_proxy)) or "") .. (told and ("; " .. told) or "")
		.. (why and ("; not taken by itself: " .. why) or "")
		.. ((s.changed_at and num.timestamp(s.changed_at)) and ("; address changed " .. M.hhmm(s.changed_at)) or "")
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

-- H4: each line at most 40 characters with its fields at their longest; the full advice is the manual's Attention
-- table, and each item's line goes to the log (attention_log).
local ATTENTION = {
	pjlink_off = "PJLink off: Settings ▸ General ▸ PJLink",
	password_needed = "PJLink wants a password: enter it",
	password_refused = "PJLink password refused: correct it",
	pjlink_held = "PJLink held: other client or stalled",
	hung = "Projector hangs: unplug it a minute",
	-- {address} is the bound address, where Use This Projector takes the MAC: right only when the projector was
	-- replaced (the beta 3 review); otherwise the address is corrected, which the manual says
	another_device = "Other unit at {address}",
	settings_reset = "Settings reset{firmware}: redo setup",
	wake_failed = "WOL got no answer: check WOL, cable",
	no_mac = "No MAC: remote on, or MAC Override",
	other_segment = "Other subnet: WOL needs a relay",
	wifi = "On Wi-Fi? Wire it for Wake-on-LAN",
	notifications = "Set PJLink remote IP to {controller}",
	controller_moved = "Controller moved: set remote IP",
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
local UNKNOWN_ITEM, UNKNOWN_TITLE = "Unknown item: see the Lua log", "Unknown item"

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
		return (i.old and i.new and i.old ~= i.new) and " after update" or ""
	end,
	-- the bound address a candidate was announced instead of
	was = function(i) return clip(words.address(i.was, "the bound address"), 15) end,
	-- why a candidate is held back: a key (address_switched_off, pending, outside ...) for a clause of
	-- texts_address.WHY, itself a template over the fields below; or the clause already worded, which is kept
	why = function(i)
		if type(i.why) == "string" and i.why:find("[^%l%d_]") then
			return name_of(i.why, 10)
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
		return way and clip(way:match("^%s*(%S+)"), 18, 940) or "its own package"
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

-- The placeholders a line drops when it would not fit with them (H4): a device's room, the firmware clause.
local OPTIONAL = { "{in_room}", "{firmware}" }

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
	local text = M.render(template, item)
	if not words.fits(text) then
		for _, name in ipairs(OPTIONAL) do
			template = template:gsub(name:gsub("[{}]", "%%%0"), "")
		end
		text = M.render(template, item)
	end
	return text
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

-- The state of a control port in one word of at most 7 characters (H4), in Control Ports and in Test Connection's
-- line: busy for busy and resting (the rest time and the "since" go to the log, ports_log).
local PORT_WORDS = {
	unknown = "untried", ok = "ok", off = "off", auth_required = "pw set", auth_rejected = "bad pw",
	not_pjlink = "not PJ", refused = "refused", silent = "silent", mute = "mute", busy = "busy", resting = "busy",
}
M.PORT_WORDS = PORT_WORDS

local function port_word(h)
	return PORT_WORDS[h.state or "unknown"] or name_of(h.state, 6)
end

-- health = { pjlink = transport:health("pjlink"), k01 = transport:health("k01"),
--            udp = listener:status() | nil, devices = hub:info().devices | nil, now = ms, epoch = s }
-- "PJLink ok, 4660 ok, UDP hub" (H4); the detail is ports_log's.
function M.ports(health)
	health = type(health) == "table" and health or {}
	local pj, k = health.pjlink or {}, health.k01 or {}
	return "PJLink " .. port_word(pj) .. ", 4660 " .. port_word(k) .. ", UDP " .. addr.udp_text(health.udp, health.devices)
end

-- Control Ports in full, for the log: each port's state, since when (and the rest's end), and the UDP part with its
-- devices and its last datagram.
function M.ports_log(health)
	health = type(health) == "table" and health or {}
	local now, epoch = num.finite(health.now), num.finite(health.epoch)
	local function port(name, h)
		h = type(h) == "table" and h or {}
		local since, rest = num.finite(h.since), num.finite(h.rest_until)
		return name .. " " .. tostring(h.state or "unknown") .. ((now and since) and (" for " .. elapsed(now - since)) or "")
			.. ((now and rest and rest > now) and (", resting " .. elapsed(rest - now)) or "")
			.. (h.detail and h.detail ~= h.state and (" (" .. tostring(h.detail) .. ")") or "")
	end
	local udp, at = health.udp, nil
	if type(udp) == "table" then
		local last = type(udp.last) == "table" and udp.last or {}
		at = num.finite(last.epoch)
		if at == nil and num.finite(last.at) and now and epoch then
			at = epoch - (now - last.at) / 1000
		end
	end
	return "Control Ports: " .. port("PJLink", health.pjlink) .. "; " .. port("4660", health.k01) .. "; "
		.. addr.udp_log(udp, health.devices, at)
end

-- picture:state() = { blanked, how = "set" | "stored", at, last_known }. `last_known` is true while the laser state
-- is the one known before a 2x code (an audio mute) said nothing of it (V52, av-compliance 5.5): the row says so.
function M.picture(state)
	if type(state) ~= "table" or state.blanked == nil then
		return "Not read"
	end
	local last = state.last_known == true and "last known" or nil
	if state.blanked and state.how == "set" then
		return "Blanked by C4 at " .. M.hhmm(state.at) .. paren(last)
	elseif state.blanked then
		return "Blanked by projector" .. paren(last)
	end
	local set = (state.how == "set" and num.timestamp(state.at)) and ("set " .. M.hhmm(state.at)) or nil
	return "Shown" .. paren(set and last and (set .. "; " .. last) or set or last)
end

-- The Projector row from the identity strings { model, sver, name } (identity:info()) (H4): "<model> · fw <firmware>",
-- then " · <name>" only when at least 6 characters of it fit. The model is cut at 16; the firmware shows its 8-digit
-- build date when the version string holds one (projector_log has the whole string).
function M.projector(t)
	t = type(t) == "table" and t or {}
	local parts = {}
	if t.model and t.model ~= "" then
		parts[#parts + 1] = name_of(t.model, 16)
	end
	if t.sver and t.sver ~= "" then
		local used = (#parts > 0 and (parts[1] .. SEP) or "") .. "fw "
		parts[#parts + 1] = "fw " .. (words.build_date(t.sver) or clip(t.sver, math.min(16, words.WIDTH - words.len(used)),
			words.FIELD - words.width(used)))
	end
	if t.name and t.name ~= "" then
		local used = table.concat(parts, SEP) .. (#parts > 0 and SEP or "")
		local room, units = words.WIDTH - words.len(used), words.FIELD - words.width(used)
		local name = clip(t.name, room, units)
		if words.len(name) >= 6 or name == t.name then
			parts[#parts + 1] = name
		end
	end
	return #parts == 0 and "Not read yet" or table.concat(parts, SEP)
end

function M.projector_log(t)
	t = type(t) == "table" and t or {}
	return string.format("Projector: model %s, firmware %s, name %s", tostring(t.model), tostring(t.sver),
		tostring(t.name))
end

-- The MAC Address row from identity:info() = { mac, how, at, stored, arp, reported, verdict } (H4): "<mac> <source>
-- <date>", the source one word of at most 8 (ARP, reported, 4660, accepted) followed by the date; typed and project
-- have no date (a space, not " · ", between them: the widest source with its date fits only so). A mismatch: "…:53:01
-- vs ARP …:53:02, own …:53:02" (the stored MAC against the controller's ARP and the projector's own report).
local HOW = { arp = "ARP", ackn = "reported", k01 = "4660", accepted = "accepted" }
M.MAC_SOURCES = HOW
function M.mac(m)
	m = type(m) == "table" and m or {}
	local mac = m.mac and clip(m.mac, 17) or nil
	if m.verdict == "mismatch" then
		return M.short_mac(m.stored or m.mac) .. " vs ARP " .. (m.arp and M.short_mac(m.arp) or "none")
			.. ", own " .. (m.reported and M.short_mac(m.reported) or "none")
	elseif not mac then
		return "Not known yet"
	elseif m.how == "override" then
		return mac .. " typed"
	elseif m.how == "project" then
		return mac .. " project"
	elseif HOW[m.how] then
		local date = num.date("%Y-%m-%d", m.at)
		return mac .. " " .. HOW[m.how] .. (date and (" " .. date) or "")
	end
	return mac
end

function M.mac_log(m)
	m = type(m) == "table" and m or {}
	return string.format("MAC Address: %s (source %s, at %s; stored %s, ARP %s, reported %s, verdict %s)",
		tostring(m.mac), tostring(m.how), tostring(m.at), tostring(m.stored), tostring(m.arp), tostring(m.reported),
		tostring(m.verdict))
end

-- Found Projectors: { { address | ip, mac, class, model, claimed_by, this = bool }, ... } with the finder's classes
-- (texts_address.lua), `more` further answers the list dropped.
function M.found(list, window_ms, more)
	return addr.found(list, window_ms, more)
end
M.found_log = addr.found_log
M.address_log = addr.record_log

-- Inputs (H4): { { name = "HDMI 1", bound = "AV Receiver" | nil }, ... }. One input bound: "HDMI 2: <device> · N
-- free", the device's name cut to what is left. Two or more: the short labels H1:, H2:, H3:, AV:, the names sharing
-- the room by width (each keeps its whole name when they all fit, else the longest are cut to an equal share), then
-- " · N free" only while it fits. Nothing bound: "Nothing bound (4 free)". Which inputs are free is inputs_log's.
local SHORT = { ["HDMI 1"] = "H1", ["HDMI 2"] = "H2", ["HDMI 3"] = "H3", ["AV In"] = "AV" }

local function share(bound, room, units)
	local order = {}
	for i, it in ipairs(bound) do order[i] = it end
	table.sort(order, function(a, b) return words.width(a.bound) < words.width(b.bound) end)
	for i, it in ipairs(order) do
		local left = #order - i + 1
		it.shown = clip(it.bound, math.max(2, math.floor(room / left)),
			math.max(2 * words.NAME_UNITS, math.floor(units / left)))
		room, units = room - words.len(it.shown), units - words.width(it.shown)
	end
end

function M.inputs(list)
	local bound, free = {}, 0
	for _, item in ipairs(type(list) == "table" and list or {}) do
		if type(item) == "table" then
			if item.bound ~= nil and item.bound ~= "" then
				bound[#bound + 1] = { name = tostring(item.name or "?"), bound = tostring(item.bound) }
			else
				free = free + 1
			end
		end
	end
	local tail = free > 0 and (SEP .. free .. " free") or ""
	if #bound == 0 then
		return "Nothing bound (" .. free .. " free)"
	elseif #bound == 1 then
		local frame = clip(bound[1].name, 6) .. ": "
		local room, units = words.WIDTH - words.len(frame .. tail), words.FIELD - words.width(frame .. tail)
		return frame .. clip(bound[1].bound, math.max(2, room), math.max(2 * words.NAME_UNITS, units)) .. tail
	end
	for _, it in ipairs(bound) do
		it.label = SHORT[it.name] or clip(it.name, 3)
	end
	local function build(with_tail)
		local room, units = words.WIDTH, words.FIELD
		local extra = with_tail and tail or ""
		room, units = room - words.len(extra), units - words.width(extra)
		for i, it in ipairs(bound) do
			local frame = it.label .. ": " .. (i > 1 and SEP or "")
			room, units = room - words.len(frame), units - words.width(frame)
		end
		share(bound, room, units)
		local parts = {}
		for i, it in ipairs(bound) do
			parts[i] = it.label .. ": " .. it.shown
		end
		return table.concat(parts, SEP) .. extra
	end
	-- the free count only while every name keeps at least what it would without it (whole, or 6 characters)
	if tail ~= "" then
		local text = build(true)
		local cut = false
		for _, it in ipairs(bound) do
			if it.shown ~= it.bound and words.len(it.shown) < 7 then cut = true end
		end
		if not cut then
			return text
		end
	end
	return build(false)
end

-- Inputs in full, for the log: every input with its device, and the free ones.
function M.inputs_log(list)
	local bound, free = {}, {}
	for _, item in ipairs(type(list) == "table" and list or {}) do
		if type(item) == "table" then
			if item.bound ~= nil and item.bound ~= "" then
				bound[#bound + 1] = tostring(item.name) .. ": " .. tostring(item.bound)
			else
				free[#free + 1] = tostring(item.name)
			end
		end
	end
	return "Inputs: " .. (#bound > 0 and table.concat(bound, "; ") or "nothing bound")
		.. (#free > 0 and ("; free: " .. table.concat(free, ", ")) or "")
end

M.timing_log = timing.timing_log

function M.driver_version(version, os_ok, min_os)
	version = clip(version or "", 12)
	if os_ok == false then
		return version .. ": needs OS " .. clip(min_os or M.MIN_OS, 12) .. "+"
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

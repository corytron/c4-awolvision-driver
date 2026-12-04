-- The words every text module shares (docs/v1-design.md section 10.2, 10.6, 3.14): one plain phrase per
-- reason key that ends a Last Action line, the key as the modules emit it, and the small formatting
-- functions and the separator the other texts_*.lua files and texts.lua build on (hhmm, hhmmss, seconds,
-- elapsed, short_mac, firmware, address, phrase, paren, count; SEP). texts.lua requires this file and
-- exposes the tables unchanged as texts.REASONS, texts.FAULTS and texts.GENERIC, and the functions under
-- their own names.
--
-- The layers, so that no file requires one above it: texts_reasons (this file) <- texts_timing <-
-- texts_records; texts_address and texts_audio need only this file; texts.lua requires all of them.
--
-- The keys come from: projector/queue.lua's and projector/transport.lua's REASONS (the closed list
-- beside every `why`); the outcome reasons in the header of projector/power.lua (emitted by it and
-- projector/power_seq.lua); projector/inputs.lua, keys.lua, picture.lua, volume.lua and avmt.lua (their
-- generic not_sent and not_read included); and this driver's own proxy.lua, actions.lua and
-- actions_address.lua (the latter also for identity's refusals, which name no key). A phrase never
-- carries an underscore; tests/spec/texts_spec.lua derives the keys from those modules at run time and
-- fails on a key without a phrase here.
--
-- Pure: no C4 call, no state between calls. Times are the controller's local hh:mm of an epoch in
-- seconds (common/num.lua refuses an absurd one).

local num = require("common.num")

local M = {}

M.SEP = " · "

M.REASONS = {
	-- projector/queue.lua, projector/transport.lua
	pjlink_held = "PJLink held by another system", pjlink_off = "PJLink switched off",
	pjlink_slow = "PJLink held by another system (no greeting yet)",
	pjlink_password_required = "PJLink password needed", pjlink_password_rejected = "PJLink password refused",
	not_pjlink = "the address answers, but not as PJLink", k01_mute = "the projector's second port does not respond",
	refused = "the projector refused the connection", unreachable = "the projector does not answer on the network",
	closed = "the projector closed the connection", no_reply = "no answer from the projector",
	bad_reply = "the projector's answer could not be read", error = "an error in the driver (see the Lua log)",
	no_result = "no answer from the driver's network layer", address_unset = "no address",
	in_flight = "another exchange was still under way", never_send = "a command this driver never sends",
	cancelled = "cancelled", stopped = "the driver was stopping",
	identity_held = "another device answers at the address", unsupported = "not supported by the projector",
	superseded = "a later command replaced it", expired = "not sent in time",
	no_route = "no control port can carry it now", bad_job = "an error in the driver (see the Lua log)",
	key_in_flight = "another key was still in flight", not_contacted = "not contacted yet",
	answered = "the projector answered",
	unverified = "the address is not confirmed as the projector yet",
	-- projector/power.lua and power_seq.lua
	ready = "the projector woke and is ready", already_on = "the projector was already on",
	input_not_confirmed = "the input was not confirmed", no_answer = "no answer after Wake-on-LAN",
	input_failed = "the input failed", turned_off_again = "the projector turned off again before it was ready",
	not_answering = "the projector is not answering", window = "its time ran out",
	wake_not_sent = "Wake-on-LAN could not be sent", no_mac = "the projector's MAC is not known yet",
	no_address = "no address", startup_guard = "a restart must not switch the projector on",
	unknown_input = "no such input on this projector", projector_off = "the projector is off",
	dropped_at_start = "interrupted by a Director start", superseded_by_off = "cancelled by Off",
	superseded_by_on = "cancelled by On", silence = "the projector went quiet",
	already_off = "the projector was already off", stayed_off = "the projector stayed off",
	still_answering = "still answering after the off",
	refusing = "the projector refuses connections instead of going quiet",
	path_unusable = "the control port of the off cannot be used now",
	no_fresh_answer = "no fresh answer from the projector before the off",
	never_ready = "the projector answered but never became ready", not_sent = "nothing reached the projector",
	outside = "changed outside Control4", found_on = "found on at the start", found_off = "found off at the start",
	input_reverted = "the input did not stay",
	-- projector/inputs.lua, keys.lua, picture.lua, volume.lua, avmt.lua
	projector_error = "the projector answered with an error", no_input_given = "the command named no input",
	not_read = "the projector could not be read back", unknown_key = "not a key of this projector",
	projector_starting = "the projector is starting", stored_other = "the projector stores another value",
	bad_state = "not On, Off or Toggle", stored = "the projector stores it",
	switch_off = "turned off in this driver's settings", not_blanked = "the picture was not blanked",
	blank_unknown = "the laser state is not known: choose Blank On or Off",
	-- this driver's proxy.lua, actions.lua and actions_address.lua
	no_input = "no such input on this projector", volume = "the room's receiver or soundbar controls volume",
	steps_only = "the projector sets volume in steps only",
	choose_input = "choose an input", testing = "a test is already running",
	searching = "a search is already running", not_listening = "UDP 4352 is not listening on this controller",
	search_failed = "the search could not be sent", nothing_answers = "nothing answers at the address",
	nothing_previous = "no previous projector is stored",
	other_line = "another AWOL projector line answers at the address",
	-- Use This Address and the Attention item `moved` (address-follow section 12.5, v1 section 3.14): the
	-- clauses of a click that has nothing to take, and of the gates that hold a candidate back
	nothing_to_use = "nothing to use: run Find Projector",
	offer_stale = "that answer is older than 10 min: run Find Projector again",
	other_mac = "the projector found is another unit: type its address and use Use This Projector",
	claimed = "another device of this driver uses that address",
	address_switched_off = "Find And Follow Address is Off",
	build_not_measured = "automatic following is off on this controller software",
	write_refused = "the address could not be written on this controller",
	-- the click's own cap (actions_address.lua): the address module gave no result in the longest it can take, a
	-- reason of its own so it is not read as the network layer's `no_result`; the page may show the change
	use_no_result = "no result in time (the Network page shows whether the address changed)",
	-- 2.0, the proxy guard (docs/projector-driver-design.md L3): proxy.lua and actions.lua refuse every command
	wrong_proxy = "this package does not drive this device's proxy (see Attention)",
}

-- A reason key no module above emits: shown with this phrase, never as the key.
M.GENERIC = "a reason this driver does not describe (see the Lua log)"

-- Refusals for a fault, not a rule (section 1.2): only these make a refused
-- command fire Power On Failed, Power Off Failed or Command Failed.
M.FAULTS = {}
for key in ([[no_mac no_address address_unset identity_held other_line pjlink_held pjlink_slow pjlink_off
	pjlink_password_required pjlink_password_rejected not_pjlink k01_mute refused unreachable closed bad_reply
	no_result never_send no_route bad_job unsupported expired error unverified wrong_proxy]]):gmatch("%S+") do
	M.FAULTS[key] = true
end

-- Formatting helpers ------------------------------------------------------------------------------

-- The controller's local hh:mm of an epoch in seconds ("--:--" for one that is not a time).
function M.hhmm(epoch)
	return num.date("%H:%M", epoch, "--:--")
end

-- hh:mm:ss, for the moment Control4 is told (it never goes stale as a countdown would).
function M.hhmmss(epoch)
	return num.date("%H:%M:%S", epoch, "--:--:--")
end

-- "…:53:01": the last two octets, whatever the case or separator.
function M.short_mac(mac)
	local hex = tostring(mac or ""):lower():gsub("[^0-9a-f]", "")
	if #hex ~= 12 then
		return "…"
	end
	return "…:" .. hex:sub(9, 10) .. ":" .. hex:sub(11, 12)
end

-- An address as text. Where a text names an address, a value shaped like a MAC (a careless caller's mistake)
-- reads as its last two octets, so no text can show a whole MAC by accident.
function M.address(value, fallback)
	if value == nil then
		return fallback
	end
	local text = tostring(value)
	if text:match("^%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x$") then
		return M.short_mac(text)
	end
	return text
end

-- A duration: tenths under 10 s ("2.1 s", "7 s"), whole seconds above ("41 s").
function M.seconds(ms)
	ms = num.finite(ms)
	if ms == nil or ms < 0 then
		return nil
	end
	if ms >= 9950 then
		return string.format("%d s", math.floor(ms / 1000 + 0.5))
	end
	local tenths = math.floor(ms / 100 + 0.5)
	return string.format(tenths % 10 == 0 and "%d s" or "%.1f s", tenths / 10)
end

-- Whole seconds of a state still running: "35 s".
function M.elapsed(ms)
	ms = num.finite(ms)
	return string.format("%d s", (ms and ms > 0) and math.floor(ms / 1000) or 0)
end

-- The firmware up to its build date, "V1.00.1A.20250506": the two fields after
-- it are not settled (section 5.4, C3).
function M.firmware(sver)
	sver = tostring(sver or "")
	local fields = {}
	for field in (sver .. "."):gmatch("([^.]*)%.") do
		fields[#fields + 1] = field
		if #fields > 1 and field:match("^%d%d%d%d%d%d%d%d$") then
			return table.concat(fields, ".")
		end
	end
	return sver
end

-- The phrase of a reason key; a key no module emits gets the generic phrase,
-- never the key itself.
function M.phrase(key)
	if key == nil then
		return nil
	end
	return M.REASONS[key] or M.GENERIC
end

-- " (text)", or nothing for a missing text.
function M.paren(text)
	return text and (" (" .. text .. ")") or ""
end

-- A count from outside as a whole number within lo..hi (floored), else nil: a NaN, an infinity or an absurd
-- value never reaches a text as "-nan", "inf" or ten digits (the rule of common/num.lua), and a caller falls
-- back to a word ("several", "several tries") instead.
function M.count(value, lo, hi)
	local n = num.within(value, lo, hi)
	return n and math.floor(n) or nil
end

return M

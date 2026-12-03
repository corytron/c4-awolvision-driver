-- The reason phrases of projector/texts.lua (docs/v1-design.md section 10.2):
-- one plain phrase per reason key that ends a Last Action line, the key as
-- the modules emit it. texts.lua requires this file and exposes the tables
-- unchanged as texts.REASONS, texts.FAULTS and texts.GENERIC.
--
-- The keys come from: projector/queue.lua's and projector/transport.lua's
-- REASONS (the closed list beside every `why`); the outcome reasons in the
-- header of projector/power.lua (emitted by it and projector/power_seq.lua);
-- projector/inputs.lua, keys.lua and picture.lua (their generic not_sent and
-- not_read included); and this driver's own proxy.lua and actions.lua (the
-- latter also for identity's refusals, which name no key). A phrase never
-- carries an underscore; tests/spec/texts_spec.lua derives the keys from
-- those modules at run time and fails on a key without a phrase here.
--
-- Pure data.

local M = {}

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
	-- projector/inputs.lua, keys.lua, picture.lua
	projector_error = "the projector answered with an error", no_input_given = "the command named no input",
	not_read = "the projector could not be read back", unknown_key = "not a key of this projector",
	projector_starting = "the projector is starting", stored_other = "the projector stores another value",
	bad_state = "not On, Off or Toggle", stored = "the projector stores it",
	switch_off = "turned off in this driver's settings", not_blanked = "the picture was not blanked",
	-- this driver's proxy.lua and actions.lua
	no_input = "no such input on this projector", volume = "the room's receiver or soundbar controls volume",
	choose_input = "choose an input", testing = "a test is already running",
	searching = "a search is already running", not_listening = "UDP 4352 is not listening on this controller",
	search_failed = "the search could not be sent", nothing_answers = "nothing answers at the address",
	nothing_previous = "no previous projector is stored",
	other_line = "another AWOL projector line answers at the address",
}

-- A reason key no module above emits: shown with this phrase, never as the key.
M.GENERIC = "a reason this driver does not describe (see the Lua log)"

-- Refusals for a fault, not a rule (section 1.2): only these make a refused
-- command fire Power On Failed, Power Off Failed or Command Failed.
M.FAULTS = {}
for key in ([[no_mac no_address address_unset identity_held other_line pjlink_held pjlink_slow pjlink_off
	pjlink_password_required pjlink_password_rejected not_pjlink k01_mute refused unreachable closed bad_reply
	no_result never_send no_route bad_job unsupported expired error]]):gmatch("%S+") do
	M.FAULTS[key] = true
end

return M

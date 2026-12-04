-- The texts of finding and following the projector's address (docs/v1-design.md section 10.6, V34, V46, V66;
-- docs/address-follow-design.md section 12.5, 6.2 and 7.7): the Status rows of a device with no address or a
-- follow under way, the Last Action records of the address, the Use This Address action, the Attention items
-- that are templates ({address}, {was}, {why}, {n}, {time}, {typed}, {seen}, {stored}: rendered by texts.lua,
-- which owns FIELDS), Found Projectors with its classes, the Projector Address row and the UDP part of
-- Control Ports. texts.lua exposes the functions under its own names and wires `record_text` and `use_text`
-- into texts.last_action.
--
--   address.find_status(f) -> text       Status of a device with no address that is armed: f.kind (below)
--   address.following(address) -> text   Status while a follow is under way
--   address.pending_suffix(epoch) -> " (the address was changed at 21:02; not moved automatically)"
--   address.record_text(r, d) -> text    Last Action of an address record: r.cmd "address", r.what "adopted" |
--                                        "followed" | "undone" | "edit" | "forgotten" | "reapplied", r.address,
--                                        r.was, r.mac (every `what` the address module records has a text: the
--                                        spec walks the literals of address.lua)
--   address.use_text(r, d) -> text | nil Last Action of Use This Address (r.cmd "action"): d.address, d.was,
--                                        d.device (the sibling that holds the address), r.reason
--   address.found(list, window_ms, more) -> text    Found Projectors
--   address.address_row(a) -> text       Projector Address: a = { address, pending, stopped }
--   address.udp_text(udp, devices, at) -> text      the UDP part of Control Ports
--   address.family_device(id, file) -> text         a device of this driver's family, by its id and file (E3)
--   address.ATTENTION, address.WHY       the templates (data)
--
-- find_status kinds and their fields (the epochs are seconds; a missing field leaves its clause out):
--   looking                                      no search has answered yet
--   none_found      at, next_at                  the last search found none; the next one
--   unchecked       address, status, next_at     a projector answered but could not be read: status "busy" |
--                                                "unreachable" | "not_pjlink" (the finder's read status)
--   capped          address, next_at             read too often this hour (the finder's per-hour window)
--   password        address                      it asks for a PJLink password and was not read
--   several         n                            more than one eligible: Found Projectors lists them
--   claimed         device, room                 the only one found belongs to another device of this driver
--   not_picked      address, model, why, version one eligible, but not taken by itself: why is "other_devices" |
--                                                "devices_unknown" | "password" | "unresolved" | "adopt_off" |
--                                                "build_not_measured" | "write_refused" (the finder's and the
--                                                address module's keys); version is the controller software
--   not_eligible    address, class, model        class "outside" | "other_model" | "not_ltv" | "other_unit" (the
--                                                last: another unit than the one this device used)
--   no_listener     family                       nothing can be heard: another driver holds UDP 4352; with family
--                                                true (beta 2's E4: another device of this driver's family is in
--                                                the project, whatever Director says of its address), another
--                                                device of the family, or another driver, holds it (hedged as
--                                                udp_family is: two devices of the family can both fail beside
--                                                another vendor's driver), with L2's advice
--   yielded         device, package              2.0 (docs/projector-driver-design.md L2 (a)): another device of
--                                                this driver has an address, and UDP 4352 is left to it; worded
--                                                for any project: that device may drive another projector.
--                                                package is that device's file, which names a 1.0 device (E3)
--   override_missing mac                         the typed MAC Address Override answered nowhere (the contract's
--                                                words, address-follow DS5 and 6.3)
--   (anything else, or none)                     "No address: identify the projector under Connections ▸ Network"
--
-- Pure: no C4 call, no state between calls (layer: texts_reasons <- this file).

local num = require("common.num")
local words = require("projector.texts_reasons")

local M = {}

local hhmm, short_mac, phrase, paren = words.hhmm, words.short_mac, words.phrase, words.paren
local ip = words.address
local SEP = words.SEP

-- Attention items that are templates (section 10.6). `moved` is rewritten (it now means: announced, not
-- verified, held back) and `udp_taken` changed; the other five are new.
M.ATTENTION = {
	moved = "The projector announced itself at {address}, not at {was}: {why}. Click Use This Address, or type it "
		.. "in Connections ▸ Network (and reserve it in the router)",
	several_found = "{n} projectors answered the search: type the address of this device's under Connections ▸ "
		.. "Network, or its wired MAC in MAC Address Override",
	flapping = "The projector moved {n} times in an hour: not following until {time}. Reserve an address for it in "
		.. "the router, or click Use This Address",
	follow_failed = "{address} answered as a projector but the controller's ARP table does not show it there "
		.. "(MAC {seen}): not followed",
	other_unit = "Another LTV answers at {address} (MAC {seen}, not {stored}): if it replaces this projector, type "
		.. "its address and click Use This Projector",
	wifi_offer = "A projector answers at {address} from a different network interface (MAC {seen}); Wake-on-LAN is "
		.. "not confirmed there. If it is this projector, click Use This Address",
	udp_taken = "Instant updates and automatic address finding are off: another driver holds UDP 4352 on this "
		.. "controller",
	-- 2.0 (docs/projector-driver-design.md L4, L3): another device of the family on this projector (read only: the
	-- driver never changes that device): one on this device's address, the only match for a 1.0 device, or, only
	-- while the hub is on (SHARE_UDP), a 2.0 device on its MAC; and a device whose proxy is not the one this package
	-- drives, which names the package by its identity (projector/family.lua's IDENTITY), never by the file it runs
	-- as, and {way_back} as the package and the release that carry it. {device} is the device in M.family_device's
	-- words, from the item's device (its id) and package (its file): beta 2's E3 names a 1.0 device by its package
	-- and release, "the 1.0 device 1201 (awol_projector)"; {in_room} is " in <room>", or nothing for no room
	also_controlled = "Also controlled by {device}{in_room}: two devices drive this projector; clear the address of "
		.. "the one not in use",
	-- `udp_taken` while another device of the family exists (the cutover: a 1.0 device holds the port until it is
	-- deleted, L2 (c)); the device named is the family's first, which may be the one that holds it
	udp_family = "Instant updates and automatic address finding are off until UDP 4352 is free: {device}, or "
		.. "another driver, holds it (tried again every minute)",
	wrong_proxy = "This device has the {proxy} proxy and this driver's 2.0 package, awol_ltv3500, drives only "
		.. "projector-proxy devices: nothing is sent to the projector. Load the project backup from before the "
		.. "change, or update this device back to {way_back}",
}

-- The clauses of `moved`'s {why}: templates of their own, or (WHY_REASON) the phrase of the reason key that
-- names the gate (address_switched_off, build_not_measured and write_refused are keys of texts.REASONS).
M.WHY = {
	pending = "the address was changed to {typed} at {time}",
	outside = "it is outside this network's /24",
	flapping = "it has moved {n} times in an hour",
}
local WHY_REASON = { address_switched_off = true, build_not_measured = true, write_refused = true }

-- The template of one clause; a key nobody describes gets the generic phrase, never the key.
function M.why_template(key)
	if M.WHY[key] then
		return M.WHY[key]
	elseif WHY_REASON[key] then
		return words.REASONS[key]
	end
	return words.GENERIC
end

-- Status -----------------------------------------------------------------------------------------------

local function at_or(epoch, before, none)
	return num.timestamp(epoch) and (before .. hhmm(epoch)) or none
end

-- What a read that could not decide says, from the finder's read status.
local UNCHECKED = { busy = "PJLink busy", unreachable = "not answering on TCP", not_pjlink = "not answering as PJLink" }

-- Why one eligible projector is not taken by itself. Section 10.6 words other_devices, password and the
-- automatic-finding-off clause (adopt_off and build_not_measured); devices_unknown and unresolved are this
-- file's wording, write_refused is the phrase of its reason key; the spec pins every one.
local NOT_PICKED = {
	other_devices = "other devices of this driver exist",
	devices_unknown = "the other devices of this driver could not be listed",
	password = "another projector asked for a password",
	unresolved = "another answer could not be checked",
	write_refused = words.REASONS.write_refused,
}

local function not_picked_why(f)
	if NOT_PICKED[f.why] then
		return NOT_PICKED[f.why]
	end
	-- adopt_off, build_not_measured and any other gate: automatic finding is off on this software until measured
	return "automatic address finding is off on this controller software"
		.. (f.version and (" (" .. tostring(f.version) .. ")") or "") .. " until it has been checked here"
end

-- A model name that is one: the bare family name `LTV` is not (the finder's "an LTV with no model name").
local function named(model)
	return (type(model) == "string" and model ~= "" and model ~= "LTV") and model or nil
end

-- "device 1204": the Control4 device that holds an address (an id is a whole number, or the text of one). Anything
-- else names no device, and the caller says "another device" instead.
local function device_name(id)
	local n = words.count(id, 1, 999999999)
	return n and ("device " .. n) or nil
end

-- The package of 1.0 (projector/family.lua's V1, which this pure file does not load; texts_spec holds the two equal).
M.V1_PACKAGE = "awol_projector"

-- Whether a file Director reports for a device (driverFileName: .c4z, .c4i or bare, any case) is 1.0's package.
local function is_v1(file)
	if type(file) ~= "string" then
		return false
	end
	return (file:match("^%s*(.-)%s*$"):lower():gsub("%.c4[iz]$", "")) == M.V1_PACKAGE
end

-- A device of this driver's family (beta 2's E3, docs/projector-driver-design.md §10): a device of 1.0's package is
-- "the 1.0 device 1201 (awol_projector)" ("a 1.0 device (awol_projector)" without a usable id); any other is
-- "device 1201 of this driver", or "another device of this driver" when the id names no device.
function M.family_device(id, file)
	local name = device_name(id)
	if is_v1(file) then
		return name and ("the 1.0 " .. name .. " (" .. M.V1_PACKAGE .. ")") or ("a 1.0 device (" .. M.V1_PACKAGE .. ")")
	end
	return (name or "another device") .. " of this driver"
end
local family_device = M.family_device

-- What the one found projector is when it is not an LTV-3500 Pro.
local function not_eligible_what(f)
	if f.class == "not_ltv" then
		return "not an AWOL LTV"
	elseif f.class == "other_model" or f.model ~= nil then
		return named(f.model) or "an LTV with no model name"
	end
	return "not eligible"
end

local STOPPED = "No address: identify the projector under Connections ▸ Network"

function M.find_status(f)
	f = type(f) == "table" and f or {}
	local kind, address = f.kind, ip(f.address, "an address")
	if kind == "looking" then
		return "No address yet: looking for the projector on the network"
	elseif kind == "none_found" then
		return "No address yet: no projector answered" .. at_or(f.at, " at ", "")
			.. " (it answers only while on, with PJLink switched on); "
			.. at_or(f.next_at, "searching again at ", "searching again later")
	elseif kind == "unchecked" then
		return "No address yet: a projector answered at " .. address .. " but could not be checked"
			.. paren(UNCHECKED[f.status] or UNCHECKED.busy) .. "; " .. at_or(f.next_at, "trying again at ", "trying again later")
	elseif kind == "capped" then
		return "No address yet: a projector at " .. address .. " was checked too often this hour; "
			.. at_or(f.next_at, "next try at ", "next try later")
	elseif kind == "password" then
		return "No address yet: a projector at " .. address .. " asks for a PJLink password and was not checked: "
			.. "type the address of this device's projector"
	elseif kind == "several" then
		return "No address: " .. (words.count(f.n, 2, 9999) or "several")
			.. " projectors answered; type the address of this one (see Found Projectors)"
	elseif kind == "claimed" then
		return "No address: the only projector found is controlled by "
			.. (device_name(f.device) or "another device of this driver")
			.. ((type(f.room) == "string" and f.room ~= "") and (" (" .. f.room .. ")") or "")
	elseif kind == "not_picked" then
		return "No address: a projector answered at " .. address
			.. ((type(f.model) == "string" and f.model ~= "") and (" (" .. f.model .. ")") or "")
			.. " but this driver does not pick it by itself (" .. not_picked_why(f)
			.. "); click Use This Address, or type the address"
	elseif kind == "not_eligible" and f.class == "outside" then
		return "No address: a projector answered at " .. address .. " but is outside this controller's network; "
			.. "type its address under Connections ▸ Network"
	elseif kind == "not_eligible" and f.class == "other_unit" then
		return "No address: a projector answered at " .. address .. " but is another unit, not this device's; type "
			.. "its address to use it"
	elseif kind == "not_eligible" then
		return "No address: a projector answered at " .. address .. " but is not an LTV-3500 Pro ("
			.. not_eligible_what(f) .. "); type its address to use it"
	elseif kind == "no_listener" and f.family then
		-- E4: Director may not say what address the other device has (a 1.0 device's, at the house's cutover), so
		-- nothing here depends on it; the advice is the yielded text's, neutral for the same reason. Hedged as
		-- udp_family is: a failed bind beside a device of the family may be another driver's doing (two devices of
		-- this driver and another vendor's projector driver on UDP 4352), so it never says flatly who holds the port
		return "No address: type this projector's address under Connections ▸ Network (another device of this "
			.. "driver family, or another driver, holds UDP 4352; if that device drives this same projector, clear its "
			.. "address first)"
	elseif kind == "no_listener" then
		return "No address: type the projector's address under Connections ▸ Network (searching needs UDP 4352, "
			.. "which another driver holds)"
	elseif kind == "yielded" then
		-- neutral: in a project with two projectors the other device works and keeps its address
		return "No address: type this projector's address under Connections ▸ Network (UDP 4352 is left to "
			.. family_device(f.device, f.package) .. ", which has an address; if it drives this same projector, "
			.. "clear its address first)"
	elseif kind == "override_missing" then
		return "No projector with MAC " .. short_mac(f.mac) .. " answered"
	end
	return STOPPED
end

-- A follow under way: the candidate is read before the address moves (section 10.6).
function M.following(address)
	return "Moving to " .. ip(address, "the new address") .. ": checking that it is the same projector"
end

-- The suffix of "Not answering as a projector at … since 14:02" while the address was changed by hand.
function M.pending_suffix(epoch)
	return " (the address was changed" .. at_or(epoch, " at ", "") .. "; not moved automatically)"
end

-- Last Action: the five address records and Use This Address -------------------------------------------

-- r = { cmd = "address", from = "driver", what, address, was, mac, at }: written by surface:address_outcome, not
-- command outcomes (outside AC1 and AC10, no event). `reapplied` (address-follow AF10(e), K3e): Composer's own copy
-- put `was` back right after the driver wrote `address`, and the driver wrote it once more.
function M.record_text(r, d)
	local what = r.what
	local address, was, mac = ip(r.address or d.address, "?"), ip(r.was or d.was, "?"), r.mac or d.mac
	if what == "adopted" then
		return "Found the projector at " .. address .. " (MAC " .. short_mac(mac)
			.. "; it was the only one that answered) and set the address"
	elseif what == "followed" then
		return "Followed the projector from " .. was .. " to " .. address
			.. " (MAC " .. short_mac(mac) .. ")"
	elseif what == "undone" then
		return "Not followed to " .. address .. ": the controller's ARP table does not show the projector "
			.. "there; the address is " .. was .. " again"
	elseif what == "edit" then
		return "Address changed to " .. address .. " (not moved automatically until the projector answers "
			.. "there)"
	elseif what == "forgotten" then
		return "Address changed to " .. address .. ": the projector found earlier (MAC " .. short_mac(mac)
			.. ") had not been used yet, so it was forgotten"
	elseif what == "reapplied" then
		return "The address was set back to " .. was .. " (by you, or by a saved copy of the project); the driver "
			.. "wrote " .. address .. " again"
	end
	return "Address: " .. tostring(what or r.result or "changed")
end

-- The action's own counted record (cmd "action"): "now 10.0.2.161 (was 10.0.2.160)", or "not done (<phrase>)".
-- Another device's claim names the device when the address module says which.
function M.use_text(r, d)
	if r.result == "landed" then
		return "Use This Address: now " .. ip(d.address, "the new address") .. paren(d.was and ("was " .. ip(d.was)))
	elseif r.reason == "claimed" and device_name(d.device) then
		return "Use This Address: not done (" .. device_name(d.device) .. " uses that address)"
	elseif r.result == "refused" or r.result == "failed" then
		return "Use This Address: not done" .. paren(phrase(r.reason) or "refused")
	end
	return nil
end

-- Found Projectors -------------------------------------------------------------------------------------

-- What follows the address and the MAC of one entry (address-follow section 6.2): its class (the finder's),
-- or, for an entry that is only marked, `this`. An entry not classified yet has no suffix.
local function found_suffix(item)
	local class = item.class
	if class == "this" or item.this then
		return " (this projector)"
	elseif class == "claimed" then
		return " (used by " .. (device_name(item.claimed_by) or "another device") .. ")"
	elseif class == "eligible" then
		return " (" .. ((type(item.model) == "string" and item.model ~= "") and item.model or "LTV-3500Pro")
			.. ", not used)"
	elseif class == "other_unit" then
		return " (another unit)"
	elseif class == "other_model" then
		return named(item.model) and (" (another LTV model: " .. item.model .. ")") or " (an LTV with no model name)"
	elseif class == "not_ltv" then
		return " (not an AWOL LTV)"
	elseif class == "outside" then
		return " (outside this network)"
	elseif class == "busy" then
		return " (PJLink busy: not checked)"
	elseif class == "password" then
		return " (password set: not checked)"
	elseif class == "unreachable" then
		return " (not answering on TCP)"
	end
	return ""
end
M.found_suffix = found_suffix

-- list = { { address | ip, mac, class, model, claimed_by, this }, ... } (the finder's list, this device's own
-- first), more = how many further answers the list dropped. The MAC is shown whole here: the dealer copies it.
function M.found(list, window_ms, more)
	local parts = {}
	for _, item in ipairs(type(list) == "table" and list or {}) do
		if type(item) == "table" then
			parts[#parts + 1] = tostring(item.address or item.ip) .. " " .. tostring(item.mac or "?") .. found_suffix(item)
		end
	end
	local n = words.count(more, 1, 99999)
	if #parts == 0 then
		return "No answers in " .. (words.seconds(window_ms or 5000) or "5 s")
	elseif n then
		parts[#parts + 1] = "and " .. n .. " more"
	end
	return table.concat(parts, SEP)
end

-- The other rows ---------------------------------------------------------------------------------------

-- Projector Address (AF28): the address, "(not moved automatically)" while a typed one waits for the stored
-- projector to answer there, `none` while armed and `none (stopped)` once the dealer cleared it.
function M.address_row(a)
	a = type(a) == "table" and a or {}
	if a.address == nil or a.address == "" then
		return a.stopped and "none (stopped)" or "none"
	end
	return tostring(a.address) .. (a.pending and " (not moved automatically)" or "")
end

-- Control Ports, the UDP part: `listening (last 21:02)`, `listening (hub for 2 devices; last 21:02)` (a hub for
-- two devices or more), `via device 1204 (last 21:02)`, `left to device 1201 of this driver, which has an address`
-- or `left to the 1.0 device 1201 (awol_projector), which has an address` (2.0, L2 (a), E3; neutral, since that
-- device may drive another projector), `held by another device of this driver family or another driver` (E4: the
-- bind failed while another device of the family is in the project; hedged as udp_family is, since another driver
-- may hold it all the same), `held by another driver`, `switched off (polling only)`, `not listening`, `off`.
-- udp = listener:status() (bound, receiving, role, hub, err, yielded) plus what rows.lua adds: yielded_package (the
-- file of the device the port is left to) and family (another device of the family is in the project);
-- devices = hub:info().devices, at = the epoch of the last datagram (nil: none yet).
function M.udp_text(udp, devices, at)
	if type(udp) ~= "table" then
		return "off"
	end
	local last = num.timestamp(at) and ("last " .. hhmm(at)) or nil
	if udp.bound then
		local parts = {}
		local n = words.count(devices, 2, 99999)
		-- a hub nobody subscribed to is the plain text of one device with its own port
		if udp.role == "hub" and n then
			parts[1] = "hub for " .. n .. " devices"
		end
		parts[#parts + 1] = last
		return "listening" .. paren(#parts > 0 and table.concat(parts, "; ") or nil)
	elseif udp.role == "subscriber" and udp.receiving then
		return "via " .. (udp.hub ~= nil and ("device " .. tostring(udp.hub)) or "another device") .. paren(last)
	elseif udp.yielded ~= nil then
		return "left to " .. family_device(udp.yielded, udp.yielded_package) .. ", which has an address"
	elseif udp.err == "switched off" then
		return "switched off (polling only)"
	elseif udp.err and udp.family then
		return "held by another device of this driver family or another driver"
	end
	return udp.err and "held by another driver" or "not listening"
end

return M

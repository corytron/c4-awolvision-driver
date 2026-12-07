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
--   address.pending_suffix(epoch) -> " (changed at 21:02)"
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
-- Beta 3 (G3, docs/projector-driver-design.md §11) and beta 4 (H4, §12): every text here fits Composer's field
-- (texts_reasons.WIDTH, 40 characters, and FIELD) with an address of 15 characters, a device id of 5 digits and its
-- other fields at their longest (a room or a model as a name, texts_reasons.name); a part that is only useful (why
-- one eligible projector was not taken, a device's room, the MAC of a found projector) is added when it fits. What a
-- short text means, and the advice it once carried, is in the manual's tables.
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
--                                                "build_not_measured" | "write_refused" | "arp_unconfirmed" (the
--                                                finder's and the address module's keys); version is the controller
--                                                software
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
--   override_missing mac                         the typed MAC Override answered nowhere (address-follow DS5 and
--                                                6.3)
--   (anything else, or none)                     "No address: Connections ▸ Network"
--
-- Pure: no C4 call, no state between calls (layer: texts_reasons <- this file).

local num = require("common.num")
local words = require("projector.texts_reasons")

local M = {}

local hhmm, short_mac, phrase, clip = words.hhmm, words.short_mac, words.phrase, words.clip
local name_of = words.name
local ip = words.address
local SEP = words.SEP

-- An address in a text: an IPv4 address is 15 characters at most; anything longer is cut there.
local function addr15(value, fallback)
	local text = ip(value, fallback)
	return text and clip(text, 15) or text
end

-- `text` .. `extra` when the row still fits, else `text` alone (a Last Action line counts its time, "HH:MM ").
local function plus(text, extra, timed)
	if type(extra) ~= "string" or extra == "" then
		return text
	end
	return words.fits((timed and "00:00 " or "") .. text .. extra) and (text .. extra) or text
end

-- Attention items that are templates (section 10.6), each at most 40 characters with its fields at their longest
-- (H4); the manual's Attention table gives the rest of the advice, and the log each item's fields. {in_room} is
-- optional: texts.lua leaves it out when the line would not fit.
M.ATTENTION = {
	moved = "Now at {address}? {why}",
	-- with several answers no surface holds a whole MAC (Found Projectors lists their addresses): the address it is
	several_found = "{n} projectors found: type its IP",
	flapping = "{n} moves/hour: reserve IP (to {time})",
	follow_failed = "Not followed to {address}: no ARP",
	-- Use This Projector takes the MAC at the bound address, not at {address}: the address is typed first (the beta 3
	-- review); the condition, that it replaced this projector, is the manual's
	other_unit = "Other LTV at {address}: type it",
	wifi_offer = "Other interface at {address}",
	udp_taken = "UDP 4352 held by another driver",
	-- 2.0 (docs/projector-driver-design.md L4, L3): another device of the family on this projector (read only: the
	-- driver never changes that device), and a device whose proxy is not the one this package drives, with
	-- {way_back}, the package that carries it. {device} is the device in M.family_device's words, from the item's
	-- device (its id) and package (its file): beta 2's E3 names a 1.0 device by its release, "1.0 device 1201"
	also_controlled = "{device}{in_room} runs it too: clear one",
	-- `udp_taken` while another device of the family exists (the cutover: a 1.0 device holds the port until it is
	-- deleted, L2 (c)); the device named is the family's first, which may be the one that holds it (hence the "?")
	udp_family = "UDP 4352 held by {device}?",
	wrong_proxy = "Wrong proxy: use {way_back}",
}

-- The clauses of `moved`'s {why}: templates of their own, short enough for it (13 characters at most; one the caller
-- already worded is cut to 10, texts.lua's FIELDS.why).
M.WHY = {
	pending = "changed {time}",
	outside = "outside /24",
	flapping = "flapping",
	address_switched_off = "Follow is Off",
	build_not_measured = "not measured",
	write_refused = "write refused",
	-- docs/follow-enable-design.md §2.4 G-10 (AF10 (d) at run time): two follows in a row ARP did not confirm stopped the
	-- automatic writes for the run; the click still works
	arp_unconfirmed = "ARP failed",
}
M.WHY_UNKNOWN = "held back"

-- The template of one clause; a key nobody describes gets a plain clause, never the key.
function M.why_template(key)
	return M.WHY[key] or M.WHY_UNKNOWN
end

-- Status -----------------------------------------------------------------------------------------------

local function at_or(epoch, before, none)
	return num.timestamp(epoch) and (before .. hhmm(epoch)) or none
end

-- What a read that could not decide says, from the finder's read status.
local UNCHECKED = { busy = "busy", unreachable = "silent", not_pjlink = "not PJLink" }

-- Why one eligible projector is not taken by itself (14 characters at most): section 10.6's other_devices, password
-- and automatic finding off on this controller software (adopt_off and build_not_measured), and this file's
-- devices_unknown, unresolved, write_refused and arp_unconfirmed (follow-enable G-10: ARP failed twice this run); the
-- manual's Status table says what each means.
local NOT_PICKED = {
	other_devices = "other devices",
	devices_unknown = "devices unread",
	password = "password seen",
	unresolved = "unchecked",
	write_refused = "write refused",
	arp_unconfirmed = "ARP failed",
}

function M.not_picked_why(f)
	-- adopt_off, build_not_measured and any other gate: automatic finding is off on this software until measured
	return NOT_PICKED[type(f) == "table" and f.why or ""] or "not on this OS"
end

-- A model name that is one: the bare family name `LTV` is not (the finder's "an LTV with no model name").
local function named(model, n)
	return (type(model) == "string" and model ~= "" and model ~= "LTV") and name_of(model, n or 16) or nil
end

-- "device 1204": the Control4 device that holds an address (an id is a whole number, or the text of one). Anything
-- else names no device, and the caller says "another device" instead. A device id has 5 digits at most in a project;
-- a longer one is cut.
local function device_name(id)
	local n = words.count(id, 1, 999999999)
	return n and ("device " .. clip(n, 5)) or nil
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

-- A device of this driver's family (beta 2's E3, docs/projector-driver-design.md §10, shortened by G3, §11): a device
-- of 1.0's package is "1.0 device 1201" ("a 1.0 device" without a usable id; the manual says it is a device of
-- awol_projector.c4z); any other is "device 1201", or "another device" when the id names no device.
function M.family_device(id, file)
	local name = device_name(id)
	if is_v1(file) then
		return name and ("1.0 " .. name) or "a 1.0 device"
	end
	return name or "another device"
end
local family_device = M.family_device

-- What the one found projector is when it is not an LTV-3500 Pro (14 characters at most).
local function not_eligible_what(f)
	if f.class == "not_ltv" then
		return "not an AWOL LTV"
	elseif f.class == "other_model" or f.model ~= nil then
		return named(f.model, 14) or "an unnamed LTV"
	end
	return "not eligible"
end

local STOPPED = "No address: Connections ▸ Network"
local TYPE_IT = "No address: type it"

function M.find_status(f)
	f = type(f) == "table" and f or {}
	local kind, address = f.kind, addr15(f.address, "an address")
	if kind == "looking" then
		return "No address: searching the network"
	elseif kind == "none_found" then
		return "None found" .. at_or(f.at, " ", "") .. "; " .. at_or(f.next_at, "next search ", "searching later")
	elseif kind == "unchecked" then
		return address .. " " .. (UNCHECKED[f.status] or UNCHECKED.busy) .. "; " .. at_or(f.next_at, "retry ", "retry later")
	elseif kind == "capped" then
		return address .. " capped; " .. at_or(f.next_at, "retry ", "retry later")
	elseif kind == "password" then
		return address .. " has a password: type it"
	elseif kind == "several" then
		return (words.count(f.n, 2, 9999) or "Several") .. " projectors found: type its IP"
	elseif kind == "claimed" then
		local room = (type(f.room) == "string" and f.room ~= "") and (" (" .. name_of(f.room, 14) .. ")") or nil
		return plus("Used by " .. (device_name(f.device) or "another device"), room)
	elseif kind == "not_picked" then
		-- H4: the action; why it was not taken by itself is the log's (status_log, not_picked_why)
		return address .. ": Use This Address"
	elseif kind == "not_eligible" and f.class == "outside" then
		return plus(address .. ": other subnet", ", type IP")
	elseif kind == "not_eligible" and f.class == "other_unit" then
		return plus(address .. ": other unit", ", type IP")
	elseif kind == "not_eligible" then
		return plus(address .. ": " .. not_eligible_what(f), ", type IP")
	elseif kind == "no_listener" and f.family then
		-- E4: Director may not say what address the other device has (a 1.0 device's, at the house's cutover), so
		-- nothing here depends on it; Attention names the device of the family that may hold UDP 4352 (udp_family),
		-- hedged: two devices of this driver and another vendor's projector driver may all want the port
		return TYPE_IT .. " (see Attention)"
	elseif kind == "no_listener" then
		return TYPE_IT .. " (UDP 4352 held)"
	elseif kind == "yielded" then
		-- neutral: in a project with two projectors the other device works and keeps its address
		return "UDP left to " .. family_device(f.device, f.package) .. ": type IP"
	elseif kind == "override_missing" then
		return "No projector with MAC " .. short_mac(f.mac) .. " seen"
	end
	return STOPPED
end

-- A follow under way: the candidate is read before the address moves (section 10.6).
function M.following(address)
	return "Moving to " .. addr15(address, "new address") .. ", checking"
end

-- The suffix of "Not answering since 14:02" while the address was changed on the Network page and is not moved
-- automatically (H4: the time of the change is the log's). "Changed", never "typed": the driver cannot tell a typed
-- address from an older saved copy.
function M.pending_suffix()
	return "; IP changed"
end

-- Last Action: the five address records and Use This Address -------------------------------------------

-- r = { cmd = "address", from = "driver", what, address, was, mac, at }: written by surface:address_outcome, not
-- command outcomes (outside AC1 and AC10, no event). `reapplied` (address-follow AF10(e), K3e): Composer's own copy
-- put `was` back right after the driver wrote `address`, and the driver wrote it once more. The manual's Last Action
-- table says what each means; the log line of each record says it in full (address_log).
function M.record_text(r, d)
	local what = r.what
	local address, mac = addr15(r.address or d.address, "?"), r.mac or d.mac
	if what == "adopted" then
		return plus("Found at " .. address, ", " .. short_mac(mac), true)
	elseif what == "followed" then
		return "Followed to " .. address
	elseif what == "undone" then
		return "Kept " .. addr15(r.was or d.was, "?") .. " (no ARP)"
	elseif what == "edit" then
		return "Address now " .. address
	elseif what == "forgotten" then
		return "New address; forgot " .. short_mac(mac)
	elseif what == "reapplied" then
		return "Wrote " .. address .. " again"
	end
	return "Address: " .. name_of(what or r.result or "changed", 14)
end

-- The same address record in full, for the log line (every address and the MAC whole).
function M.record_log(r, d)
	r, d = type(r) == "table" and r or {}, type(d) == "table" and d or {}
	return string.format("address %s: %s (was %s, MAC %s)", tostring(r.what), tostring(r.address or d.address),
		tostring(r.was or d.was), tostring(r.mac or d.mac))
end

-- The action's own counted record (cmd "action"): "now 10.0.2.161, was 10.0.2.160", or the reason it was not done.
-- Another device's claim names the device when the address module says which.
function M.use_text(r, d)
	if r.result == "landed" then
		return plus("Use Address: " .. addr15(d.address, "new address"), d.was and (", was " .. addr15(d.was)), true)
	elseif r.reason == "claimed" and device_name(d.device) then
		return "Use Address: " .. device_name(d.device) .. " has it"
	elseif r.result == "refused" or r.result == "failed" then
		return "Use Address: " .. (phrase(r.reason) or "not done")
	end
	return nil
end

-- Found Projectors -------------------------------------------------------------------------------------

-- The word that follows the address of one entry (address-follow section 6.2): its class (the finder's), or, for an
-- entry that is only marked, `this`. An entry not classified yet has no word.
local function found_word(item)
	local class = item.class
	if class == "this" or item.this then
		return "this"
	elseif class == "claimed" then
		return device_name(item.claimed_by) or "claimed"
	elseif class == "eligible" then
		return "free"
	elseif class == "other_unit" then
		return "other unit"
	elseif class == "other_model" then
		return "other model"
	elseif class == "not_ltv" then
		return "not LTV"
	elseif class == "outside" then
		return "outside"
	elseif class == "busy" then
		return "busy"
	elseif class == "password" then
		return "password"
	elseif class == "unreachable" then
		return "silent"
	end
	return nil
end
M.found_word = found_word

local function found_suffix(item)
	local word = found_word(item)
	return word and (" (" .. word .. ")") or ""
end
M.found_suffix = found_suffix

-- list = { { address | ip, mac, class, model, claimed_by, this }, ... } (the finder's list, this device's own
-- first), more = how many further answers the list dropped. One answer: its address, its MAC (whole when it fits, for
-- the dealer to copy, else its last two octets), its model when it has one, else its word. Several: their addresses
-- and a word each, as many as fit, then "+N more" (the Lua log and the Find Projector line of a search list them
-- all, found_log).
function M.found(list, window_ms, more)
	local items = {}
	for _, item in ipairs(type(list) == "table" and list or {}) do
		if type(item) == "table" then
			items[#items + 1] = item
		end
	end
	local dropped = words.count(more, 1, 99999) or 0
	if #items == 0 then
		return "No answers in " .. (words.seconds(window_ms or 5000) or "5 s")
	elseif #items == 1 and dropped == 0 then
		local item = items[1]
		local where = addr15(item.address or item.ip, "?")
		local word = found_word(item)
		if item.class == "eligible" or item.class == "other_model" then
			word = named(item.model, 14) or word
		end
		local tail = word and (" " .. word) or ""
		local mac = clip(item.mac or "?", 17)
		if words.fits(where .. " " .. mac .. tail) then
			return where .. " " .. mac .. tail
		end
		return plus(where .. " " .. short_mac(item.mac), tail)
	end
	local parts = {}
	for i, item in ipairs(items) do
		parts[i] = addr15(item.address or item.ip, "?") .. found_suffix(item)
	end
	local n = #parts
	for k = n, 1, -1 do
		local left = n - k + dropped
		local text = table.concat(parts, SEP, 1, k) .. (left > 0 and (" +" .. left .. " more") or "")
		if words.fits(text) then
			return text
		end
	end
	return parts[1]
end

-- Every answer in full, for the log: address, MAC, class and model.
function M.found_log(list, more)
	local out = {}
	for _, item in ipairs(type(list) == "table" and list or {}) do
		if type(item) == "table" then
			out[#out + 1] = string.format("%s %s %s%s", tostring(item.address or item.ip), tostring(item.mac),
				tostring(item.class or "unclassified"), item.model and (" " .. tostring(item.model)) or "")
		end
	end
	local dropped = words.count(more, 1, 99999)
	return "Found Projectors: " .. (#out > 0 and table.concat(out, " | ") or "none")
		.. (dropped and (" | +" .. dropped .. " not listed") or "")
end

-- The other rows ---------------------------------------------------------------------------------------

-- Projector Address (AF28): the address, "(not followed)" while a typed one waits for the stored projector to answer
-- there, `none` while armed and `none (stopped)` once the dealer cleared it. The same words as projector/address.lua
-- writes to the row itself.
M.NOT_FOLLOWED = " (not followed)"
function M.address_row(a)
	a = type(a) == "table" and a or {}
	if a.address == nil or a.address == "" then
		return a.stopped and "none (stopped)" or "none"
	end
	return tostring(a.address) .. (a.pending and M.NOT_FOLLOWED or "")
end

-- Control Ports, the UDP part (H4: one word of at most 6, narrow enough that the row of the widest port words still
-- fits FIELD): `hub` (this device's socket serves two devices or more), `listen` (its own socket), `relay` (a device
-- behind the hub), `left` (2.0, L2 (a): the port is left to a device of the family that has an address), `held` (E4:
-- the bind failed while another device of the family is in the project; that device or another driver holds it),
-- `taken` (another driver holds it), `off` (switched off, or no listener),
-- `none` (not listening). The device ids and the time of the last datagram go to the log (udp_log). udp =
-- listener:status() (bound, receiving, role, hub, err, yielded) plus what rows.lua adds: yielded_package and family;
-- devices = hub:info().devices.
function M.udp_text(udp, devices)
	if type(udp) ~= "table" then
		return "off"
	end
	if udp.bound then
		-- a hub nobody subscribed to is the plain text of one device with its own port
		return (udp.role == "hub" and words.count(devices, 2, 99999)) and "hub" or "listen"
	elseif udp.role == "subscriber" and udp.receiving then
		return "relay"
	elseif udp.yielded ~= nil then
		return "left"
	elseif udp.err == "switched off" then
		return "off"
	elseif udp.err and udp.family then
		return "held"
	end
	return udp.err and "taken" or "none"
end

-- The UDP part in full, for the log: the hub and its devices, the device behind it, the device the port is left to,
-- the error, and the last datagram's time (`at`, an epoch).
function M.udp_log(udp, devices, at)
	if type(udp) ~= "table" then
		return "UDP 4352: no listener"
	end
	local last = num.timestamp(at) and (", last datagram " .. hhmm(at)) or ", no datagram yet"
	if udp.bound then
		local n = words.count(devices, 2, 99999)
		return "UDP 4352: " .. ((udp.role == "hub" and n) and ("hub for " .. n .. " devices") or "listening") .. last
	elseif udp.role == "subscriber" and udp.receiving then
		return "UDP 4352: via the hub, device " .. tostring(udp.hub or "?") .. last
	elseif udp.yielded ~= nil then
		return "UDP 4352: left to " .. family_device(udp.yielded, udp.yielded_package)
	end
	return "UDP 4352: not listening" .. (udp.err and (" (" .. tostring(udp.err)
		.. (udp.family and "; another device of the family is in the project" or "") .. ")") or "")
end

return M

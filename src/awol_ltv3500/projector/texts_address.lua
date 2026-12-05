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
-- Beta 3 (G3, docs/projector-driver-design.md §11): every text here fits Composer's field (texts_reasons.WIDTH and
-- FIELD) with an address of 15 characters, a device id of 5 digits and its other fields at their longest (a room or
-- a model as a name, texts_reasons.name); what a short text means, and the advice it once carried, is in the
-- manual's tables.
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

local hhmm, short_mac, phrase, paren, clip = words.hhmm, words.short_mac, words.phrase, words.paren, words.clip
local name_of = words.name
local ip = words.address
local SEP = words.SEP

-- An address in a text: an IPv4 address is 15 characters at most; anything longer is cut there.
local function addr15(value, fallback)
	local text = ip(value, fallback)
	return text and clip(text, 15) or text
end

-- Attention items that are templates (section 10.6). `moved` is rewritten (it now means: announced, not
-- verified, held back) and `udp_taken` changed; the other five are new. Beta 3 (G3): each fits Composer's field
-- with its fields at their longest; the manual's Attention table gives the rest of the advice.
M.ATTENTION = {
	moved = "Moved to {address}? Use This Address ({why})",
	-- with several answers no surface holds a whole MAC (Found Projectors lists their addresses): the address it is
	several_found = "{n} projectors found: type this one's address",
	flapping = "Moved {n} times in an hour: reserve its address (paused to {time})",
	follow_failed = "Not followed to {address}: ARP shows no {seen} there",
	-- Use This Projector takes the MAC at the bound address, not at {address}: the address is typed first (the beta 3
	-- review); the condition, that it replaced this projector, is the manual's
	other_unit = "Another LTV at {address}: type it, then Use This Projector",
	wifi_offer = "Other interface at {address} ({seen}): Use This Address?",
	udp_taken = "UDP 4352 held by another driver: no instant updates or finding",
	-- 2.0 (docs/projector-driver-design.md L4, L3): another device of the family on this projector (read only: the
	-- driver never changes that device): one on this device's address, the only match for a 1.0 device, or, only
	-- while the hub is on (SHARE_UDP), a 2.0 device on its MAC; and a device whose proxy is not the one this package
	-- drives, with {way_back}, the package that carries it. {device} is the device in M.family_device's words, from
	-- the item's device (its id) and package (its file): beta 2's E3 names a 1.0 device by its release, "1.0 device
	-- 1201"; {in_room} is " in <room>", or nothing for no room
	also_controlled = "Also run by {device}{in_room}: clear one address",
	-- `udp_taken` while another device of the family exists (the cutover: a 1.0 device holds the port until it is
	-- deleted, L2 (c)); the device named is the family's first, which may be the one that holds it
	udp_family = "UDP 4352 held by {device} or another driver; retrying",
	wrong_proxy = "Wrong proxy ({proxy}): update back to {way_back}",
}

-- The clauses of `moved`'s {why}: templates of their own, short enough for it (18 characters at most).
M.WHY = {
	pending = "changed at {time}",
	outside = "outside the /24",
	flapping = "{n} moves an hour",
	address_switched_off = "Follow is Off",
	build_not_measured = "not measured here",
	write_refused = "write refused",
}
M.WHY_UNKNOWN = "unknown reason"

-- The template of one clause; a key nobody describes gets a plain clause, never the key.
function M.why_template(key)
	return M.WHY[key] or M.WHY_UNKNOWN
end

-- Status -----------------------------------------------------------------------------------------------

local function at_or(epoch, before, none)
	return num.timestamp(epoch) and (before .. hhmm(epoch)) or none
end

-- What a read that could not decide says, from the finder's read status.
local UNCHECKED = { busy = "PJLink busy", unreachable = "silent", not_pjlink = "not PJLink" }

-- Why one eligible projector is not taken by itself (14 characters at most): section 10.6's other_devices, password
-- and automatic finding off on this controller software (adopt_off and build_not_measured), and this file's
-- devices_unknown, unresolved and write_refused; the manual's Status table says what each means.
local NOT_PICKED = {
	other_devices = "other devices",
	devices_unknown = "devices unread",
	password = "password seen",
	unresolved = "unchecked",
	write_refused = "write refused",
}

local function not_picked_why(f)
	-- adopt_off, build_not_measured and any other gate: automatic finding is off on this software until measured
	return NOT_PICKED[f.why] or "not on this OS"
end

-- A model name that is one: the bare family name `LTV` is not (the finder's "an LTV with no model name").
local function named(model)
	return (type(model) == "string" and model ~= "" and model ~= "LTV") and name_of(model, 16) or nil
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

-- What the one found projector is when it is not an LTV-3500 Pro (16 characters at most).
local function not_eligible_what(f)
	if f.class == "not_ltv" then
		return "not an AWOL LTV"
	elseif f.class == "other_model" or f.model ~= nil then
		return named(f.model) or "an unnamed LTV"
	end
	return "not eligible"
end

local STOPPED = "No address: identify the projector under Connections ▸ Network"
local TYPE_IT = "No address: type it in Connections ▸ Network"

function M.find_status(f)
	f = type(f) == "table" and f or {}
	local kind, address = f.kind, addr15(f.address, "an address")
	if kind == "looking" then
		return "No address yet: looking for the projector on the network"
	elseif kind == "none_found" then
		return "No address yet: none answered" .. at_or(f.at, " at ", "") .. "; "
			.. at_or(f.next_at, "searching again ", "searching again later")
	elseif kind == "unchecked" then
		return "No address: " .. address .. " unchecked (" .. (UNCHECKED[f.status] or UNCHECKED.busy) .. "), "
			.. at_or(f.next_at, "retry ", "retry later")
	elseif kind == "capped" then
		return "No address: " .. address .. " checked too often; " .. at_or(f.next_at, "retry ", "retry later")
	elseif kind == "password" then
		return "No address: " .. address .. " asks for a password; type the address"
	elseif kind == "several" then
		return "No address: " .. (words.count(f.n, 2, 9999) or "several")
			.. " projectors answered; type this one's address"
	elseif kind == "claimed" then
		return "No address: one found, used by " .. (device_name(f.device) or "another device")
			.. ((type(f.room) == "string" and f.room ~= "") and (" (" .. name_of(f.room, 14) .. ")") or "")
	elseif kind == "not_picked" then
		return "No address: Use This Address for " .. address .. " (" .. not_picked_why(f) .. ")"
	elseif kind == "not_eligible" and f.class == "outside" then
		return "No address: " .. address .. " on another network; type its address"
	elseif kind == "not_eligible" and f.class == "other_unit" then
		return "No address: " .. address .. " is another unit; type its address"
	elseif kind == "not_eligible" then
		return "No address: " .. address .. " is " .. not_eligible_what(f) .. "; type its address"
	elseif kind == "no_listener" and f.family then
		-- E4: Director may not say what address the other device has (a 1.0 device's, at the house's cutover), so
		-- nothing here depends on it; Attention names the device of the family that may hold UDP 4352 (udp_family),
		-- hedged: two devices of this driver and another vendor's projector driver may all want the port
		return TYPE_IT .. " (see Attention)"
	elseif kind == "no_listener" then
		return TYPE_IT .. " (UDP 4352 held)"
	elseif kind == "yielded" then
		-- neutral: in a project with two projectors the other device works and keeps its address
		return "No address: UDP 4352 left to " .. family_device(f.device, f.package) .. "; type the address"
	elseif kind == "override_missing" then
		return "No projector with MAC " .. short_mac(f.mac) .. " answered"
	end
	return STOPPED
end

-- A follow under way: the candidate is read before the address moves (section 10.6).
function M.following(address)
	return "Moving to " .. addr15(address, "the new address") .. ": checking it is the same projector"
end

-- The suffix of "Not answering at … since 14:02" while the address was changed on the Network page and is not moved
-- automatically. "Changed", never "typed": the driver cannot tell a typed address from an older saved copy.
function M.pending_suffix(epoch)
	return " (changed" .. at_or(epoch, " at ", "") .. ")"
end

-- Last Action: the five address records and Use This Address -------------------------------------------

-- r = { cmd = "address", from = "driver", what, address, was, mac, at }: written by surface:address_outcome, not
-- command outcomes (outside AC1 and AC10, no event). `reapplied` (address-follow AF10(e), K3e): Composer's own copy
-- put `was` back right after the driver wrote `address`, and the driver wrote it once more. The manual's Last Action
-- table says what each means; the log line of each record says it in full.
function M.record_text(r, d)
	local what = r.what
	local address, was, mac = addr15(r.address or d.address, "?"), addr15(r.was or d.was, "?"), r.mac or d.mac
	if what == "adopted" then
		return "Projector found at " .. address .. " (" .. short_mac(mac) .. "): address set"
	elseif what == "followed" then
		return "Followed from " .. was .. " to " .. address .. " (" .. short_mac(mac) .. ")"
	elseif what == "undone" then
		return "Kept " .. was .. ", not " .. address .. " (no ARP match)"
	elseif what == "edit" then
		return "Address changed to " .. address
	elseif what == "forgotten" then
		return "Address changed to " .. address .. "; " .. short_mac(mac) .. " forgotten"
	elseif what == "reapplied" then
		return "Set back to " .. was .. "; wrote " .. address .. " again"
	end
	return "Address: " .. clip(what or r.result or "changed", 20)
end

-- The action's own counted record (cmd "action"): "now 10.0.2.161 (was 10.0.2.160)", or the reason it was not done.
-- Another device's claim names the device when the address module says which.
function M.use_text(r, d)
	if r.result == "landed" then
		return "Use This Address: now " .. addr15(d.address, "the new address")
			.. paren(d.was and ("was " .. addr15(d.was)))
	elseif r.reason == "claimed" and device_name(d.device) then
		return "Use This Address: " .. device_name(d.device) .. " uses it"
	elseif r.result == "refused" or r.result == "failed" then
		return "Use This Address: " .. (phrase(r.reason) or "not done")
	end
	return nil
end

-- Found Projectors -------------------------------------------------------------------------------------

-- What follows the address and the MAC of one entry (address-follow section 6.2): its class (the finder's),
-- or, for an entry that is only marked, `this`. An entry not classified yet has no suffix. `short` is the word of an
-- entry in a list of several, where the MAC is left out.
local function found_word(item, short)
	local class = item.class
	if class == "this" or item.this then
		return short and "this" or "this projector"
	elseif class == "claimed" then
		local name = device_name(item.claimed_by)
		return short and (name or "claimed") or ("used by " .. (name or "another device"))
	elseif class == "eligible" then
		return short and "free" or (((type(item.model) == "string" and item.model ~= "") and name_of(item.model, 16)
			or "LTV-3500Pro") .. ", not used")
	elseif class == "other_unit" then
		return short and "other unit" or "another unit"
	elseif class == "other_model" then
		return short and "other model" or (named(item.model) and ("model " .. named(item.model)) or "LTV, no model name")
	elseif class == "not_ltv" then
		return short and "not LTV" or "not an AWOL LTV"
	elseif class == "outside" then
		return short and "outside" or "outside this network"
	elseif class == "busy" then
		return short and "busy" or "PJLink busy: not checked"
	elseif class == "password" then
		return short and "password" or "password set: not checked"
	elseif class == "unreachable" then
		return short and "silent" or "not answering on TCP"
	end
	return nil
end

local function found_suffix(item)
	return paren(found_word(item, false))
end
M.found_suffix = found_suffix

-- list = { { address | ip, mac, class, model, claimed_by, this }, ... } (the finder's list, this device's own
-- first), more = how many further answers the list dropped. One answer is shown whole, its MAC with it (the dealer
-- copies it); several as their addresses and a word each, as many as fit, then "+N more" (the Lua log and the Find
-- Projector line of a search list them all).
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
		return addr15(item.address or item.ip, "?") .. " " .. clip(item.mac or "?", 17) .. found_suffix(item)
	end
	local parts = {}
	for i, item in ipairs(items) do
		parts[i] = addr15(item.address or item.ip, "?") .. paren(found_word(item, true))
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

-- The other rows ---------------------------------------------------------------------------------------

-- Projector Address (AF28): the address, "(not moved automatically)" while a typed one waits for the stored
-- projector to answer there, `none` while armed and `none (stopped)` once the dealer cleared it. The same words as
-- projector/address.lua writes to the row itself.
function M.address_row(a)
	a = type(a) == "table" and a or {}
	if a.address == nil or a.address == "" then
		return a.stopped and "none (stopped)" or "none"
	end
	return tostring(a.address) .. (a.pending and " (not moved automatically)" or "")
end

-- Control Ports, the UDP part (16 characters at most, G3): `listening`, `listening, 21:02` (the last datagram),
-- `hub of 2, 21:02` (a hub for two devices or more), `via 1204, 21:02` (a device behind the hub 1204), `left to 1201`
-- (2.0, L2 (a): the port is left to device 1201 of the family, which has an address; neutral, since that device may
-- drive another projector), `held (family?)` (E4: the bind failed while another device of the family is in the
-- project; that device or another driver holds it), `held elsewhere` (another driver), `off, polling` (switched off),
-- `not listening`, `off`. udp = listener:status() (bound, receiving, role, hub, err, yielded) plus what rows.lua adds:
-- yielded_package and family; devices = hub:info().devices, at = the epoch of the last datagram (nil: none yet).
function M.udp_text(udp, devices, at)
	if type(udp) ~= "table" then
		return "off"
	end
	local last = num.timestamp(at) and hhmm(at) or nil
	if udp.bound then
		local n = words.count(devices, 2, 99999)
		-- a hub nobody subscribed to is the plain text of one device with its own port
		local head = (udp.role == "hub" and n) and ("hub of " .. (n > 9 and "9+" or n)) or "listening"
		return head .. (last and (", " .. last) or "")
	elseif udp.role == "subscriber" and udp.receiving then
		local hub = udp.hub ~= nil and words.count(udp.hub, 1, 999999999)
		return "via " .. (hub and clip(hub, 5) or "hub") .. (last and (", " .. last) or "")
	elseif udp.yielded ~= nil then
		local id = words.count(udp.yielded, 1, 999999999)
		return "left to " .. (id and clip(id, 5) or "a device")
	elseif udp.err == "switched off" then
		return "off, polling"
	elseif udp.err and udp.family then
		return "held (family?)"
	end
	return udp.err and "held elsewhere" or "not listening"
end

return M

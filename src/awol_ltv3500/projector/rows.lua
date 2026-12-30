-- The computed rows of Composer: Status, Attention and Control Ports, from
-- what the running objects report (docs/v1-design.md sections 10.1, 10.3,
-- 10.4 and 10.6; V61, V62). Moved out of driver.lua (wave 0's pure move);
-- agent P11 owns it from there: the address Status states, the address
-- Attention items and Control Ports' UDP part for the hub (V46, V49).
--
-- Pure: every function takes the context the driver builds,
--   { O = objects, S = driver state, A = attention flags,
--     address = function, now = function, epoch = function }
-- and reads nothing else; no C4 call, no state of its own. The objects it
-- reads, each optional and read under pcall, so that a driver without one of
-- them behaves as v1 did:
--   O.power:state()          O.identity:info()        O.transport:health(name)
--   O.inputs:current()       O.listener:status()
--   O.address:info()         address-follow section 12.3 and the fields address.lua adds:
--                            state, address, switch, listening, offer = { address, mac, why, typed, time, n },
--                            wrote, pending, flapping_until, discovery = { kind, why, value, count },
--                            candidate = { address, status, next_at }, follow_failed = { address, seen,
--                            until_epoch }, other_unit = { address, mac }, searched_at and next_search_at
--                            (epochs); the finder's entries inside discovery carry next_at and retry_at on the
--                            monotonic clock of ctx.now
--   O.hub:role()             "hub" | "subscriber" | "none", hub id; O.hub:info().devices when present
-- ctx.S.os_version (optional) is the controller's software version, for the one Status row that names it;
-- ctx.config (optional) replaces projector/config.lua. Since 2.0 (docs/projector-driver-design.md L2 to L4):
-- ctx.S.guard = family:proxy_check() (its `proxy` set when this package must not drive the device), ctx.S.also =
-- family:also() (the other devices of the family on this projector: by address, the only match for a 1.0 device;
-- by MAC too only while the hub is on, SHARE_UDP), ctx.S.siblings (the ids of the family's other
-- devices, for the UDP item) and listener:status().yielded. Beta 2 (docs/projector-driver-design.md §10):
-- ctx.S.sibling_files (each other device's file, by id), so a 1.0 device is named by its package wherever a row
-- names a family device (E3); and while another device of the family is in the project, a bind that failed is said
-- to be that family's, whatever Director reports of the other device's address (E4: Status's no_listener with
-- `family`, Control Ports' `family`).
--
-- The words are texts.lua's (texts_address.lua): these functions decide which row applies and hand over the
-- fields the templates name, so that the same state is always said the same way.
--
--   rows.status(ctx)     -> s, for sf:status(s) = texts.status(s). s is texts.status's table (section 10.1)
--                           plus report_at (the epoch the proxy ON will go, power-timing section 10.3) and,
--                           where the address module decides the words (section 10.6): find (a device with no
--                           address that is armed: texts_address's find_status table, a `kind` and its fields,
--                           times as epochs), following (the address a follow is moving to) and changed_at
--                           (the epoch of the address the dealer changed while the projector is not answering)
--   rows.attention(ctx)  -> items, for sf:attention(items): { key = ..., <placeholder fields> } in order.
--                           The fields are named for the placeholders of the section 10.6 templates: address,
--                           was, typed, seen, stored (as they are), n (a count), time (an epoch) and why (the
--                           address module's key: pending, outside, flapping, address_switched_off,
--                           build_not_measured, write_refused or arp_unconfirmed)
--   rows.ports(ctx)      -> the Control Ports text; the UDP part says "hub for N devices" and "via device N"
--   rows.found(ctx)      -> the Found Projectors text from the finder's list in address:info(), for sf:found(text);
--                           nil (sf:found leaves the row as it is) until a search has run to its end: with an empty
--                           list, a search that is under way, that was refused (the listener's gap or cap) or that
--                           could not be sent (nothing hears UDP 4352) says nothing. The same words as the Find
--                           Projector action writes for the same list
--   rows.next_change(ctx) -> the epoch, after now, at which a row changes by the clock alone (the flap guard ends,
--                           a refused follow's notice ends, the next search falls due), or nil; for a one-shot
--                           refresh of the driver, because rows keep no timer. An announcement's own expiry
--                           (OFFER_MS) is not in it: address:info().offer does not carry when it was heard
--
-- What no longer feeds Attention: identity's `moved` (address-follow AF16). An automatic follow raises no
-- item; `moved` now means "announced, not verified, held back" and comes from the address module's offer.

local texts = require("projector.texts")

local M = {}

-- Reads ------------------------------------------------------------------------------------

-- A method of an object that may be absent, under pcall: the answer, or nil.
local function ask(obj, method, ...)
	if type(obj) ~= "table" or type(obj[method]) ~= "function" then
		return nil
	end
	local ok, a, b = pcall(obj[method], obj, ...)
	if ok then
		return a, b
	end
	return nil
end

local function table_or_nil(v)
	return type(v) == "table" and v or nil
end

local function address_info(ctx)
	return table_or_nil(ask(ctx.O.address, "info"))
end

-- A listener that can hear UDP 4352: its own socket, or the hub's forwards (section 8.5).
local function hears(ls)
	if ls.receiving ~= nil then
		return ls.receiving == true
	end
	return ls.bound == true
end

local function listener_status(ctx)
	return table_or_nil(ask(ctx.O.listener, "status")) or {}
end

-- The family's other devices (ctx.S.siblings, ids) and their files (ctx.S.sibling_files, by id).
local function siblings(ctx)
	local S = ctx.S or {}
	return type(S.siblings) == "table" and S.siblings or {}
end

local function file_of(ctx, id)
	local files = ctx.S and ctx.S.sibling_files
	if type(files) ~= "table" or id == nil then
		return nil
	end
	return files[tonumber(id) or id]
end

-- E4: a failed bind is the family's to explain while another device of it is in the project, whatever Director says
-- of that device's address (the house's 1.0 device, #48.3); not while the listener is switched off.
local function family_holds(ctx, ls)
	return #siblings(ctx) > 0 and ls.err ~= "switched off"
end

local function text(v)
	return (v ~= nil and v ~= "") and tostring(v) or nil
end

-- A device with no address that is armed with the switch On: the only one that searches (the rows of section 10.6
-- for finding, and `several_found`, say nothing for a stopped one or one switched Off).
local function armed(info)
	return info.state == "armed" and info.switch ~= false
end

-- A number of follows an item can say: a whole number of at least one, else nil. address.lua's offer carries
-- `n = caps.hour`, which is 0 when it is the day's cap that holds.
local function count(v)
	v = tonumber(v)
	if v == nil or v ~= v or v < 1 then
		return nil
	end
	return math.floor(v)
end

local function config_of(ctx)
	return ctx.config or require("projector.config")
end

-- The count the flap items name ("moved {n} times in an hour"): the hour's count of the address module when it
-- gives one, the offer's, else the cap of an hour. The same number in `moved` and in `flapping`, which show together.
local function flap_count(ctx, info, offer)
	return count(info.follows_hour) or (offer and offer.why == "flapping" and count(offer.n))
		or config_of(ctx).FOLLOW_MAX_PER_HOUR
end

-- How many projectors a decision of several names: the eligible ones it lists, else the ones heard.
local function several(d)
	local n = #(table_or_nil(d.value) or {})
	if n == 0 then
		n = tonumber(d.count) or 0
	end
	return n
end

-- The epoch of a moment on the monotonic clock `ctx.now` reads (the finder's `next_at`), or nil.
local function epoch_of_ms(ctx, ms)
	if type(ms) ~= "number" or ms ~= ms then
		return nil
	end
	return math.floor(ctx.epoch() + (ms - ctx.now()) / 1000)
end

-- Status (section 10.1, 10.6), from what the objects report -------------------------------

-- The time a candidate that could not be checked is tried again: the next search for one that was busy or
-- silent, the end of the hour's cap for one checked too often (the finder's clock is the monotonic one).
local function next_try(ctx, info, entry, capped)
	local search = info.next_search_at
	if capped then
		local at = epoch_of_ms(ctx, entry.next_at)
		if at and (search == nil or at > search) then
			return at
		end
	end
	return search or epoch_of_ms(ctx, entry.next_at)
end

local UNCHECKED = { busy = true, capped = true, unreachable = true, password = true }

-- A projector that answered but could not be checked: busy, silent, checked too often, or asking for a
-- password (rows 3 to 5 of section 10.6). `entry` = { address, next_at } of the finder or the candidate record.
local function unchecked_find(ctx, info, class, entry)
	if class == "password" then
		return { kind = "password", address = entry.address }
	elseif class == "capped" then
		return { kind = "capped", address = entry.address, next_at = next_try(ctx, info, entry, true) }
	end
	return { kind = "unchecked", address = entry.address, status = class, next_at = next_try(ctx, info, entry, false) }
end

-- A device with no address that is armed: texts_address's find_status table (the row of section 10.6 that
-- applies). A device that left UDP 4352 to a device of the family that has the address says which (2.0, L2 (a)).
local function find_of(ctx, info)
	local ls = listener_status(ctx)
	local yielded = ls.yielded
	if yielded ~= nil and info.listening ~= true then
		return { kind = "yielded", device = yielded, package = file_of(ctx, yielded) }
	end
	local no_listener = { kind = "no_listener", family = family_holds(ctx, ls) or nil }
	if info.listening == false then
		return no_listener
	end
	local d = table_or_nil(info.discovery)
	local cand = table_or_nil(info.candidate)
	if d == nil or d.kind == "adopt" then
		-- nothing decided yet, or the one candidate was chosen and could not be taken
		if cand and UNCHECKED[cand.status] then
			return unchecked_find(ctx, info, cand.status, cand)
		end
		return { kind = "looking" }
	end
	local entry = table_or_nil(d.value) or {}
	if d.kind == "offer" then
		return { kind = "not_picked", address = entry.address, model = entry.model, why = d.why,
			version = text(ctx.S and ctx.S.os_version) }
	elseif d.kind == "offers" then
		return { kind = "several", n = several(d) }
	end
	-- d.kind == "none": the most informative class (section 6.3, step 5)
	local why = d.why
	if why == "nothing" then
		return { kind = "none_found", at = info.searched_at, next_at = info.next_search_at }
	elseif why == "override_missing" then
		return { kind = "override_missing", mac = d.value }
	elseif UNCHECKED[why] then
		return unchecked_find(ctx, info, why, entry)
	elseif why == "claimed" then
		return { kind = "claimed", device = entry.claimed_by, room = entry.claimed_name }
	elseif why == "outside" or why == "other_model" or why == "not_ltv" or why == "other_unit" then
		-- the bare family name is a unit whose product name is gone: no model name to show
		local model = text(entry.model)
		return { kind = "not_eligible", address = entry.address, class = why, model = model ~= "LTV" and model or nil }
	elseif why == "not_listening" then
		return no_listener
	end
	return { kind = "looking" }
end

-- The address module's say in Status (section 10.6), added to s: the rows that are not the power state's.
local function address_status(ctx, s, info)
	if s.os_old then
		return
	end
	if s.address == nil or s.address == "" then
		-- stopped, or the switch Off: no `find`, and texts.status's "No address: identify the projector ..."
		if armed(info) then
			s.find = find_of(ctx, info)
		end
		return
	end
	local wrote = table_or_nil(info.wrote)
	if wrote and wrote.confirmed == false and (wrote.how == "follow" or wrote.how == "reapply") then
		s.following = text(wrote.address) or s.address
	end
	local pending = table_or_nil(info.pending)
	if pending and type(pending.at) == "number" and pending.at > 0 then
		s.changed_at = pending.at
	end
end

-- Status (section 10.1), from what the objects report.
function M.status(ctx)
	local O, S = ctx.O, ctx.S
	local now = ctx.now
	local st, info = O.power:state(), O.identity:info()
	local pj = O.transport:health("pjlink")
	local s = {
		wrong_proxy = type(S.guard) == "table" and S.guard.proxy or nil,
		os_old = S.os_old, min_os = texts.MIN_OS, address = ctx.address(),
		held = info.held and info.verdict == "mismatch", other_line = info.family == "other",
		power = st.observed, elapsed_ms = now() - (st.since or now()), since = st.since_epoch,
		input = (O.inputs:current()), pjlink = pj and pj.state, wake_failed_at = st.wake_failed_at,
		wake_again = st.will_wake, report_at = st.report_at, off_waits = st.off_waits,
	}
	local ainfo = address_info(ctx)
	if ainfo then
		address_status(ctx, s, ainfo)
	end
	return s
end

-- Attention (section 10.3) ------------------------------------------------------------------

-- The PJLink items of Attention (section 10.3), from the two servers' health (section 6.2). Beta 4 (H1 B,
-- docs/projector-driver-design.md §12): `pjlink_held` waits for a second rest of the current run of busies
-- (health:copy().rests >= 2: the try after the first rest was still busy), so a projector that is only starting
-- raises none; Status keeps "(PJLink busy)" and Last Action the reason pjlink_held.
local function port_items(O, add)
	local health = O.transport:health("pjlink") or {}
	local pj, k = health.state, O.transport:health("k01").state
	if pj == "off" then
		add("pjlink_off")
	elseif pj == "auth_required" then
		add("password_needed")
	elseif pj == "auth_rejected" then
		add("password_refused")
	elseif (pj == "busy" or pj == "resting") and k == "mute" then
		add("hung")
	elseif (pj == "busy" or pj == "resting") and (tonumber(health.rests) or 0) >= 2 then
		add("pjlink_held")
	end
end

-- Another device answers at the address (section 10.3); the first of the identity's items.
local function identity_head(ctx, add, info)
	if info.verdict == "mismatch" then
		add("another_device", { address = ctx.address(), seen = info.reported or info.arp, stored = info.stored or info.mac })
	end
end

-- The rest of the identity's items of Attention (section 10.3). `moved` is not among them any more.
local function identity_items(ctx, add, info)
	local A, S = ctx.A, ctx.S
	if A.reset then add("settings_reset", { old = A.reset.old, new = A.reset.new, controller = S.controller }) end
	if A.wake_failed then add("wake_failed") end
	if A.no_mac and not info.mac then add("no_mac") end
	if A.wake_failed and info.verdict == "unverified" then add("other_segment") end
	if info.wifi then add("wifi") end
end

-- The reasons the address module holds a candidate back that `moved` names (section 10.6). The clause is
-- texts_address's, from the key; `found` (a Find Projector click's one eligible candidate), `wifi` (its own item)
-- and the rest raise no `moved`.
local MOVED_WHY = { address_switched_off = true, build_not_measured = true, write_refused = true,
	arp_unconfirmed = true, pending = true, outside = true, flapping = true }

-- The items the address module's state decides (section 10.6), in the order of the table there.
local function address_items(ctx, add)
	local info = address_info(ctx)
	if not info then
		return
	end
	local epoch = ctx.epoch()
	local bound = text(info.address) or text(ctx.address())
	local offer = table_or_nil(info.offer)
	local failed = table_or_nil(info.follow_failed)
	local wifi = offer and offer.why == "wifi"
	if offer and MOVED_WHY[offer.why] then
		add("moved", { address = offer.address, was = bound, why = offer.why, typed = offer.typed, time = offer.time,
			n = offer.why == "flapping" and flap_count(ctx, info, offer) or nil })
	end
	-- the last decision outlives a stop or the switch Off (address.lua never clears it): only an armed device says it
	local d = table_or_nil(info.discovery)
	if bound == nil and armed(info) and d and d.kind == "offers" then
		add("several_found", { n = several(d) })
	end
	-- the flap guard clears with time, or with a click (a click bypasses it, AF11, and is the latest write)
	local wrote = table_or_nil(info.wrote)
	if type(info.flapping_until) == "number" and info.flapping_until > epoch and not (wrote and wrote.how == "click") then
		add("flapping", { n = flap_count(ctx, info, offer), time = info.flapping_until })
	end
	if failed and (failed.until_epoch == nil or failed.until_epoch > epoch) then
		add("follow_failed", { address = failed.address, seen = failed.seen })
	end
	local other, stored = table_or_nil(info.other_unit), ask(ctx.O.identity, "info")
	stored = type(stored) == "table" and stored.mac or nil
	if other and stored and other.mac ~= stored then
		add("other_unit", { address = other.address, seen = other.mac, stored = stored })
	end
	if wifi then
		local seen = (failed and failed.address == offer.address and failed.seen) or offer.mac
		add("wifi_offer", { address = offer.address, seen = seen })
	end
end

-- Attention (section 10.3): the list of items, in order.
function M.attention(ctx)
	local O, S, A = ctx.O, ctx.S, ctx.A
	local items = {}
	local function add(key, item)
		item = item or {}
		item.key = key
		items[#items + 1] = item
	end
	local info = O.identity:info()
	-- 2.0 (docs/projector-driver-design.md L3, L4): the proxy guard first, then any other device of the family on
	-- this projector, from the driver's own lookup (S.also, projector/family.lua's also())
	if type(S.guard) == "table" and S.guard.proxy then
		add("wrong_proxy", { proxy = S.guard.proxy, way_back = S.guard.way_back })
	end
	for _, other in ipairs(type(S.also) == "table" and S.also or {}) do
		if type(other) == "table" then
			add("also_controlled", { device = other.id, package = other.package or file_of(ctx, other.id),
				room = other.room })
		end
	end
	port_items(O, add)
	identity_head(ctx, add, info)
	address_items(ctx, add)
	identity_items(ctx, add, info)
	local ls = listener_status(ctx)
	local can_hear = hears(ls)
	if can_hear and (A.missed or 0) >= 2 then add("notifications", { controller = S.controller }) end
	if not can_hear and ls.err and ls.err ~= "switched off" then
		-- 2.0 (L2 (c)): with another device of the family in the project, that device may be the holder (named by its
		-- package when it is a 1.0 device, E3)
		local sibling = siblings(ctx)[1]
		if sibling ~= nil then
			add("udp_family", { device = sibling, package = file_of(ctx, sibling) })
		else
			add("udp_taken")
		end
	end
	if A.controller_moved then add("controller_moved", { controller = S.controller }) end
	return items
end

-- Control Ports (section 10.4, 10.6) --------------------------------------------------------

-- Control Ports (section 10.1): the text of the row. The UDP part is texts_address.udp_text's: the listener's
-- status with the role and hub of hub:role(), and the number of devices the hub serves (hub:info()).
function M.ports(ctx)
	local O = ctx.O
	local udp = {}
	for k, v in pairs(listener_status(ctx)) do
		udp[k] = v
	end
	local role, hub = ask(O.hub, "role")
	if role ~= nil then
		udp.role, udp.hub = role, hub
	end
	-- beta 2: the 1.0 device the port is left to by its package (E3), a failed bind the family's (E4)
	udp.yielded_package = file_of(ctx, udp.yielded)
	udp.family = family_holds(ctx, udp) or nil
	local hinfo = table_or_nil(ask(O.hub, "info"))
	return texts.ports({ pjlink = O.transport:health("pjlink"), k01 = O.transport:health("k01"),
		udp = udp, devices = udp.role == "hub" and hinfo and hinfo.devices or nil, now = ctx.now(), epoch = ctx.epoch() })
end

-- A search window that ran to its end, so that an empty list means "no answers" (v1 wrote that only after a
-- window found nothing). Not one under way (the finder clears its entries when a window opens, while
-- `searched_at` still holds the previous round), not one that sent nothing (nothing hears UDP 4352, or the
-- listener's gap or hourly cap refused it: `discovery` says `not_listening` or `search_<why>`, and address.lua
-- stamps `searched_at` before it knows).
local function search_ended(info)
	if info.searching then
		return false
	end
	local d = table_or_nil(info.discovery)
	local why = d and d.kind == "none" and d.why
	if type(why) == "string" and (why == "not_listening" or why:sub(1, 7) == "search_") then
		return false
	end
	return info.searched_at ~= nil or d ~= nil
end

-- Found Projectors (section 10.4, 10.6): the finder's classified entries, this device's own first, as the
-- Find Projector action writes them (an entry is `this` by its class or by the MAC in use). nil leaves the row as
-- it is: nothing listed and no search has ended.
function M.found(ctx)
	local info = address_info(ctx)
	if not info then
		return nil
	end
	local list = table_or_nil(info.found) or {}
	if #list == 0 and not search_ended(info) then
		return nil
	end
	local ident = table_or_nil(ask(ctx.O.identity, "info"))
	local mine = ident and ident.mac and tostring(ident.mac):lower() or nil
	local items = {}
	for i, entry in ipairs(list) do
		local item = {}
		for k, v in pairs(entry) do
			item[k] = v
		end
		item.ip = entry.address
		item.this = entry.class == "this" or (mine ~= nil and entry.mac ~= nil and tostring(entry.mac):lower() == mine)
		items[i] = item
	end
	return texts.found(items, config_of(ctx).SEARCH_WINDOW_MS, info.more)
end

-- The earliest epoch after now at which a row changes with the clock alone (see the header), or nil.
function M.next_change(ctx)
	local info = address_info(ctx)
	if not info then
		return nil
	end
	local epoch, best = ctx.epoch(), nil
	local function consider(t)
		if type(t) == "number" and t == t and t > epoch and (best == nil or t < best) then
			best = t
		end
	end
	local failed = table_or_nil(info.follow_failed)
	consider(info.flapping_until)
	consider(failed and failed.until_epoch)
	consider(info.next_search_at)
	return best
end

return M

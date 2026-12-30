-- The address of the projector: the record, the dealer's edits, the reconcile, the gates, the caps, the offer,
-- Use This Address, the discovery ladder's decisions and the settle primitives
-- (docs/address-follow-design.md §3 (AF1 to AF28), §4, §5, §6, §7, §12.3; docs/v1-design.md §4.22, V34, V46 to V48).
--
--   local ad = address.new(ctx)
--   -- ctx: log, now, epoch, timer, config, store,
--   --      get = fn() -> host | nil          C4:GetBindingAddress(6001) (API
--   --                                        32_serial_network_device/_2-GetBindingAddress.md)
--   --      identity, finder, follower, queue, power, hub, transport, listener   the objects of those names, or
--   --                                        fn() -> object (LATE-BOUND: the build order has cycles)
--   --      switch = fn() -> bool             the property Find And Follow Address (an empty property reads On)
--   --      measured = fn() -> bool           C4:GetVersionInfo().version is in MEASURED_OS (AF24)
--   --      os_version = text | fn() -> text  the controller's version as driver.lua's os_ok() read it (API
--   --                                        5_director_command/_2-GetVersionInfo.md), for the start line only
--   --                                        (optional: nil, an empty text or a call that raises reads "unknown")
--   --      controller = fn() -> host | nil   C4:GetControllerNetworkAddress()
--   --      devices = fn() -> table | nil     C4:GetDevices({ C4iNames = <the family's file names> }) through
--   --                                        projector/family.lua (2.0: both packages, docs/projector-driver-design.md
--   --                                        L1); nil = unknown, never "none"
--   --      my_id = fn() -> id                this device's id. REQUIRED with `devices`: an enumeration that lacks the
--   --                                        device's own id is unknown (AF3), so without it no lookup is ever known
--   --                                        and nothing is adopted by itself
--   --      row = fn(text)                    the Projector Address row (AF28)
--   --      project = fn() -> text | nil      the Projector Address row as the project kept it (AF28, EC L15), read
--   --                                        when the store is empty (optional)
--   --      on_edit = fn(kind)                "edit" | "cleared": after EDIT_SETTLE_MS, the driver runs v1's handler
--   --                                        body
--   --      on_change = fn(info, record)      the surface: rows, Attention, Last Action; `record` is an address record
--   --                                        ({ cmd = "address", from = "driver", what = "adopted" | "followed" |
--   --                                        "undone" | "reapplied" | "edit" | "forgotten", address, was, mac, at })
--   --                                        when this change made one, else nil
--   ad:start(dit)   ad:edited()   ad:sync()   ad:switched()   ad:wake_started()   ad:wake_ended()
--   ad:candidate(c)             c = { address, mac, source = "lkup" | "ackn" }, or positionally (address, mac, source)
--                               as identity's on_candidate calls it
--   ad:outage(kind)             T3 and T5: true when a search is under way
--   ad:mismatch()               T4, once a held episode: identity has no hook for it, so the driver calls it when the
--                               verdict turns to mismatch
--   ad:settling() -> bool   ad:when_settled(fn)   ad:verified() -> bool   ad:proven()
--   ad:state() -> "stopped" | "armed" | "idle" | "pending"     cheap: what listener.armed wants (info() is not).
--                               "stopped" is also the state of a start whose read of the page failed (the page is
--                               unknown, never empty): nothing searches or writes until a read answers
--   ad:use_this(done) -> true | false, reason   the action. false: the reason, a key of texts.REASONS (nothing_to_use,
--                               offer_stale, other_mac, claimed, write_refused); true: it is under way (its three
--                               reads, the write, the read-back) and done(true, nil, { address, was }) or
--                               done(false, reason) follows
--   ad:info() -> { state, ever, pending, offer = { address, mac, why, ... } | nil, wrote, adopted, last_seen,
--                  searching, follows_left, flapping_until, confirming, ... }       (below)
--   ad:anchor() -> host | nil   the /24 anchor (AF20), for the finder's ctx
--   ad:flags(adopt, follow, measured)   the dev build's Lua command window only: sets the two runtime flags (§12.4),
--                               and with `measured` true the measured-build gate too (MEASURED_OS is empty until K3b)
--   ad:stop()
--   For the follower (address_follow.lua), which owns the one call of C4:SetBindingAddress:
--   ad:binding_now()  ad:prepare_write(value, why, meta)  ad:write_applied(value, why)  ad:write_failed(binding)
--   ad:wrote_confirmed(info)  ad:wrote_undone(info)  ad:wrote_aborted(info)  ad:wrote_unconfirmed(info)
--
-- ad:info() adds to the contract's list what the Status, Attention and Found Projectors computations need: follows_hour
-- and follows_day (the follows counted by the caps of AF11, which the flap items of Attention name), address (the
-- binding), switch, adopt_on, follow_on, measured, listening, write_ok, settling, verified, found (the finder's list),
-- more, discovery = { kind = "adopt" | "offer" | "offers" | "none", why, value, count, at (epoch) } of the last
-- decision, searched_at and next_search_at (epoch), follow_failed = { address, seen, until_epoch }, refused = {
-- address, device }, candidate = { address, status } of the last read that could not decide, alone, other_unit = {
-- address, mac }, arp_stopped (G-10 below) and arp_undos (the unconfirmed follows in a row). `offer.why` is the clause
-- of the gate that held the candidate: "address_switched_off", "build_not_measured", "pending" (with typed and at),
-- "outside", "flapping" (with n), "write_refused", "arp_unconfirmed", "wifi", or "found" for the one eligible
-- candidate of Find Projector; `offer.class` is the finder's class.
--
-- The rules (the table of §5.2 is first-match; the record is §5.1):
-- * The dealer's typed address always wins (AF2): any change of the binding the driver did not make is found by
--   comparing it with `known` (every driver write updates it), never by trusting a callback; it becomes `pending`,
--   persisted and mirrored in the row, ended only by the stored projector answering there (identity verdict same or
--   learned), a click or a clear, never by time, a restart or the old address typed back.
-- * Clearing the address is the stop switch (AF4): `ever` plus an empty binding is stopped, and nothing searches or
--   writes. An unconfirmed write never sets `ever`, but the dealer's clear of an address the driver wrote and that is
--   not confirmed (`wrote` in the record: an adoption being confirmed, or one whose address was kept) sets it and
--   stops the device too (AF4 (c), docs/follow-enable-design.md §2.4 G-9): only a device nobody ever addressed, the
--   driver included, stays armed when its page is cleared.
-- * Nothing is written while pending, stopped, switched Off or for a hostname; nothing to an address a sibling holds
--   (AF3, G7); no automatic write unless the runtime flags (config.ADDRESS_ADOPT, ADDRESS_FOLLOW; module state that
--   can only go false, AF10) are true, the controller software is measured (AF24) and ARP_LAG_MS is at most 4000
--   (outcome (d)). config.lua says which ship on (docs/follow-enable-design.md §4.2); with them off, searches, reads
--   and offers work and nothing is written by itself.
-- * AF10 (d) at run time (follow-enable §2.4 G-10): two follows (or re-applies) in a row that ARP did not confirm, so
--   that the follower undid them, stop the automatic writes for the run with the block reason `arp_unconfirmed`:
--   candidates become offers, and Use This Address still works. An ARP-confirmed write in between starts the count
--   again; a restart, an update (a new module) or the dev window's flags() clear it.
-- * The start line (follow-enable §2.4): at late init and at every change of the switch, one line at log.always says
--   whether automatic follows and adoptions may run (the switch, the flags, ARP_LAG_MS, AF10 (c) and G-10) and the
--   controller's version, measured or not (AF24): the line a dealer reads when a move was not followed.
-- * Every write goes through the follower's write_binding after prepare_write has compared the binding with `known`;
--   no NetConnect (AF-D1); the driver never uses an address the Network page does not show.
-- * A follow is the same projector (AF27): the power machine is told only after the confirmation or the undo, with
--   hint("address", "follow") (a plain hint("address") for an adoption or a click). The settle primitive (AF26)
--   holds what waits: settling() is true while a search for the stored projector is open, from the moment a
--   candidate has passed the first gates until its follow ends, and during the confirmation; verified() is false
--   from the write to the confirmation.
-- * A write that stays unconfirmed (a restart in the middle of it with no ARP entry, §5.3 row 1; an adoption or an
--   undo that failed, AF12) keeps verified() false: the transport answers no authentication seed there and power
--   takes no evidence from it (AF21). Only ARP decides it: every UNCONFIRMED_POLL_MS (SYNC_MS when the address is
--   known to answer with another MAC) the table is read, and the first entry runs the confirmation again (the MAC
--   expected twice confirms; another MAC undoes), or the dealer's edit, clear or click ends it. settling() is true
--   only while a confirmation runs: waiting longer would park every command, and Control4's ON is what makes the
--   projector (and its ARP entry) appear.
-- * The gates run in the order G1, G2, G3, G4, G5, G6 (synchronously), G8, G9, then G7 (the sibling round), G11 (the
--   bound address is read once; a working address is never moved) and the quiet point (§7.3); G1, G3, G6 and G8
--   turn the candidate into an unverified offer (nothing is read), the others are silence or, for G7, a refusal
--   naming the sibling. A candidate whose ARP MAC differed after its write (a Wi-Fi interface, DS18) is not tried
--   again until its address or MAC changes (G9).
-- * identity:set_chosen(false) says the bound address is the driver's own while an adoption or a follow stands, so a
--   report cannot vouch for an ARP MAC there (AF7, AF19); true for a typed address, a clear and a click.
--
-- Persists `awol.address` through ctx.store (store:get, store:put) only when it changes; never a desired state.
-- Logs addresses; a MAC only as its last two octets.

local finder = require("projector.finder")
local pjlink = require("projector.pjlink")
local texts_address = require("projector.texts_address")

local M = {}

M.KEY = "awol.address"
M.HOUR_S = 3600
M.DAY_S = 86400
M.LAST_SEEN_REFRESH_S = 600
M.PASSIVE_DEBOUNCE_MS = 500
M.WRITE_FAILS_LIMIT = 2
M.UNCONFIRMED_POLL_MS = 5000   -- how often ARP is read while a write waits for its confirmation (restart, no entry)
M.WIFI_MAX = 16                -- candidates remembered as answering from another interface (DS18), bounded
M.ARP_UNDO_LIMIT = 2           -- follows in a row that ARP did not confirm before the automatic writes stop (G-10)

local KNOWN = { ever = true, pending = true, wrote = true, adopted = true, last_seen = true, follows = true }

local function short(mac)
	if type(mac) ~= "string" or #mac < 5 then return "none" end
	return "\226\128\166" .. mac:sub(-6)
end

local function deep(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = deep(x) end
	return out
end

local function is_text(v)
	return type(v) == "string" and v ~= ""
end

-- Tolerant read of the stored record: a field of the wrong shape is dropped, the rest kept.
local function clean(rec)
	local out = {}
	if rec.ever == true then out.ever = true end
	local p = rec.pending
	if type(p) == "table" and is_text(p.address) then out.pending = { address = p.address, at = tonumber(p.at) or 0 } end
	local w = rec.wrote
	if type(w) == "table" and is_text(w.address) then
		out.wrote = { address = w.address, from = is_text(w.from) and w.from or nil, mac = pjlink.mac(w.mac),
			at = tonumber(w.at) or 0, how = w.how, confirmed = w.confirmed == true }
	end
	local a = rec.adopted
	if type(a) == "table" and is_text(a.address) and pjlink.mac(a.mac) then
		out.adopted = { address = a.address, mac = pjlink.mac(a.mac), at = tonumber(a.at) or 0, proven = a.proven == true }
	end
	local s = rec.last_seen
	if type(s) == "table" and is_text(s.address) then out.last_seen = { address = s.address, at = tonumber(s.at) or 0 } end
	if type(rec.follows) == "table" then
		local list = {}
		for _, e in ipairs(rec.follows) do
			if tonumber(e) then list[#list + 1] = tonumber(e) end
		end
		if #list > 0 then out.follows = list end
	end
	return out
end

local A = {}
A.__index = A

function M.new(ctx)
	assert(type(ctx) == "table" and ctx.store and ctx.config and type(ctx.timer) == "function"
		and type(ctx.now) == "function" and type(ctx.get) == "function",
		"address.new: ctx needs store, config, timer, now and get")
	local config = ctx.config
	return setmetatable({
		ctx = ctx,
		log = ctx.log or require("common.log"),
		config = config,
		stopped = false,
		started = false,
		gen = 0,             -- the module's life: start and stop
		act = 0,             -- the activity: a dealer edit, a clear or the switch ends the pre-write steps in flight
		rec = {},
		extra = {},          -- fields of the record this version does not know, carried over (EC T5)
		known = nil,         -- the address last seen on the page or written (AF2)
		prev_known = nil, window_until = nil,
		timers = {},
		adopt_on = config.ADDRESS_ADOPT == true,
		follow_on = config.ADDRESS_FOLLOW == true,
		write_ok = true, fails = {}, reverts = 0, alone_at = nil, alone_v = nil,
		arp_undos = 0,       -- follows in a row that ARP did not confirm (G-10)
		arp_stop = false,    -- AF10 (d) found at run time: the automatic writes are off for the run (G-10)
		unverified = false,
		kept = false,        -- the unconfirmed write is an address known to answer with another MAC (AF12)
		unc_t = nil,         -- the timer that reads ARP while a write waits for its confirmation
		wifi = {},           -- "address|mac" -> true: answered from another interface, not tried again (DS18, FW25)
		chosen = true, chosen_before = true,   -- the bound address is the dealer's (identity:set_chosen, AF19)
		measured_on = false, -- the dev window's override of the measured-build gate
		flags_ = { search = false, candidate = false, confirm = false },
		waiters = {},
		queue = {}, running = false, pipeline_act = nil,
		held_offer = nil, follow_failed = nil, refused = nil, cand_status = nil,
		tentative = nil,
		disc = nil, discovering = false, searched_at = nil,
		searching = nil, mismatch_ep = false,
		wake_t = {}, edit_t = nil, sync_t = nil, passive_t = nil,
		reapply_for = nil, last_write = nil, last_row = nil,
	}, A)
end

-- Plumbing ----------------------------------------------------------------------------------------

function A:cfg(name, default)
	local v = self.config[name]
	if v == nil then return default end
	return v
end

function A:now()
	local ok, v = pcall(self.ctx.now)
	return (ok and tonumber(v)) or 0
end

function A:epoch()
	local fn = self.ctx.epoch
	if type(fn) == "function" then
		local ok, v = pcall(fn)
		if ok and tonumber(v) then return tonumber(v) end
	end
	return os.time()
end

function A:obj(name)
	local o = self.ctx[name]
	if type(o) == "function" then
		local ok, v = pcall(o)
		if not ok then
			self.log.warn("address: %s failed: %s", name, tostring(v))
			return nil
		end
		o = v
	end
	if type(o) == "table" then return o end
	return nil
end

-- obj:method(...) under pcall: ok, a, b.
function A:call(name, method, ...)
	local o = self:obj(name)
	if not o or type(o[method]) ~= "function" then return false end
	local ok, a, b = pcall(o[method], o, ...)
	if not ok then
		self.log.warn("address: %s:%s failed: %s", name, method, tostring(a))
		return false
	end
	return true, a, b
end

-- ctx.<name>(...) under pcall: the closures.
function A:val(name, ...)
	local fn = self.ctx[name]
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	if not ok then
		self.log.warn("address: %s failed: %s", name, tostring(v))
		return nil
	end
	return v
end

function A:after(ms, fn)
	local gen = self.gen
	local entry = {}
	entry.handle = self.ctx.timer(ms < 1 and 1 or ms, function()
		self.timers[entry] = nil
		if self.stopped or gen ~= self.gen then return end
		fn()
	end)
	self.timers[entry] = true
	return entry
end

function A:cancel(entry)
	if not entry then return end
	self.timers[entry] = nil
	if entry.handle then pcall(function() entry.handle:cancel() end) end
end

function A:mac()
	local ok, mac = self:call("identity", "mac")
	if ok and type(mac) == "string" then return mac end
	return nil
end

-- identity:set_chosen (AF7, AF19): false while the bound address is one the driver wrote itself, so that a report
-- from it cannot vouch for an ARP MAC; true for the dealer's. A missing method is nothing (identity is late-bound).
function A:set_chosen(flag)
	self.chosen = flag ~= false
	self:call("identity", "set_chosen", self.chosen)
end

function A:controller()
	local c = self:val("controller")
	if is_text(c) then return c end
	return nil
end

-- AF20: where the projector last verified, else the Network page's address, else the controller's.
function A:anchor()
	local ls = self.rec.last_seen
	if ls and finder.ipv4(ls.address) then return ls.address end
	if finder.ipv4(self.known) then return self.known end
	return self:controller()
end

-- The record -----------------------------------------------------------------------------------------

function A:load()
	local stored = self.ctx.store:get(M.KEY)
	self.rec, self.extra = {}, {}
	if type(stored) == "table" then
		local known = {}
		for k, v in pairs(stored) do
			if KNOWN[k] then known[k] = v else self.extra[k] = deep(v) end
		end
		self.rec = clean(known)
	end
	return stored ~= nil
end

function A:persist()
	local t = {}
	for k, v in pairs(self.extra) do t[k] = deep(v) end
	local r = self.rec
	local now = self:epoch()
	local keep = {}
	for _, e in ipairs(r.follows or {}) do
		if now - e < M.DAY_S then keep[#keep + 1] = e end   -- an entry in the future counts as inside the window (FM14)
	end
	r.follows = #keep > 0 and keep or nil
	t.ever = r.ever or nil
	t.pending, t.wrote, t.adopted, t.last_seen, t.follows = deep(r.pending), deep(r.wrote), deep(r.adopted),
		deep(r.last_seen), deep(r.follows)
	local ok, why = self.ctx.store:put(M.KEY, next(t) ~= nil and t or nil)
	if ok == nil then self.log.warn("address: not persisted: %s", tostring(why)) end
end

-- AF28: `ever` and `pending` come back from the row when the store is empty.
function A:from_row()
	local text = self:val("project")
	if type(text) ~= "string" then return end
	text = text:match("^%s*(.-)%s*$")
	if text == "none (stopped)" then
		self.rec.ever = true
	-- beta 4's words, and beta 3's, so an update in place keeps a pending address
	elseif text:match("^%S+ %(not followed%)$") or text:match("^%S+ %(not moved automatically%)$") then
		local addr = text:match("^(%S+)")
		if addr ~= "none" then
			self.rec.ever, self.rec.pending = true, { address = addr, at = self:epoch() }
		end
	end
end

function A:row_text()
	if self.known == nil then return self.rec.ever and "none (stopped)" or "none" end
	if self.rec.pending then return self.known .. texts_address.NOT_FOLLOWED end
	return self.known
end

function A:update_row()
	if self.unread then return end   -- the page is unknown: the row stays as the project kept it
	local text = self:row_text()
	if text == self.last_row then return end
	self.last_row = text
	self:val("row", text)
end

-- The binding -----------------------------------------------------------------------------------------

-- host | nil, ok: the settled read of the binding; ok false when the read failed (nothing is known then).
function A:read_bound()
	local ok, v = pcall(self.ctx.get)
	if not ok then
		self.log.warn("address: GetBindingAddress failed: %s", tostring(v))
		return nil, false
	end
	if type(v) ~= "string" then return nil, true end
	v = v:match("^%s*(.-)%s*$")
	if v == "" then return nil, true end
	return v, true
end

function A:binding_now()
	local b = self:read_bound()
	return b
end

-- "stopped" | "armed" | "idle" | "pending" (§5.5)
function A:state()
	if self.unread then return "stopped" end
	if self.known == nil then return self.rec.ever and "stopped" or "armed" end
	if self.rec.pending then return "pending" end
	return "idle"
end

-- Flags and gates -----------------------------------------------------------------------------------------

function A:switch_on()
	local v = self:val("switch")
	if v == nil then return true end
	return v ~= false
end

function A:measured()
	return self.measured_on or self:val("measured") == true
end

function A:arp_ok()
	return (tonumber(self:cfg("ARP_LAG_MS", 1000)) or 1000) <= 4000
end

-- The dev window may set the two runtime flags either way (§12.4); nothing else ever sets them true. `measured`
-- (true) also passes the measured-build gate of AF24 for a controller whose software MEASURED_OS does not list yet: a
-- dev build can then be armed on the house, which is what §12.4 and §13.7 say the window is for. Never false by
-- itself: nil leaves it as it was.
function A:flags(adopt, follow, measured)
	if adopt ~= nil then self.adopt_on = adopt == true end
	if follow ~= nil then self.follow_on = follow == true end
	if measured ~= nil then self.measured_on = measured == true end
	if self.adopt_on or self.follow_on then
		-- the window starts the run's outcomes again: AF10 (c)'s and G-10's
		self.write_ok, self.fails = true, {}
		self.arp_stop, self.arp_undos = false, 0
	end
	self.log.always("address: runtime flags adopt=%s follow=%s measured=%s", tostring(self.adopt_on),
		tostring(self.follow_on), tostring(self.measured_on))
	self:rearm()
	self:notify()
end

-- nil when an automatic write of this kind may run, else the clause that holds it (an offer's `why`). G-10's
-- `arp_unconfirmed` holds both kinds, as AF10 (d) turns both flags off: the confirmation of AF7 is the same ARP read
-- for an adoption and a follow.
function A:block(kind)
	if not self:switch_on() then return "address_switched_off" end
	local on = self.follow_on
	if kind == "adopt" then on = self.adopt_on end
	if not (on and self:measured() and self:arp_ok()) then return "build_not_measured" end
	if not self.write_ok then return "write_refused" end
	if self.arp_stop then return "arp_unconfirmed" end
	return nil
end

-- Whether the automatic writes of this kind are on, the controller's software aside (the start line names that
-- apart): the switch, the runtime flag, ARP_LAG_MS, AF10 (c) and G-10.
function A:writes_on(kind)
	local on = self.follow_on
	if kind == "adopt" then on = self.adopt_on end
	return self:switch_on() and on == true and self:arp_ok() and self.write_ok == true and not self.arp_stop
end

-- The controller's version for the start line: ctx.os_version, a text or a function that returns one; anything else
-- (nil before driver.lua passes it, an empty text, a call that raises) reads "unknown".
function A:os_version()
	local v = self.ctx.os_version
	if type(v) == "function" then
		local ok, r = pcall(v)
		v = ok and r or nil
	end
	if type(v) == "number" then v = tostring(v) end
	if type(v) ~= "string" then return "unknown" end
	v = v:match("^%s*(.-)%s*$")
	return v ~= "" and v or "unknown"
end

-- The start line (docs/follow-enable-design.md §2.4): at late init and at every change of Follow Address.
function A:start_line()
	self.log.always("address: automatic writes: follow %s, adopt %s, controller OS %s %s",
		self:writes_on("follow") and "on" or "off", self:writes_on("adopt") and "on" or "off", self:os_version(),
		self:measured() and "measured" or "not measured")
end

-- A device that cannot hear UDP 4352 (its own socket or the hub's forwards) cannot search (DS15, FW24, N8).
function A:can_hear()
	local ok, st = self:call("listener", "status")
	if not ok or type(st) ~= "table" then return false end
	if st.receiving ~= nil then return st.receiving == true end
	return st.bound == true
end

-- true when this device is the only one of the driver in the project, false when there are several, nil when the
-- lookup is unknown (nil, empty, failed, or lacking this device's own id: AF3).
function A:alone()
	local fn = self.ctx.devices
	if type(fn) ~= "function" then return nil end
	local ok, devs = pcall(fn)
	if not ok or type(devs) ~= "table" then return nil end
	local n = 0
	for _ in pairs(devs) do n = n + 1 end
	if n == 0 then return nil end
	-- an enumeration is trusted only when it lists this device itself (AF3, F7: HOUSE); with no id to look for
	-- nothing can show that, so the answer is unknown, never "alone"
	local my = self:val("my_id")
	if my == nil then return nil end
	if devs[my] == nil and devs[tostring(my)] == nil and devs[tonumber(my) or my] == nil then return nil end
	return n == 1
end

-- info() runs on every change: the lookup (a Director call) is repeated at most every SYNC_MS.
function A:alone_cached()
	local now = self:now()
	if self.alone_at == nil or now - self.alone_at >= self:cfg("SYNC_MS", 30000) then
		self.alone_v, self.alone_at = self:alone(), now
	end
	return self.alone_v
end

-- The follow caps (AF11): FOLLOW_MAX_PER_HOUR an hour and FOLLOW_MAX_PER_DAY a day.
function A:caps()
	local now = self:epoch()
	local hour_max, day_max = self:cfg("FOLLOW_MAX_PER_HOUR", 3), self:cfg("FOLLOW_MAX_PER_DAY", 6)
	local in_hour, in_day = {}, {}
	for _, e in ipairs(self.rec.follows or {}) do
		if now - e < M.HOUR_S then in_hour[#in_hour + 1] = e end
		if now - e < M.DAY_S then in_day[#in_day + 1] = e end
	end
	table.sort(in_hour)
	table.sort(in_day)
	local left = math.max(0, math.min(hour_max - #in_hour, day_max - #in_day))
	local until_epoch
	if left == 0 then
		if #in_hour >= hour_max then until_epoch = in_hour[#in_hour - hour_max + 1] + M.HOUR_S end
		if #in_day >= day_max then
			local u = in_day[#in_day - day_max + 1] + M.DAY_S
			if not until_epoch or u > until_epoch then until_epoch = u end
		end
	end
	return { left = left, until_epoch = until_epoch, hour = #in_hour, day = #in_day }
end

-- Records and notification -----------------------------------------------------------------------------

function A:record(what, fields)
	local r = { cmd = "address", from = "driver", what = what, at = self:epoch() }
	for k, v in pairs(fields or {}) do r[k] = v end
	return r
end

function A:notify(record)
	self:update_row()
	local fn = self.ctx.on_change
	if type(fn) ~= "function" then return end
	local ok, err = pcall(fn, self:info(), record)
	if not ok then self.log.error("address: on_change failed: %s", tostring(err)) end
end

-- The settle primitives (AF26) ----------------------------------------------------------------------

function A:settling()
	local f = self.flags_
	return f.search or f.candidate or f.confirm
end

function A:verified()
	return not self.unverified
end

function A:settle_set(key, on)
	if self.flags_[key] == on then return end
	self.flags_[key] = on
	if not self:settling() then self:settle_release() end
end

function A:settle_release()
	local list = self.waiters
	self.waiters = {}
	for _, w in ipairs(list) do
		self:cancel(w.timer)
		if not w.done then
			w.done = true
			local ok, err = pcall(w.fn)
			if not ok then self.log.error("address: a settle waiter failed: %s", tostring(err)) end
		end
	end
end

-- fn() once: at once when nothing settles, otherwise at the end of the follow or after SETTLE_MAX_MS.
function A:when_settled(fn)
	if type(fn) ~= "function" then return end
	if not self:settling() then
		local ok, err = pcall(fn)
		if not ok then self.log.error("address: a settle waiter failed: %s", tostring(err)) end
		return
	end
	local w = { fn = fn }
	w.timer = self:after(self:cfg("SETTLE_MAX_MS", 30000), function()
		if w.done then return end
		w.done = true
		for i, x in ipairs(self.waiters) do
			if x == w then table.remove(self.waiters, i) break end
		end
		local ok, err = pcall(fn)
		if not ok then self.log.error("address: a settle waiter failed: %s", tostring(err)) end
	end)
	self.waiters[#self.waiters + 1] = w
end

-- Edits (§5.2) -----------------------------------------------------------------------------------------

-- OnNetworkBindingChanged: schedules the compare after EDIT_SETTLE_MS and does nothing else.
function A:edited()
	if self.stopped or not self.started then return end
	self:cancel(self.edit_t)
	self.edit_t = self:after(self:cfg("EDIT_SETTLE_MS", 2000), function()
		self.edit_t = nil
		self:sync()
	end)
end

function A:sync()
	if self.stopped or not self.started then return end
	local bound, ok = self:read_bound()
	if not ok then return end
	-- the first read that answers after a start that could not read the page: the page is taken as it is, as at a
	-- start (the reconcile of §5.3), never as the dealer's edit of an address nobody knew
	if self.unread then return self:finish_start(bound) end
	if bound == self.known then return self:after_sync() end
	-- the write window: the previous address read back, or an empty page (the callback of a driver write that comes
	-- false then true, K3a, CT11, CT12), is "not applied yet", not an edit and not a clear
	if self.window_until and self:now() < self.window_until and (bound == self.prev_known or bound == nil) then return end
	if bound == nil then
		if self.rec.ever then return self:dealer_cleared() end
		-- the address the driver wrote, not confirmed (an adoption being confirmed, or one whose address was kept), cleared
		-- by hand: the clear is the stop switch here too (AF4 (c), follow-enable G-9). Its tentative MAC goes with it.
		if self.rec.wrote then
			self.log.warn("address: the address the driver wrote (%s, not confirmed) was cleared", tostring(self.known))
			self:drop_tentative()
			self.rec.ever = true
			return self:dealer_cleared()
		end
		-- a device nobody ever addressed, the driver included, stays armed (no unverified address, no tentative MAC)
		self.known = nil
		self:abort_unverified()
		self:drop_tentative()
		self:set_chosen(true)
		self:rearm()
		return self:notify()
	end
	local w = self.rec.wrote
	local revert = tonumber(self:cfg("REVERT_MS", 0)) or 0
	if revert > 0 and w and w.from and bound == w.from and (self:epoch() - w.at) * 1000 <= revert then
		return self:reapply_revert(w)
	end
	return self:dealer_edit(bound)
end

-- A write Composer's stale copy put back inside REVERT_MS (K3e, AF10(e)): re-applied once; a second revert switches the
-- follow off for this device.
function A:reapply_revert(w)
	self.reverts = self.reverts + 1
	if self.reverts > 1 then
		self.follow_on = false
		self.log.warn("address: the address reverted twice: automatic following is off for this device")
		return self:dealer_edit(w.from)
	end
	self.log.warn("address: the address was set back to %s inside %d ms of the write: writing %s again", tostring(w.from),
		self:cfg("REVERT_MS", 0), tostring(w.address))
	self.known = w.from
	self:call("power", "hint", "address", "follow")   -- #78: the re-apply is a follow to the same projector
	local fl = self:obj("follower")
	if not fl or type(fl.write) ~= "function" then return self:dealer_edit(w.from) end
	local gen = self.gen
	pcall(fl.write, fl, w.address, "reapply", { mac = w.mac }, function(ok)
		if self.gen ~= gen then return end
		if self.rec.wrote and self.rec.wrote.address == w.address then self.rec.wrote.confirmed = ok == true end
		self:persist()
		self:end_confirm(false)
		self:notify(ok and self:record("reapplied", { address = w.address, was = w.from, mac = w.mac }) or nil)
	end)
end

-- The tentative MAC of an adoption that is not confirmed, dropped from identity.
function A:drop_tentative()
	if not self.tentative then return end
	self:call("identity", "drop_adopted", self.tentative.mac)
	self.tentative = nil
end

function A:abort_unverified()
	self.unverified, self.kept = false, false
	self.window_until = nil
	self:cancel(self.unc_t)
	self.unc_t = nil
	self:settle_set("confirm", false)
end

-- Follow Address Off, or the dealer edited or cleared the address: the follower's reads at a candidate stop now (AF13,
-- CT10), so a candidate still booting (G-1) is not read again for up to 90 s, and the pipeline, the follower and the
-- settle flag are free at once (Use This Address works, parked commands go on). The bump of `act` that comes with each
-- of these already refuses the write (prepare_write); a run past its reads is left to that and to the confirmation.
-- The run's done comes back through run_candidate or adopt, which free the pipeline; the `not followed` status it
-- leaves is dropped, since the run was stopped, not refused. The finder's own pass (the ladder's or the passive one)
-- ends too, since the same bump discards its result (#79); one a click waits on goes on.
function A:abandon_reads(why)
	local ok, dropped = self:call("follower", "abandon", why)
	if ok and dropped then self.cand_status = nil end
	self:call("finder", "abort_pass", why)
end

function A:dealer_edit(bound, quiet)
	self.act = self.act + 1
	local r, was = self.rec, self.known
	r.ever = true
	r.pending = { address = bound, at = self:epoch() }
	r.wrote = nil
	local forgot
	if r.adopted and not r.adopted.proven then
		-- AF4: an adopted MAC no command has relied on is forgotten when another address is typed
		forgot = r.adopted.mac
		self:call("identity", "drop_adopted", forgot)
		r.adopted = nil
	end
	if self.tentative then
		if self.tentative.mac ~= forgot then self:call("identity", "drop_adopted", self.tentative.mac) end
		self.tentative = nil
	end
	self.known = bound
	self.follow_failed, self.refused, self.cand_status = nil, nil, nil
	self.queue = {}
	self:abandon_reads("edited")
	self:drop_offers("the address changed to " .. tostring(bound))   -- after the pass, whose end may leave an offer
	self:abort_unverified()
	self:set_chosen(true)
	self:persist()
	self.log.warn("address: the address changed to %s (not moved automatically until the projector answers there)", bound)
	local rec = forgot and self:record("forgotten", { address = bound, mac = forgot, was = was })
		or self:record("edit", { address = bound, was = was })
	self:rearm()
	self:notify(rec)
	if not quiet then self:val("on_edit", "edit") end
end

function A:dealer_cleared()
	self.act = self.act + 1
	local r = self.rec
	r.pending, r.wrote = nil, nil
	self.known = nil
	self.follow_failed, self.refused, self.cand_status = nil, nil, nil
	self.queue = {}
	self:abandon_reads("cleared")
	self:drop_offers("the address was cleared")
	self:abort_unverified()
	self:set_chosen(true)
	self:persist()
	self.log.warn("address: the address was cleared: this device is stopped")
	self:rearm()
	self:notify()
	self:val("on_edit", "cleared")
end

-- The identity verdict at the bound address ends pending, moves last_seen and clears a held offer (§5.2). Called after
-- every sync, so the driver should also call ad:sync() when identity's verdict changes. It confirms nothing: a write
-- that waits for its confirmation is decided by ARP alone (unconfirmed_tick), never by a verdict, which a report's
-- vouch can give (AF7); the sync only makes sure the poll is running.
function A:after_sync()
	if not self.known then return end
	if self:unconfirmed() and not self.unc_t then self:unconfirmed_arm() end
	local ok, v = self:call("identity", "verdict")
	if not ok then return end
	if v ~= "mismatch" then self.mismatch_ep = false end
	if v ~= "same" and v ~= "learned" then return end
	local r, now, changed = self.rec, self:epoch(), false
	if self.unverified or self.flags_.confirm then return end
	if r.pending then
		r.pending, changed = nil, true
		self.log.info("address: the projector answers at %s: the address is no longer pending", self.known)
	end
	local ls = r.last_seen
	if not ls or ls.address ~= self.known or now - ls.at >= M.LAST_SEEN_REFRESH_S then
		r.last_seen, changed = { address = self.known, at = now }, true
	end
	-- the verdict may be older than the offer (it stands until the silence is confirmed), and this compare runs every
	-- SYNC_MS: only a contact with the bound address after the offer says the projector is there (#94)
	local function back(at) return self:reached_since(at) end
	if self:drop_offers("the projector answers at " .. tostring(self.known), back) then changed = true end
	if changed then
		self:persist()
		self:notify()
	end
end

-- Late init: reconcile (§5.3) ---------------------------------------------------------------------------

function A:start(dit)
	if self.stopped or self.started then return end
	self.started = true
	self.gen = self.gen + 1
	self.start_dit = dit
	self:start_line()
	local had = self:load()
	if not had then self:from_row() end
	local bound, ok = self:read_bound()
	if not ok then
		-- the read raised: nothing is known about the page, which is not an empty one. Nothing is reconciled or
		-- persisted (rows 3 and 4 would wipe the record's pending and write marks and turn the permanent stop on), the
		-- row and the record stay as they were, nothing searches or writes (state() says stopped), and the first read
		-- that answers finishes the start: one more look at EDIT_SETTLE_MS, then the standing compare of SYNC_MS.
		self.unread = true
		self.log.warn("address: late init (%s): the Network page could not be read: nothing is reconciled yet", tostring(dit))
		self:arm_sync()
		self:edited()
		self:rearm()
		return self:notify()
	end
	self:finish_start(bound)
end

-- The rest of the start, once the page has been read: the reconcile against the record (§5.3), who chose the address,
-- the row, the standing compare and the ladder.
function A:finish_start(bound)
	local dit = self.start_dit
	self.unread = false
	self.known = bound
	local how = self:reconcile(bound)
	-- who chose the address now bound (identity:set_chosen, AF19): the driver when its own write or adoption stands
	local w, a = self.rec.wrote, self.rec.adopted
	local driver_chose = false
	if bound ~= nil then
		if w and w.address == bound then
			driver_chose = w.how ~= "click"
		elseif a and a.address == bound then
			driver_chose = true
		end
	end
	self.chosen_before = not driver_chose
	self:set_chosen(not driver_chose)
	self:persist()
	self.log.info("address: late init (%s): %s, address %s", tostring(dit), how, tostring(bound))
	self:update_row()
	self:arm_sync()
	self:rearm()
	self:notify()
	if how == "reverted" then self:after(1, function() self:reconcile_reverted() end) end
end

-- First match, rows 1 to 8 of §5.3. Returns what it found.
function A:reconcile(bound)
	local r = self.rec
	local w = r.wrote
	if w and bound ~= nil and bound == w.address and w.confirmed == false then
		if w.how == "click" then
			-- AF14: a click has no ARP confirmation and no automatic undo: the page showing its address is its read-back
			w.confirmed, r.ever, r.pending = true, true, nil
			return "a click, read back"
		end
		-- 1: a restart in the middle of a write: the confirmation runs now
		if w.how == "adopt" and w.mac then
			self:call("identity", "adopt", w.mac)
			self.tentative = { address = w.address, mac = w.mac }
		end
		if not self:resume_confirm(w) then
			-- nothing to confirm it against (no follower, or a record without its MAC): nothing waits on it
			self.unverified = false
			self.log.warn("address: the write of %s cannot be confirmed (no MAC in the record)", w.address)
		end
		return "resuming a write"
	end
	if w and bound ~= nil and w.from and bound == w.from and self:cfg("WRITE_SURVIVES", true) == false then
		return "reverted"   -- 2: handled once late init is done
	end
	if bound == nil then
		if not r.ever then return "armed" end   -- 3
		r.pending, r.wrote = nil, nil           -- 4
		return "stopped"
	end
	if not r.ever then
		r.ever = true                           -- 5
		return "addressed by hand"
	end
	if w and w.confirmed and bound == w.address then return "as written" end   -- 6
	if r.pending and bound == r.pending.address then return "pending" end      -- 7
	-- 8: an address nobody explains is the dealer's. A record that says nothing about any address (the first restart
	-- after row 5, or after a pending address ended) has nothing to contradict, and an address the projector was last
	-- seen at or the driver adopted is no edit either.
	local ls, a = r.last_seen, r.adopted
	-- a pending address the dealer replaced while the driver was down: the page shows the new one, and Status and
	-- Attention name the address that is pending now (FW6: typing another address back does not end it)
	if r.pending and r.pending.address ~= bound then r.pending = { address = bound, at = self:epoch() } end
	if not ((w and w.address) or (ls and ls.address) or (a and a.address)) then return "addressed by hand" end
	if (ls and ls.address == bound) or (a and a.address == bound) then return "as last seen" end
	self:dealer_edit(bound, true)
	return "an edit the driver missed"
end

-- Row 2 with WRITE_SURVIVES false: one read at the reverted address, then one search to confirm the projector is where
-- the record says (T7); only then the write is applied again, through the ordinary candidate path (no new follow
-- counted).
function A:reconcile_reverted()
	local w = self.rec.wrote
	if not w or self.stopped then return end
	local gen = self.gen
	self:bound_answers(function(answers)
		if self.stopped or self.gen ~= gen then return end
		if answers then
			self.log.info("address: the projector answers at the reverted address: the dealer's address stands")
			return self:dealer_edit(self.known, true)
		end
		self.reapply_for = w
		if not self:search_for_mine("reconcile") then self.rec.wrote = nil self:persist() end
	end)
end

function A:arm_sync()
	self:cancel(self.sync_t)
	self.sync_t = self:after(self:cfg("SYNC_MS", 30000), function()
		self.sync_t = nil
		self:sync()
		self:arm_sync()
	end)
end

-- Follow Address changed. Before late init (the replay of the properties) the module has not started: start() logs the
-- start line then.
function A:switched()
	if self.stopped or not self.started then return end
	self:start_line()
	self.act = self.act + 1
	self.queue = {}
	self:abandon_reads(self:switch_on() and "switched" or "address_switched_off")
	self:rearm()
	self:notify()
end

-- The write, as the follower asks for it (§5.4) ------------------------------------------------------

-- Steps 3 and 4: compare the binding with `known`, persist the record. true, from | false, reason.
function A:prepare_write(value, why, meta)
	if self.stopped or not self.started then return false, "stopped" end
	meta = meta or {}
	local auto = (why == "adopt" or why == "follow" or why == "reapply")
	if auto then
		if self.pipeline_act ~= nil and self.pipeline_act ~= self.act then return false, "edited" end
		local b = self:block(why == "adopt" and "adopt" or "follow")
		if b then return false, b end
		if (why == "follow" or why == "reapply") and self:state() ~= "idle" then return false, self:state() end
		if why == "adopt" and self:state() ~= "armed" then return false, self:state() end
	elseif why == "undo" or why == "clear" then
		-- the follower's undo of a write ARP did not confirm: the dealer cleared the address (stopped, AF4) or typed
		-- another (pending, AF2) since the last read of the confirmation, so there is nothing of the driver's to undo
		local st = self:state()
		if st == "stopped" or st == "pending" then return false, st end
	end
	local bound = self:read_bound()
	if bound ~= self.known then
		-- an edit made while the driver was checking: the rule of §5.2 takes it, nothing is written
		self:sync()
		return false, "edited"
	end
	local mac = pjlink.mac(meta.mac)
	if why ~= "undo" and why ~= "clear" then
		self.saved_wrote = deep(self.rec.wrote)   -- a click that fails puts what an unconfirmed write left back
		self.rec.wrote = { address = value, from = bound, mac = mac, at = self:epoch(), how = why, confirmed = false }
		self:persist()
	end
	if auto then self.chosen_before = self.chosen end
	if why == "adopt" and mac then
		self:call("identity", "adopt", mac)
		self.tentative = { address = value, mac = mac }
	end
	self.last_write = { address = value, why = why, mac = mac, from = bound }
	return true, bound
end

-- Step 5: `known` follows the write at once; the write window opens; the bound address is unverified until confirmed,
-- and identity starts again (step 8). identity:set_chosen says who chose the address now (AF7, AF19): the driver for an
-- adoption or a follow, the dealer for a click or a clear, and whoever chose the one before for an undo.
function A:write_applied(value, why)
	self.prev_known = self.known
	self.known = value
	self.window_until = self:now() + self:cfg("WRITE_READBACK_MS", 2000)
	if why == "adopt" or why == "follow" or why == "reapply" then
		self.unverified, self.kept = true, false
		self:cancel(self.unc_t)
		self.unc_t = nil
		self:settle_set("confirm", true)
		self:set_chosen(false)
		self:call("identity", "reset")
	elseif why == "undo" then
		self:set_chosen(self.chosen_before)
	else
		self:set_chosen(true)
	end
	self:notify()
end

-- Step 7: the write did nothing. Two in a row set outcome (c) of AF10 for the run: both automatic writes off. An
-- adoption into an empty binding that does nothing twice switches adoption alone off (K3d, DS16): following stays.
function A:write_failed(binding)
	local lw = self.last_write
	local kind = (lw and lw.why == "adopt") and "adopt" or "other"
	local auto = lw ~= nil and (lw.why == "adopt" or lw.why == "follow" or lw.why == "reapply")
	self.fails[kind] = (self.fails[kind] or 0) + 1
	-- What the page holds is read again here, never taken from the argument: the follower passes nil when the call
	-- itself raised, which is not "the binding is empty" (a spurious dealer edit followed). The argument stands only
	-- when that read fails too.
	local now_bound, read_ok = self:read_bound()
	if read_ok then
		self.known = now_bound
	elseif binding ~= nil then
		self.known = binding
	end
	self.window_until = nil
	if auto then
		-- the write that did nothing leaves the bound address as it was, which was verified before it
		self.rec.wrote = nil
		self:abort_unverified()
		self:set_chosen(self.chosen_before)
	elseif lw and lw.why == "click" then
		-- a failed click keeps what an unconfirmed write left (its marker, its unverified address)
		self.rec.wrote = self.saved_wrote
	end
	-- a failed undo or clear is decided by wrote_undone, which always follows it
	if lw and lw.why == "adopt" and self.tentative then
		self:call("identity", "drop_adopted", self.tentative.mac)
		self.tentative = nil
	end
	if lw and lw.address and (lw.why == "adopt" or lw.why == "follow" or lw.why == "reapply") then
		self.held_offer = { address = lw.address, mac = lw.mac, why = "write_refused", at = self:now(), source = "held" }
	end
	if kind == "adopt" and self.fails.adopt >= M.WRITE_FAILS_LIMIT then
		self.adopt_on = false
		self.log.always("address: the empty binding did not take two writes: automatic adoption is off (K3d, DS16)")
	elseif kind == "other" and self.fails.other >= M.WRITE_FAILS_LIMIT then
		self.adopt_on, self.follow_on, self.write_ok = false, false, false
		self.log.always("address: two writes did nothing: automatic address changes are off on this controller (AF10 (c))")
	end
	self:persist()
	self:notify()
end

function A:end_confirm(keep_unverified)
	self.window_until = nil
	if not keep_unverified then
		self.unverified = false
		self:cancel(self.unc_t)
		self.unc_t = nil
	end
	self:settle_set("confirm", false)
end

function A:wrote_confirmed(info)
	local r, now = self.rec, self:epoch()
	local how = info.how
	local w = r.wrote
	if w and w.address == info.address then w.confirmed = true end
	r.ever = true
	r.pending = nil
	self.kept = false
	self.fails = {}
	-- an ARP-confirmed write shows the table tracks a write on this controller: G-10 counts again from none
	if how ~= "click" then self.arp_undos = 0 end
	self.follow_failed, self.refused = nil, nil
	self:drop_offers("the address was written (" .. tostring(how) .. ")")
	if how == "follow" then
		r.follows = r.follows or {}
		r.follows[#r.follows + 1] = now
	end
	if how == "follow" or how == "reapply" then
		-- FW13: the first confirmed candidate wins, the others heard meanwhile are dropped
		self.queue = {}
	end
	if how == "adopt" then
		self:call("identity", "settle_adopted")
		r.adopted = { address = info.address, mac = info.mac, at = now, proven = false }
		self.tentative = nil
	end
	if how ~= "click" then r.last_seen = { address = info.address, at = now } end
	self:persist()
	self.log.always("address: %s confirmed at %s (MAC %s)", tostring(how), tostring(info.address), short(info.mac))
	local rec
	if how == "adopt" then
		rec = self:record("adopted", { address = info.address, mac = info.mac })
		self:call("identity", "reset")
		self:call("power", "hint", "address")
	elseif how == "click" then
		self:call("identity", "reset")
		self:call("power", "hint", "address")
		self:call("identity", "check", function() end)
	else
		rec = self:record("followed", { address = info.address, was = info.from, mac = info.mac })
		self:call("identity", "reset")
		self:call("power", "hint", "address", "follow")
	end
	self:end_confirm(false)
	self:notify(rec)
	self:rearm()
end

-- Not confirmed (AF12). The address under test is still bound when an adoption was not cleared (K3d has not shown the
-- cycle works, or the clear did not take) or a follow's undo did not take: it stays unverified, since no ARP entry has
-- shown the MAC it was written for (AF21), the record keeps it as an unconfirmed write so that a restart restores the
-- tentative MAC and the strict check instead of learning whatever ARP shows (row 1, not row 5), and identity holds
-- against the MAC it was written for. ARP, the dealer's edit, clear or click end it (unconfirmed_tick).
function A:wrote_undone(info)
	local r = self.rec
	r.wrote = nil
	local kept = info.kept == true and self.known == info.address
	local fd = self:obj("finder")
	if fd and type(fd.reject) == "function" then pcall(fd.reject, fd, info.address, info.mac) end
	self.follow_failed = { address = info.address, seen = info.seen, at = self:epoch(),
		until_epoch = self:epoch() + math.floor(self:cfg("REJECT_MS", 600000) / 1000) }
	if info.seen ~= nil then
		-- a different MAC in the ARP table: another network interface (Wi-Fi), or a forger: only an offer, and not tried
		-- again until its address or MAC changes (DS18, FW25)
		self:wifi_mark(info.address, info.mac)
		self.held_offer = { address = info.address, mac = info.mac, why = "wifi", at = self:now(), source = "held" }
	end
	local rec = self:record("undone", { address = info.address, was = info.restored or info.from, mac = info.mac })
	if info.how == "adopt" then
		if info.cleared and self.tentative then
			self:call("identity", "drop_adopted", self.tentative.mac)
			self.tentative = nil
		end
		self:call("power", "hint", "address")
	else
		self:call("power", "hint", "address", "follow")
	end
	if kept then
		self.kept = true
		r.wrote = { address = info.address, from = info.from, mac = info.mac, at = self:epoch(), how = info.how,
			confirmed = false }
	end
	if info.how == "follow" or info.how == "reapply" then self:arp_undone(info.address) end
	self:persist()
	self:end_confirm(kept)
	if kept then
		self.log.warn("address: %s stays bound but unconfirmed (ARP has not shown the MAC it was written for): not verified",
			info.address)
		self:call("identity", "check", function() end)   -- the strict check against the MAC it was written for: the hold
		self:unconfirmed_arm()
	end
	self:notify(rec)
end

-- G-10 (AF10 (d) at run time): one more follow in a row that ARP did not confirm; at ARP_UNDO_LIMIT the automatic
-- writes stop for the run (block: `arp_unconfirmed`). Whatever ARP showed counts (nothing, or another MAC): either
-- way no confirmation could be had, and the next candidate would be written and undone again.
function A:arp_undone(address)
	self.arp_undos = self.arp_undos + 1
	if self.arp_stop or self.arp_undos < M.ARP_UNDO_LIMIT then return end
	self.arp_stop = true
	self.log.always("address: %d follows in a row were not confirmed by ARP (the last to %s): automatic address "
		.. "changes are off until the driver starts again; Use This Address still works (AF10 (d))", self.arp_undos,
		tostring(address))
end

function A:wrote_aborted(info)
	self.log.warn("address: the address changed during the confirmation of %s: the dealer's address stands",
		tostring(info and info.address))
	-- #78: every end of a follow resets power before the settle flags release a waiter parked on it, as a
	-- confirmed follow does: a silence confirmed while the follow settled is evidence about an address that is
	-- no longer the question, never a proxy OFF. sync() may end here with nothing done (a revert read inside
	-- the write window) or in a re-apply that tells power nothing of its own.
	self:call("power", "hint", "address", "follow")
	self:sync()
	self:end_confirm(false)
	self:notify()
end

-- A restart left the write unconfirmed and no ARP entry could decide it (§5.3 row 1): the bound address stays
-- unverified (no digest goes there, power takes no evidence from it), but nothing waits on it: settling() ends with
-- the window, because the ON that wakes the projector is what makes its ARP entry appear. ARP is read every
-- UNCONFIRMED_POLL_MS and the first entry runs the confirmation again.
function A:wrote_unconfirmed()
	self:end_confirm(true)
	self:unconfirmed_arm()
	self:notify()
end

-- A write that waits for ARP: the record says so and the bound address is still the one it wrote.
function A:unconfirmed()
	local w = self.rec.wrote
	return w ~= nil and w.confirmed == false and w.how ~= "click" and w.address == self.known and self.unverified
		and not self.flags_.confirm
end

function A:unconfirmed_arm()
	self:cancel(self.unc_t)
	self.unc_t = nil
	if self.stopped or not self:unconfirmed() then return end
	local ms = self.kept and self:cfg("SYNC_MS", 30000) or M.UNCONFIRMED_POLL_MS
	self.unc_t = self:after(ms, function()
		self.unc_t = nil
		self:unconfirmed_tick()
	end)
end

-- One read of ARP for the write that waits: an entry runs the confirmation again (a MAC equal to the one the write was
-- made for confirms it after the two reads, another one undoes it). An address already known to answer with another
-- MAC waits for the right one only, so it is not undone and reported again at every read.
function A:unconfirmed_tick()
	if not self:unconfirmed() then return end
	local w = self.rec.wrote
	local ok, raw = self:call("identity", "arp_now")
	local arp = ok and pjlink.mac(raw) or nil
	if arp ~= nil and (not self.kept or arp == w.mac) then
		if self:resume_confirm(w) then return end
	end
	self:unconfirmed_arm()
end

-- The confirmation of a write from now on (§5.3 row 1, and the poll above): true when it started.
function A:resume_confirm(w)
	local fl = self:obj("follower")
	if not fl or type(fl.resume) ~= "function" then return false end
	self.unverified = true
	self:settle_set("confirm", true)
	local ok, started = pcall(fl.resume, fl, w, function() end)
	if ok and started == true then return true end
	self:settle_set("confirm", false)
	return false
end

-- Candidates that answered from another interface (DS18, FW25): not tried again until the address or the MAC changes.
function A:wifi_mark(address, mac)
	local n = 0
	for _ in pairs(self.wifi) do n = n + 1 end
	if n >= M.WIFI_MAX then self.wifi = {} end
	self.wifi[tostring(address) .. "|" .. tostring(mac)] = true
end

function A:wifi_held(address, mac)
	return self.wifi[tostring(address) .. "|" .. tostring(mac)] == true
end

-- The gates and the candidate pipeline (§7) -----------------------------------------------------------

-- A candidate becomes an unverified offer (its clause named) and nothing is read.
function A:offer(c, why, extra)
	local o = { address = c.address, mac = c.mac, why = why, at = self:now(), source = "held" }
	for k, v in pairs(extra or {}) do o[k] = v end
	self.held_offer = o
	self.log.info("address: %s announced itself but is only offered (%s)", c.address, why)
	self:notify()
end

-- G2, G1, G3 to G6, G8 and G9, synchronously: true when the candidate may go on to the sibling round (G7), the read of
-- the bound address (G11) and the write; false when it was dropped or turned into an offer.
function A:gates(c)
	local r, mine = self.rec, self:mac()
	local reapply = (c.how == "reapply")
	if not mine or c.mac ~= mine then return false end                                    -- G2 (nothing to match)
	local b = self:block("follow")
	if b then
		self:offer(c, b)
		return false
	end                                                                                   -- G1
	if r.pending then
		self:offer(c, "pending", { typed = r.pending.address, time = r.pending.at })
		return false
	end                                                                                   -- G3
	if self:state() ~= "idle" then return false end                                       -- G3 (stopped)
	if not finder.ipv4(self.known) then return false end                                  -- G4
	if c.address == self.known then return false end                                      -- G5
	local ok, why = finder.in_network(c.address, self:anchor(), self:cfg("SUBNET_PREFIX", 24))
	if not ok then
		if why == "outside" or why == "no_anchor" then self:offer(c, "outside") end
		return false
	end                                                                                   -- G6
	local caps = self:caps()
	if caps.left == 0 and not reapply then
		self:offer(c, "flapping", { n = caps.hour, until_epoch = caps.until_epoch })
		return false
	end                                                                                   -- G8
	if self:wifi_held(c.address, c.mac) then
		-- answered from another interface after a write (DS18, FW25): offered, not tried again until its address or
		-- MAC changes (the offer is renewed while it keeps announcing itself)
		self:offer(c, "wifi")
		return false
	end
	local fd = self:obj("finder")
	if fd and type(fd.rejected) == "function" and fd:rejected(c.address, c.mac) then return false end   -- G9
	return true
end

-- T1, T2 to T5: a candidate carrying the MAC in use at another address.
function A:consider(c, how)
	if self.stopped or not self.started then return false end
	c = { address = c.address, mac = c.mac, source = c.source, how = how }
	if self.current and self.current.address == c.address and self.current.mac == c.mac then return false end
	for _, q in ipairs(self.queue) do
		if q.address == c.address and q.mac == c.mac then return false end
	end
	if #self.queue >= self:cfg("CANDIDATES_MAX", 3) then return false end
	if not self:gates(c) then return false end
	self.queue[#self.queue + 1] = c
	self:settle_set("candidate", true)
	self:pump()
	return true
end

function A:pump()
	if self.running or self.stopped then return end
	local c = table.remove(self.queue, 1)
	if not c then
		self:settle_set("candidate", false)
		return
	end
	self.running, self.current, self.pipeline_act = true, c, self.act
	local gen = self.gen
	self:run_candidate(c, function()
		if self.gen ~= gen then return end
		self.running, self.current, self.pipeline_act = false, nil, nil
		self:pump()
	end)
end

-- G7: the sibling round (AF3). cb(claimant | nil, complete)
function A:sibling_claim(c, cb)
	local fd, hub = self:obj("finder"), self:obj("hub")
	if not hub or type(hub.who) ~= "function" then return cb(nil, false) end
	local function got(list, complete)
		cb(finder.claimant(list, c.address, c.mac), complete == true)
	end
	if fd and type(fd.claims) == "function" then return fd:claims(got) end
	local ok = pcall(hub.who, hub, got)
	if not ok then cb(nil, false) end
end

-- G11: does the bound address still answer as the stored projector? cb(true) when it does (nothing to follow),
-- cb(false) when it does not. The candidate waits for the read at most CANDIDATE_KEEP_MS.
function A:bound_answers(cb)
	local okp, st = self:call("power", "state")
	local _, verdict = self:call("identity", "verdict")
	if okp and type(st) == "table" and st.observed == "UNREACHABLE" then return cb(false) end
	if verdict == "mismatch" then return cb(false) end
	local power = self:obj("power")
	if not power or type(power.probe_now) ~= "function" then
		self.log.info("address: the bound address cannot be read now: a working address is never moved")
		return cb(true)
	end
	local called, keep = false, nil
	local function once(answers)
		if called then return end
		called = true
		self:cancel(keep)
		cb(answers)
	end
	keep = self:after(self:cfg("CANDIDATE_KEEP_MS", 120000), function() once(true) end)
	local ok, queued, why = pcall(power.probe_now, power, function(ev)
		if type(ev) == "table" then ev = ev.evidence end
		if ev == "silent" or ev == "refused" then return once(false) end
		if ev == "answer" then
			local _, v = self:call("identity", "verdict")
			return once(v ~= "mismatch")
		end
		once(true)   -- up (busy) or not attempted: something is there, the address is not moved
	end)
	if not ok then
		self.log.warn("address: the read of the bound address failed: %s", tostring(queued))
		once(true)
	elseif queued == false then
		-- power:probe_now answers false, reason when the read was not queued (and then never calls done)
		self.log.info("address: the bound address was not read (%s): a working address is never moved", tostring(why))
		once(true)
	end
end

function A:run_candidate(c, finish)
	local gen, act = self.gen, self.act
	local function dead() return self.stopped or self.gen ~= gen or self.act ~= act end
	if not self:gates(c) then return finish() end
	self:sibling_claim(c, function(claimant, complete)
		if dead() then return finish() end
		if claimant then
			self.refused = { address = c.address, device = claimant.from }
			self.log.warn("address: %s is the address of device %s: not followed", c.address, tostring(claimant.from))
			self:notify()
			return finish()
		end
		if not complete then self.log.info("address: the siblings could not be asked: the ARP check stands (MD5)") end
		self:bound_answers(function(answers)
			if dead() then return finish() end
			if answers then
				self.log.info("address: the bound address still answers: %s is not followed", c.address)
				return finish()
			end
			local fl = self:obj("follower")
			if not fl or type(fl.run) ~= "function" then return finish() end
			local how = c.how or "follow"
			local ok, why = pcall(fl.run, fl, c, how, function(ok2, reason, detail)
				if not ok2 then
					self.cand_status = { address = c.address, status = reason }
					self.log.info("address: %s was not followed (%s)", c.address, tostring(reason))
					if detail and detail.meta and detail.meta.next_at then self.cand_status.next_at = detail.meta.next_at end
					self:notify()
				end
				finish()
			end)
			if not ok or why == false then finish() end
		end)
	end)
end

-- Triggers (§7.1) ---------------------------------------------------------------------------------------

function A:candidate(c, mac_, source_)
	if is_text(c) then c = { address = c, mac = mac_, source = source_ } end   -- identity's on_candidate(ip, mac, source)
	if self.stopped or not self.started or type(c) ~= "table" then return false end
	local addr, mac = c.address, pjlink.mac(c.mac)
	if not is_text(addr) or not mac then return false end
	local armed = self:state() == "armed"
	if armed or self.searching then
		-- the finder's list: what the decision of a ladder step or a passive round reads, and what the window of a search
		-- for the stored MAC walks once more at its end (consider() takes each candidate once)
		local fd = self:obj("finder")
		if fd and type(fd.heard) == "function" then
			pcall(fd.heard, fd, { cmd = tostring(c.source or "ackn"):upper(), mac = mac, ip = addr, at = self:now() })
		end
	end
	if armed then
		self:passive_round()
		return true
	end
	local mine = self:mac()
	if mine and mac == mine then return self:consider({ address = addr, mac = mac, source = c.source or "lkup" }) end
	return false
end

-- T2: the two searches of a wake window (30 s and 100 s), owned here; power_seq starts and ends them.
function A:wake_started()
	self:wake_ended()
	if self.stopped or not self.started then return end
	for i, ms in ipairs(self:cfg("FOLLOW_WAKE_SEARCH_MS", { 30000, 100000 })) do
		self.wake_t[i] = self:after(ms, function() self:search_for_mine("wake") end)
	end
end

function A:wake_ended()
	for i, t in pairs(self.wake_t) do
		self:cancel(t)
		self.wake_t[i] = nil
	end
end

-- T3 and T5: the first silent contact of a possible outage. true when a search is under way (the caller waits on
-- when_settled for the follow).
function A:outage(kind)
	return self:search_for_mine(kind == "start" and "start" or "outage")
end

-- T4: an identity mismatch at the bound address, once a held episode.
function A:mismatch()
	if self.mismatch_ep then return false end
	self.mismatch_ep = true
	return self:search_for_mine("mismatch")
end

-- One search for the stored MAC (T2 to T5, T7). The replies come in as T1 candidates while the window is open (and
-- are kept in the finder's list); when it ends, the list is walked once more for any the listener did not hand over,
-- and only then does the search stop settling, so a follow lands before silence is announced (AF27). false when
-- nothing was sent.
function A:search_for_mine(owner)
	if self.stopped or not self.started or self.searching then return false end
	if self:state() ~= "idle" or not self:switch_on() or not self:mac() or not self:can_hear() then return false end
	local fd = self:obj("finder")
	if not fd or type(fd.window) ~= "function" then return false end
	local gen, act = self.gen, self.act
	local token = {}
	self.searching, self.search_token = owner, token
	self:settle_set("search", true)
	local ok, started = pcall(fd.window, fd, function(list, meta)
		if self.gen ~= gen or self.search_token ~= token then return end
		self.searching, self.search_token = nil, nil
		if meta and meta.sent and self.act == act then
			local mine, n, cap = self:mac(), 0, self:cfg("CANDIDATES_MAX", 3)
			for _, e in ipairs(list or {}) do
				if mine and e.mac == mine and e.address ~= self.known and n < cap then
					n = n + 1
					local how = (self.reapply_for and self.reapply_for.address == e.address) and "reapply" or nil
					self:consider({ address = e.address, mac = e.mac, source = "ackn" }, how)
				end
			end
		end
		self.reapply_for = nil
		self:settle_set("search", false)
		self:notify()
	end, { owner = owner, classify = false })
	if not ok or started == false then
		-- nothing was sent (the listener's gap or hourly cap, no listener): nothing settles and nothing waits
		self.searching, self.search_token = nil, nil
		self:settle_set("search", false)
		return false
	end
	return true
end

-- Discovery (§6) -----------------------------------------------------------------------------------------

function A:rearm()
	local fd = self:obj("finder")
	if not fd or type(fd.ladder_start) ~= "function" then return end
	if self.started and not self.stopped and self:state() == "armed" and self:switch_on() then
		if not fd:ladder_active() then fd:ladder_start(function(n) self:ladder_step(n) end) end
	else
		fd:ladder_stop()
	end
end

function A:ladder_step()
	if self.stopped or self:state() ~= "armed" or not self:switch_on() or self.discovering then return end
	if not self:can_hear() then
		self.disc = { kind = "none", why = "not_listening", at = self:epoch() }
		return self:notify()
	end
	local fd = self:obj("finder")
	if not fd then return end
	local gen, act = self.gen, self.act
	self.discovering = true
	pcall(fd.window, fd, function(list, meta)
		self.discovering = false
		if self.gen ~= gen or self.act ~= act then return end
		self.searched_at = self:epoch()
		if meta and meta.sent == false then
			self.disc = { kind = "none", why = "search_" .. tostring(meta.why), at = self:epoch() }
			return self:notify()
		end
		self:discover_round(list)
	end, { owner = "ladder", classify = true })
end

-- A %2LKUP or %2ACKN heard outside a window by an armed device (the passive path, §6.1).
function A:passive_round()
	if self.passive_t or self.discovering or not self:switch_on() then return end
	self.passive_t = self:after(M.PASSIVE_DEBOUNCE_MS, function()
		self.passive_t = nil
		if self:state() ~= "armed" or self.discovering or not self:switch_on() then return end   -- Off meanwhile (#79)
		local fd = self:obj("finder")
		if not fd then return end
		local gen, act = self.gen, self.act
		self.discovering = true
		pcall(fd.evaluate, fd, function(list)
			self.discovering = false
			if self.gen ~= gen or self.act ~= act then return end
			self:discover_round(list)
		end)
	end)
end

function A:discover_round(list)
	local fd = self:obj("finder")
	if not fd or self:state() ~= "armed" then return end
	local why = self:block("adopt")
	local kind, a, b = fd:decide(list, { can_adopt = why == nil, why = why, alone = self:alone() })
	if kind == "none" then
		self.disc = { kind = kind, why = a, value = b, at = self:epoch(), count = #list }
	else
		self.disc = { kind = kind, value = a, why = b, at = self:epoch(), count = #list }
	end
	self.log.info("address: discovery decided %s (%s)", tostring(kind), tostring(self.disc.why or ""))
	if kind == "adopt" and type(a) == "table" then
		self:adopt(a, b)
	end
	self:notify()
end

-- §6.4: re-check, re-read the binding, write into the empty binding, confirm. `via` is "override" when a typed MAC
-- named the unit: the dealer's per-device choice, so the one-device condition does not apply (DS5).
function A:adopt(e, via)
	local fd, fl = self:obj("finder"), self:obj("follower")
	if not fl or type(fl.run) ~= "function" then return false end
	-- one at a time: a second round (the ladder's next step, another %2LKUP) while the first adoption's reads, write
	-- or confirmation are under way must not touch its state
	if self.pipeline_act ~= nil or self.running or fl:busy() then return false end
	if self:state() ~= "armed" or self:block("adopt") ~= nil then return false end
	if via ~= "override" and self:alone() ~= true then return false end
	if fd and fd:rejected(e.address, e.mac) then return false end
	if self:wifi_held(e.address, e.mac) then return false end
	if self:read_bound() ~= nil then
		self.log.info("address: an address was typed meanwhile: nothing is adopted")
		return false
	end
	local gen, act = self.gen, self.act
	self.pipeline_act = act
	self:settle_set("candidate", true)
	local cand = { address = e.address, mac = e.mac, source = "adopt" }
	local ok, started = pcall(fl.run, fl, cand, "adopt", function(ok2, reason, detail)
		self.pipeline_act = nil
		if self.gen == gen then
			if not ok2 then
				self.cand_status = { address = e.address, status = reason }
				if detail and detail.meta and detail.meta.next_at then self.cand_status.next_at = detail.meta.next_at end
			end
			self:settle_set("candidate", false)
			self:notify()
		end
	end)
	if not ok or started ~= true then
		self.pipeline_act = nil
		self:settle_set("candidate", false)
		return false
	end
	return true
end

-- Use This Address (AF14) ------------------------------------------------------------------------------

-- A held offer that goes away says why (#94: one cleared with no line, and nothing was left to read).
function A:drop_held(reason)
	local h = self.held_offer
	if not h then return false end
	self.held_offer = nil
	self.log.info("address: the offer of %s (%s) is gone: %s", tostring(h.address), tostring(h.why), reason)
	return true
end

-- The held offer, and the finder's when it names this projector away from the bound address: moved_to reads both, so
-- one left behind would make a later Off read as Not Answering. test(at), when given, says which are over.
function A:drop_offers(reason, test)
	local gone = false
	local h = self.held_offer
	if h and (not test or test(h.at)) then gone = self:drop_held(reason) end
	local ok, f = self:call("finder", "offer")
	if ok and f and f.class == "this" and f.address ~= self.known and (not test or test(f.at)) then
		self:call("finder", "clear_offer")
		self.log.info("address: the offer of %s (found) is gone: %s", tostring(f.address), reason)
		gone = true
	end
	return gone
end

-- Whether the host at the bound address has been reached since `at`, on either port (transport's fact: power's last_up
-- also moves on the kept 4660 link, which stays open when the projector leaves).
function A:reached_since(at)
	local ok, last = self:call("transport", "reached_at")
	return ok and last ~= nil and last > at
end

-- The held offer or the finder's; nil, stale when there is none or it is older than OFFER_MS. The finder's carries no
-- reason, without which rows.lua shows no `Now at ...?` and power reads the silence as Off (#94, #102). So it wins only
-- when it is younger and names the same projector at another address; one for another unit never hides the held one.
function A:current_offer()
	local fd = self:obj("finder")
	local f, stale = nil, false
	if fd and type(fd.offer) == "function" then f, stale = fd:offer() end
	local h = self.held_offer
	if h and self:now() - h.at > self:cfg("OFFER_MS", 600000) then
		self:drop_held("older than OFFER_MS")
		h, stale = nil, true
	end
	if h and f then return (f.at > h.at and f.mac == h.mac and f.address ~= h.address) and f or h, false end
	local o = h or f
	return o, o == nil and stale
end

-- #95 (owner, 2026-12-08): the address this projector announced itself at and the driver did not follow (a fresh
-- held offer with a reason rows.lua shows as "Now at ...?"), or nil. Power asks it when the bound address falls
-- silent: the projector is somewhere else, so it is not answering, not off.
local MOVED = { address_switched_off = true, build_not_measured = true, write_refused = true, arp_unconfirmed = true,
	pending = true, outside = true, flapping = true }

function A:moved_to()
	local o = self:current_offer()
	if type(o) ~= "table" or o.address == nil or o.address == self.known then return nil end
	-- the finder's offer carries no reason: this projector at another address than the bound one is a move too (#102)
	if not (MOVED[o.why] or (o.why == nil and o.class == "this")) then return nil end
	return o.address
end

function A:use_this(done)
	done = type(done) == "function" and done or function() end
	if self.stopped or not self.started then return false, "nothing_to_use" end
	local offer, stale = self:current_offer()
	if not offer then return false, stale and "offer_stale" or "nothing_to_use" end
	if offer.class == "other_unit" then return false, "other_mac" end
	if offer.class == "claimed" then return false, "claimed" end
	if not self.write_ok then return false, "write_refused" end
	-- the private-address part of G6 stays (AF14): link-local only against a link-local anchor (AF20)
	if not (finder.private(offer.address) or (finder.link_local(offer.address) and finder.link_local(self:anchor()))) then
		return false, "nothing_to_use"
	end
	local mine = self:mac()
	if mine and offer.mac and offer.mac ~= mine then return false, "other_mac" end
	local fl = self:obj("follower")
	if not fl or type(fl.run) ~= "function" or self.running or fl:busy() then return false, "nothing_to_use" end
	local gen = self.gen
	self.running, self.pipeline_act = true, nil
	self:settle_set("candidate", true)
	local function over(ok, reason, detail)
		if self.gen ~= gen then return end
		self.running = false
		self:settle_set("candidate", false)
		if ok then
			local fd = self:obj("finder")
			if fd then fd:clear_offer() end
			self:drop_held("Use This Address took it")
			self:notify()
		end
		pcall(done, ok, reason, detail)
		self:pump()
	end
	local cand = { address = offer.address, mac = offer.mac, source = "click" }
	self:sibling_claim(cand, function(claimant)
		if self.gen ~= gen or self.stopped then return end
		if claimant then return over(false, "claimed", { device = claimant.from }) end
		local was = self.known
		local ok, started = pcall(fl.run, fl, cand, "click", function(ok2, reason, detail)
			if ok2 then return over(true, nil, { address = offer.address, was = was }) end
			local map = { not_ltv = "other_mac", other_model = "other_mac", busy = "offer_stale", unreachable = "offer_stale",
				capped = "offer_stale", password = "offer_stale", edited = "write_refused" }
			over(false, map[reason] or "write_refused", detail)
		end)
		if not ok or started ~= true then over(false, "write_refused") end
	end)
	return true
end

-- What Composer shows -------------------------------------------------------------------------------------

function A:info()
	local r = self.rec
	local caps = self:caps()
	local offer = self:current_offer()
	local fd, fl = self:obj("finder"), self:obj("follower")
	local list, more, next_at = {}, 0, nil
	if fd then
		if type(fd.list) == "function" then list = fd:list() end
		if type(fd.more) == "function" then more = fd:more() end
		local due = type(fd.ladder_next_at) == "function" and fd:ladder_next_at() or nil
		if due then next_at = self:epoch() + math.floor((due - self:now()) / 1000) end
	end
	local out_offer
	if offer then
		out_offer = { address = offer.address, mac = offer.mac, why = offer.why or "found", class = offer.class,
			claimed_by = offer.claimed_by, typed = offer.typed, time = offer.time, n = offer.n, until_epoch = offer.until_epoch }
	end
	local other
	for _, e in ipairs(list) do
		if e.class == "other_unit" and not other then other = { address = e.address, mac = e.mac } end
	end
	return {
		state = self:state(), ever = r.ever == true, pending = deep(r.pending), offer = out_offer, wrote = deep(r.wrote),
		adopted = deep(r.adopted), last_seen = deep(r.last_seen), searching = self.searching ~= nil or self.discovering,
		follows_left = caps.left, follows_hour = caps.hour, follows_day = caps.day, flapping_until = caps.until_epoch,
		confirming = (fl and type(fl.confirming) == "function" and fl:confirming()) or self.flags_.confirm,
		address = self.known, switch = self:switch_on(), adopt_on = self.adopt_on, follow_on = self.follow_on,
		measured = self:measured(), listening = self:can_hear(), write_ok = self.write_ok, settling = self:settling() == true,
		verified = self:verified(), found = list, more = more, discovery = deep(self.disc),
		searched_at = self.searched_at, next_search_at = next_at, follow_failed = deep(self.follow_failed),
		refused = deep(self.refused), candidate = deep(self.cand_status), alone = self:alone_cached(), other_unit = other,
		arp_stopped = self.arp_stop == true, arp_undos = self.arp_undos,
	}
end

function A:proven()
	local a = self.rec.adopted
	if a and not a.proven then
		a.proven = true
		self:persist()
		self.log.info("address: a command has gone to the adopted address: the adoption is relied on")
	end
end

function A:stop()
	if self.stopped then return end
	self.stopped = true
	self.gen = self.gen + 1
	for entry in pairs(self.timers) do
		if entry.handle then pcall(function() entry.handle:cancel() end) end
	end
	self.timers = {}
	self.waiters = {}
	self.queue = {}
	local fd = self:obj("finder")
	if fd and type(fd.ladder_stop) == "function" then pcall(fd.ladder_stop, fd) end
end

return M

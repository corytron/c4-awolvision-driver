-- The projector this device is: its MAC, the check after every silence, the hold, the history
-- (docs/v1-design.md §4.13, V16, V17, V46, V47, §3.11 `awol.identity`; docs/address-follow-design.md AF3,
-- AF4, AF12, AF19, AF26, §12.3; docs/edge-cases-projector.md A1 to A9, rules 2 and 4;
-- docs/edge-cases-control4.md L11, L15, N1, N11).
--
--   local id = identity.new(ctx)
--   -- ctx: log, epoch, timer, config, store,
--   --      arp = fn() -> mac | nil        C4:GetDeviceMAC(6001), the controller's ARP table
--   --                                     (API 32_serial_network_device/_7-GetDeviceMAC.md)
--   --      override = fn() -> text        the MAC Address Override property
--   --      search = fn(owner) -> false | other   listener:search("identity"): false when nothing was sent (a
--   --                                     missing or raising callback also counts as nothing sent; nil or
--   --                                     anything else as sent)
--   --      listening = fn() -> bool       the device can hear UDP 4352 (listener:status().receiving)
--   --      on_change = fn(verdict, info)  info as id:info()
--   --    optional:
--   --      address = fn() -> host | nil   the address on Connections ▸ Network (6001): which
--   --                                     projector report comes "from the bound address"
--   --      project = fn() -> text         the MAC Address row as the project kept it (EC L15)
--   --      settling = fn() -> bool        the address module is settling a write (address:settling())
--   --      when_settled = fn(fn)          address:when_settled(fn): fn runs once, at the end of the settle or
--   --                                     after SETTLE_MAX_MS; without it a parked check polls settling()
--   --      on_candidate = fn(ip, mac, source)   a report of the MAC in use from another address
--   id:mac() -> mac | nil, how          the override wins over the stored MAC, which wins over a tentative one
--   id:reset()                          after a silence or an address change: not verified
--   id:check(done)                      after the first answer: learn, confirm or doubt; done(verdict);
--                                       parked while ctx.settling() and run when it ends
--   id:report(ip, mac)                  the projector's own report (an ACKN, from the listener)
--   id:strings(t)                       { model, sver, name, clss } -> "changed" when sver differs
--   id:held() -> bool                   id:verdict() -> "unknown" | "same" | "learned" | "unverified" | "mismatch"
--   id:arp_now() -> mac | nil           a pure read of the ARP table: no verdict, nothing recorded
--   id:vouched(mac, arp) -> bool        a (MAC in use, ARP MAC) pair a report from the bound address vouched for
--   id:set_chosen(flag)                 the bound address is one the dealer chose (default true); the address module
--                                       says false for an automatic follow or adoption: no vouch is recorded then
--   id:adopt(mac) / id:settle_adopted() / id:drop_adopted(mac)    identity_clicks.lua: the tentative MAC
--   id:accept_current() -> info | nil, why     Use This Projector     (identity_clicks.lua)
--   id:use_previous() -> info | nil, why       Use Previous Projector (identity_clicks.lua)
--   id:info() -> table                  what Composer shows (below)
--   id:stop()
--
-- The rules:
-- * The MAC is the only per-unit identity the network offers (EP F7). It is learned from the
--   controller's ARP table after an exchange at the dealer's address, only when none is stored
--   and no override is typed (EP A8). The projector's own report (`%2ACKN=`, its wired MAC in
--   upper case, 08 R2.4) is the second source; nothing is ever learned from it, nor from
--   another address, except through adopt() for an armed device (address-follow AF19), which is
--   tentative until the ARP table confirms it. A typed MAC Address Override wins over both.
-- * Verdicts: learned (nothing stored: the ARP MAC); same (ARP equals the MAC in use, or ARP
--   differs and the report from the bound address equals it: another interface, Wi-Fi, EP A6);
--   unverified (ARP has no entry: another segment, EP N3; not a hold); mismatch (ARP differs and
--   the report differs or does not come within IDENTITY_REPORT_MS, or no listener is bound, or
--   no search may be sent): held.
-- * A tentative MAC is never vouched for: the check against it is strict (ARP equal, or mismatch, with
--   no search and no waiting for a report) and a report never decides for it (AF12).
-- * held() is true from a mismatch until a click (Use This Projector, Use Previous Projector) or
--   a later check that finds the MAC in use again (§10.3: "a click, or the right device
--   answers"); while a doubt waits for the report; and while the identity strings show another
--   AWOL line (EP A4, `CLSS ?` other than `CLASS2`). An absent ARP entry, a silence or a reset
--   never releases a hold. Reads are never held: held() gates only state-changing jobs (§4.7). A check
--   that is parked (below) does not hold: the queue parks the state-changing jobs itself (AF26).
-- * check() parks while ctx.settling() is true (the address module has written or is about to write the
--   address: the host at the bound address is unverified, AF21, AF26) and runs when the settle ends, so a
--   forged host's report cannot be vouched for meanwhile. reset() does not drop a parked check, and for the
--   same reason a report from the bound address that comes while settling is not evidence: it is ignored.
-- * A doubt that is already waiting for its report when the settle begins (the check ran before it) does not end
--   as a mismatch when its clock runs out: it waits for the settle, still held, and keeps the report that came
--   meanwhile. When the settle ends with the same address bound, that report decides it as it would have
--   (a Wi-Fi unit is the same projector); with another address bound there is no verdict (the doubt was about
--   another host); with no report, or no end within SETTLE_MAX_MS, it is the mismatch it would have been, with no
--   new search (SRCH_MIN_GAP_MS). The cost: a doubt is held a little longer, up to SETTLE_MAX_MS, in that case.
-- * A report vouches for an ARP MAC only while the bound address is one the dealer chose (AF7, AF19): the address
--   module calls id:set_chosen(false) when it writes the address itself and set_chosen(true) for a typed address
--   or a click; the report still decides that one check, and the vouches recorded earlier stay.
-- * Searches: at most one per SRCH_MIN_GAP_MS from this module (§5.6), on top of the listener's own
--   gap and cap; a search Find Projector sends is the listener's and does not count. An ARP MAC that a
--   report once vouched for, for the same MAC in use, is accepted again without a search.
-- * Never: overwrites the stored MAC except on first learning, adoption or a click; moves the address
--   (V17: a report of the stored MAC from another address sets info.moved and goes to ctx.on_candidate,
--   which is the address module's business); logs a MAC whole (only its last two octets, §4.1).
--
-- id:info() = { mac, how, at, stored, override, arp, reported, verdict, held, checking, wifi,
--   moved = ip | nil, tentative = mac | nil, parked = bool, chosen = bool, family = "ltv" | "other" | nil, model, sver,
--   name, clss, history = { { mac | nil, until = epoch }, ... } }
--
-- Persists `awol.identity` = { mac, how, at, model, sver, name, history } (§3.11) through
-- ctx.store, only when it changes. A tentative MAC is held in memory and written when it is settled.

local clicks = require("projector.identity_clicks")

local M = {}

M.KEY = "awol.identity"
M.HISTORY_MAX = 3
M.SETTLE_POLL_MS = 250   -- how often a parked check looks at ctx.settling() when there is no when_settled

-- MAC text ------------------------------------------------------------------------------

-- "00:00:5E:00:53:01", "00-00-5e-00-53-01" or "00005e005301" -> "00:00:5e:00:53:01"; nil for
-- anything else, and for the all-zero, broadcast and group (multicast) addresses, which no
-- projector has.
function M.normalize(text)
	if type(text) ~= "string" then return nil end
	text = text:lower():gsub("^%s+", ""):gsub("%s+$", "")
	local o = { text:match("^(%x%x)[:%-](%x%x)[:%-](%x%x)[:%-](%x%x)[:%-](%x%x)[:%-](%x%x)$") }
	if #o ~= 6 then
		o = { text:match("^(%x%x)(%x%x)(%x%x)(%x%x)(%x%x)(%x%x)$") }
	end
	if #o ~= 6 then return nil end
	local mac = table.concat(o, ":")
	if mac == "00:00:00:00:00:00" or tonumber(o[1], 16) % 2 == 1 then return nil end
	return mac
end

-- The form every log line uses (§4.1): "…:53:01".
function M.short(mac)
	if type(mac) ~= "string" or #mac < 5 then return "none" end
	return "\226\128\166" .. mac:sub(-6)
end

-- The LTV family by its identity strings (EP A4): `CLSS ?` answers CLASS2 and SVER starts with
-- V1. Another answer to either is another line; nothing known yet is nil.
function M.family(clss, sver)
	if clss ~= nil and clss ~= "CLASS2" then return "other" end
	if sver ~= nil and not sver:match("^V1%.") then return "other" end
	if clss == "CLASS2" then return "ltv" end
	return nil
end

local function clean_text(v)
	if type(v) == "number" then v = tostring(v) end
	if type(v) ~= "string" then return nil end
	v = v:gsub("[%c]", ""):gsub("^%s+", ""):gsub("%s+$", "")
	if v == "" then return nil end
	return v:sub(1, 128)
end

local function copy_history(h)
	local out = {}
	for i, e in ipairs(h or {}) do out[i] = { mac = e.mac, ["until"] = e["until"] } end
	return out
end

-- The object ----------------------------------------------------------------------------

local I = {}
I.__index = I

function M.new(ctx)
	assert(type(ctx) == "table" and ctx.store and ctx.config and type(ctx.timer) == "function",
		"identity.new: ctx needs store, config and timer")
	local self = setmetatable({
		ctx = ctx,
		log = ctx.log or require("common.log"),
		config = ctx.config,
		stopped = false,
		verdict_ = "unknown",
		hold = false,
		pending = nil,      -- a doubt waiting for the report: { done = { fn... }, ref, arp, address, late, timer }
		parked = nil,       -- checks waiting for the address settle: { done = { fn... }, armed, timer }
		arp = nil,          -- the ARP MAC of the last check
		reported = nil,     -- the bound address's own report since the last reset
		moved = nil,        -- { ip, address }: the MAC in use reported from another address
		tentative = nil,    -- { mac, at }: an adopted MAC the ARP table has not yet confirmed (AF19)
		clss = nil,
		vouches = {},       -- "ref>arp" -> true: an ARP MAC the projector's report vouched for
		chosen = true,      -- the bound address is one the dealer chose (id:set_chosen): only then a report vouches
		last_search = nil,  -- epoch of this module's last search
		signature = nil,    -- what on_change last told
	}, I)
	self:restore()
	return self
end

-- A ctx callback: ran (false when there is none, or it raised: logged), then its first two results.
function I:invoke(name, ...)
	local fn = self.ctx[name]
	if type(fn) ~= "function" then return false end
	local ok, a, b = pcall(fn, ...)
	if not ok then
		self.log.warn("identity: %s failed: %s", name, tostring(a))
		return false
	end
	return true, a, b
end

function I:call(name, ...)
	local ran, a, b = self:invoke(name, ...)
	if not ran then return nil end
	return a, b
end

function I:epoch()
	return self:call("epoch") or os.time()
end

-- awol.identity from the store, or (the store came back empty, EC L15) the MAC the project's
-- MAC Address row still shows.
function I:restore()
	local stored = self.ctx.store:get(M.KEY)
	local id = type(stored) == "table" and stored or {}
	self.id = {
		mac = M.normalize(id.mac), how = id.how, at = id.at,
		model = id.model, sver = id.sver, name = id.name,
		history = copy_history(id.history),
	}
	if stored == nil then
		local text = self:call("project")
		local mac = type(text) == "string" and M.normalize(text:match("%x%x:%x%x:%x%x:%x%x:%x%x:%x%x") or "")
		if mac then
			self.id.mac, self.id.how, self.id.at = mac, "project", self:epoch()
			self.log.info("identity: MAC %s taken from the saved project (the store was empty)", M.short(mac))
			self:persist()
		end
	end
end

function I:persist()
	local id = self.id
	local ok, why = self.ctx.store:put(M.KEY, {
		mac = id.mac, how = id.mac and id.how or nil, at = id.mac and id.at or nil,
		model = id.model, sver = id.sver, name = id.name, history = copy_history(id.history),
	})
	if ok == nil then self.log.warn("identity: not persisted: %s", tostring(why)) end
end

-- The MAC in use goes to the front of the history; at most HISTORY_MAX are kept. A first learning
-- (no MAC yet) is an entry with no MAC, so it can be undone.
function I:push_history(mac, now)
	table.insert(self.id.history, 1, { mac = mac, ["until"] = now or self:epoch() })
	while #self.id.history > M.HISTORY_MAX do table.remove(self.id.history) end
end

function I:address()
	local a = self:call("address")
	if type(a) == "string" and a ~= "" then return a end
	return nil
end

function I:override()
	local text = self:call("override")
	if type(text) ~= "string" or not text:match("%S") then
		self.bad_override = nil
		return nil
	end
	local mac = M.normalize(text)
	if not mac and self.bad_override ~= text then
		self.bad_override = text
		self.log.warn("identity: MAC Address Override is not a MAC address; ignored")
	end
	return mac
end

function I:mac()
	local o = self:override()
	if o then return o, "override" end
	if self.id.mac then return self.id.mac, self.id.how or "arp" end
	if self.tentative then return self.tentative.mac, "ackn" end
	return nil
end

-- The check against this MAC is strict: it is the tentative one (AF12).
function I:strict(ref)
	return self.tentative ~= nil and ref == self.tentative.mac
end

function I:read_arp()
	return M.normalize(self:call("arp"))
end

-- A pure read of the ARP table (address-follow §12.3): no verdict, nothing recorded.
function I:arp_now()
	return self:read_arp()
end

-- A (MAC in use, ARP MAC) pair a report from the bound address once vouched for (the Wi-Fi allowance,
-- AF19): recorded in this run only, and never for a tentative MAC.
function I:vouched(mac, arp)
	mac, arp = M.normalize(mac), M.normalize(arp)
	if not mac or not arp then return false end
	return self.vouches[mac .. ">" .. arp] == true
end

-- Who chose the bound address (address-follow AF7, AF19): the address module says so with every write, false for
-- an automatic follow or adoption and true for a typed address or a click; true until it says otherwise (v1).
-- Only an address the dealer chose lets a report vouch for an ARP MAC; the vouches already recorded stay.
function I:set_chosen(flag)
	self.chosen = flag ~= false
end

function I:verdict()
	return self.verdict_
end

function I:held()
	return self.hold or self.pending ~= nil or M.family(self.clss, self.id.sver) == "other"
end

function I:settling()
	return self:call("settling") == true
end

-- Verdicts ------------------------------------------------------------------------------

function I:settle(verdict)
	if verdict == "same" or verdict == "learned" then
		self.hold = false
		self.verdict_ = verdict
		if verdict == "same" and self.arp == self:mac() then self.moved = nil end
	elseif verdict == "mismatch" then
		self.hold = true
		self.verdict_ = "mismatch"
	elseif not self.hold then
		self.verdict_ = verdict
	end
end

function I:run_done(list)
	for _, fn in ipairs(list or {}) do
		if type(fn) == "function" then
			local ok, err = pcall(fn, self.verdict_)
			if not ok then self.log.error("identity: a check's callback failed: %s", tostring(err)) end
		end
	end
end

-- verdict for every waiting done, or nil to drop them silently.
function I:end_pending(verdict)
	local p = self.pending
	if not p then return end
	self.pending = nil
	if p.timer then pcall(function() p.timer:cancel() end) end
	if verdict then
		self:settle(verdict)
		self:notify()
		self:run_done(p.done)
	end
end

function I:finish(verdict, list)
	self:settle(verdict)
	self:notify()
	self:run_done(list)
end

function I:mismatch_log(ref, arp, reported)
	self.log.warn("identity: %s answers as %s (ARP)%s, not %s: state-changing commands held",
		tostring(self:address() or "the address"), M.short(arp),
		reported and (", reports " .. M.short(reported)) or "", M.short(ref))
end

-- The report decides a doubt: the MAC in use, or another one.
function I:decide(ref, arp, reported)
	if reported == ref then
		-- The pair is remembered only for an address the dealer chose (AF7, AF19): at an address the driver
		-- wrote itself the report may come from the very host that was tested, and it vouches for nothing later.
		if self.chosen then self.vouches[ref .. ">" .. arp] = true end
		self.log.info("identity: ARP shows %s, the projector reports %s: the same projector (another interface)%s",
			M.short(arp), M.short(ref), self.chosen and "" or "; not remembered, the address is not one the dealer chose")
		return "same"
	end
	self:mismatch_log(ref, arp, reported)
	return "mismatch"
end

-- The check -------------------------------------------------------------------------------

function I:check(done)
	if self.stopped then return end
	if self:settling() then return self:park(done) end
	self:run_check({ done })
end

-- Waiting for the settle: every check that comes meanwhile joins one list, run as one check.
function I:park(done)
	local p = self.parked
	if not p then
		p = { done = {} }
		self.parked = p
	end
	if done ~= nil then p.done[#p.done + 1] = done end
	if p.armed then return end
	p.armed = true
	self:after_settle(p, function() self:unpark(p) end)
end

-- fn runs once when the settle ends (ctx.when_settled), or, when the address module offers no such callback
-- or it raises, when polling settling() sees it end or SETTLE_MAX_MS has passed. holder.timer is the poll's
-- timer, so whoever owns the holder can cancel it.
function I:after_settle(holder, fn)
	if type(self.ctx.when_settled) == "function" then
		local ok, err = pcall(self.ctx.when_settled, fn)
		if ok then return end
		self.log.warn("identity: when_settled failed: %s", tostring(err))
	end
	local polls = 0
	local max = math.ceil((self.config.SETTLE_MAX_MS or 30000) / M.SETTLE_POLL_MS)
	local function poll()
		holder.timer = self.ctx.timer(M.SETTLE_POLL_MS, function()
			holder.timer = nil
			if self.stopped then return end
			polls = polls + 1
			if self:settling() and polls < max then return poll() end
			fn()
		end)
	end
	poll()
end

function I:unpark(p)
	if self.stopped or self.parked ~= p then return end
	self.parked = nil
	if p.timer then pcall(function() p.timer:cancel() end) end
	self:run_check(p.done)
end

function I:run_check(list)
	if self.pending then
		for _, fn in ipairs(list) do table.insert(self.pending.done, fn) end
		return
	end
	local arp = self:read_arp()
	self.arp = arp
	local ref = self:mac()
	if not ref then
		if not arp then return self:finish("unverified", list) end
		-- A report already in hand cross-checks it (info.wifi, EP A6, A8); no search is sent for it,
		-- so the next doubt still has its search.
		self:learn(arp)
		return self:finish("learned", list)
	end
	if not arp then return self:finish("unverified", list) end
	local strict = self:strict(ref)
	if arp == ref or (not strict and self.vouches[ref .. ">" .. arp]) then return self:finish("same", list) end
	if strict then
		-- A tentative MAC (an adoption the ARP table has not confirmed): never vouched for, no report waited for.
		self:mismatch_log(ref, arp, nil)
		return self:finish("mismatch", list)
	end
	if self.reported then return self:finish(self:decide(ref, arp, self.reported), list) end
	if not self:try_search() then
		self:mismatch_log(ref, arp, nil)
		return self:finish("mismatch", list)
	end
	local p = { done = list, ref = ref, arp = arp, address = self:address() }
	self.pending = p
	p.timer = self.ctx.timer(self.config.IDENTITY_REPORT_MS or 3000, function()
		p.timer = nil
		self:doubt_over(p)
	end)
	self:notify()
end

-- The doubt's clock ran out. A settle that began meanwhile (the address module wrote, or is about to write, the
-- address) leaves the host at the bound address unverified, so a report from it did not count (I:report) and
-- its absence is no answer: the doubt waits for the settle instead of ending as a mismatch (AF21, AF26). It
-- stays held() meanwhile, and reset() or stop() still end it.
function I:doubt_over(p)
	if self.stopped or self.pending ~= p then return end
	if self:settling() then
		self.log.info("identity: the address is settling: the doubt about %s waits for it", M.short(p.ref))
		return self:after_settle(p, function() self:doubt_settled(p) end)
	end
	self:mismatch_log(p.ref, p.arp, nil)
	self:end_pending("mismatch")
end

-- The settle ended. The address the doubt began at is still the bound address (no write, or one that was undone
-- before anything relied on it): the report that came meanwhile from it counts now, as it would have without
-- the settle. A write that stayed has made the doubt about another host: no verdict, the next check decides.
-- No such report, or a settle that never ended within SETTLE_MAX_MS: the mismatch it would have been.
function I:doubt_settled(p)
	if self.stopped or self.pending ~= p then return end
	if self:address() ~= p.address then return self:end_pending("unknown") end
	local late = p.late
	if late and not self:settling() then
		self.reported = late.mac
		if late.mac == p.ref then self.moved = nil end
		return self:end_pending(self:decide(p.ref, p.arp, late.mac))
	end
	self:mismatch_log(p.ref, p.arp, nil)
	self:end_pending("mismatch")
end

function I:learn(mac)
	local id, now = self.id, self:epoch()
	self:push_history(id.mac, now)
	id.mac, id.how, id.at = mac, "arp", now
	self.log.info("identity: learned MAC %s from the controller's ARP table at %s", M.short(mac),
		tostring(self:address() or "the address"))
	self:persist()
end

function I:reset()
	if self.stopped then return end
	self:end_pending("unknown")
	self.arp, self.reported = nil, nil
	if not self.hold then self.verdict_ = "unknown" end
	self:notify()
end

function I:report(ip, mac)
	if self.stopped then return end
	mac = M.normalize(mac)
	if not mac or type(ip) ~= "string" then return end
	local address, ref = self:address(), self:mac()
	if address and ip == address then
		if self:settling() then
			-- The host at the bound address is not verified until the settle ends (AF21): any host can send
			-- a report, so this one is not evidence and cannot vouch for an ARP MAC. A doubt that is waiting keeps
			-- it, to weigh once the settle has ended (doubt_settled), never before.
			local p = self.pending
			if p and p.late == nil and ip == p.address then p.late = { mac = mac } end
			self.log.debug("identity: a report from %s is ignored while the address is settling", ip)
			return
		end
		self.reported = mac
		if mac == ref then self.moved = nil end
		local p = self.pending
		if p then return self:end_pending(self:decide(p.ref, p.arp, mac)) end
	elseif ref and mac == ref then
		if not (self.moved and self.moved.ip == ip) then
			self.log.warn("identity: the projector (%s) announced itself at %s, not at %s", M.short(mac), ip,
				tostring(address or "no address"))
		end
		self.moved = { ip = ip, address = address }
		self:call("on_candidate", ip, mac, "ackn")
	end
	self:notify()
end

function I:strings(t)
	if self.stopped or type(t) ~= "table" then return nil end
	local id = self.id
	local model, sver, name, clss = clean_text(t.model), clean_text(t.sver), clean_text(t.name), clean_text(t.clss)
	local changed = sver ~= nil and id.sver ~= nil and sver ~= id.sver
	if changed then self.log.info("identity: firmware %s -> %s", id.sver, sver) end
	local dirty = (model and model ~= id.model) or (sver and sver ~= id.sver) or (name and name ~= id.name)
	id.model, id.sver, id.name = model or id.model, sver or id.sver, name or id.name
	if clss then self.clss = clss end
	if dirty then self:persist() end
	if M.family(self.clss, id.sver) == "other" then
		self.log.warn("identity: another AWOL line answers (class %s, firmware %s): state-changing commands held",
			tostring(self.clss), tostring(id.sver))
	end
	self:notify()
	return changed and "changed" or nil
end

-- What Composer shows -------------------------------------------------------------------

function I:info()
	local mac, how = self:mac()
	local address = self:address()
	if self.moved and (self.moved.address ~= address or self.moved.ip == address) then self.moved = nil end
	local wifi = false
	if mac and self.arp and self.reported and not self:strict(mac) then
		wifi = (self.arp ~= mac and self.reported == mac) or (self.arp == mac and self.reported ~= mac)
	end
	local id = self.id
	return {
		mac = mac, how = how, at = (how ~= "override") and id.at or nil, stored = id.mac, override = self:override(),
		arp = self.arp, reported = self.reported, verdict = self.verdict_, held = self:held(),
		checking = self.pending ~= nil, wifi = wifi, moved = self.moved and self.moved.ip or nil,
		tentative = self.tentative and self.tentative.mac or nil, parked = self.parked ~= nil, chosen = self.chosen,
		family = M.family(self.clss, id.sver), model = id.model, sver = id.sver, name = id.name, clss = self.clss,
		history = copy_history(id.history),
	}
end

function I:notify()
	if self.stopped then return end
	local info = self:info()
	local parts = {}
	for _, k in ipairs({ "mac", "how", "stored", "override", "arp", "reported", "verdict", "held", "checking",
		"wifi", "moved", "tentative", "parked", "family", "model", "sver", "name", "clss" }) do
		parts[#parts + 1] = tostring(info[k])
	end
	for _, e in ipairs(info.history) do parts[#parts + 1] = tostring(e.mac) end
	local signature = table.concat(parts, "|")
	if signature == self.signature then return end
	self.signature = signature
	local fn = self.ctx.on_change
	if type(fn) == "function" then
		local ok, err = pcall(fn, info.verdict, info)
		if not ok then self.log.error("identity: on_change failed: %s", tostring(err)) end
	end
end

function I:stop()
	self:end_pending(nil)
	local p = self.parked
	self.parked = nil
	if p and p.timer then pcall(function() p.timer:cancel() end) end
	self.stopped = true
end

clicks.install(I, M)

return M

-- The candidate pipeline of the address feature: the reads at a candidate, write_binding, the ARP
-- confirmation and the undo (docs/address-follow-design.md §5.4, §7.4, §7.5, AF7, AF8, AF12, AF21, AF26;
-- docs/v1-design.md §4.22, V34, V46).
--
--   local fl = follower.new(ctx)
--   -- ctx: log, now, timer, config,
--   --      set = fn(host)      C4:SetBindingAddress(6001, host) (API
--   --      32_serial_network_device/_16-SetBindingAddress.md;
--   --                          "" clears the binding, as Control4's own helper modules do, which the page does not
--   --                          say)
--   --      address, identity, transport, power, queue, finder      the objects of those names, or fn() -> object
--   --                          (late-bound: the build order has cycles). `finder` is optional: without it the
--   --                          follower builds a private one from ctx.transport for its reads.
--   fl:run(candidate, how, done) -> true | false, why
--                               candidate = { address, mac, source }; how = "follow" | "adopt" | "click" | "reapply".
--                               The gates have passed. The reads of §7.4 (three standard queries, no digest), the
--                               write at
--                               a quiet point, then (not for a click) the confirmation of §7.5; done(ok, why, detail).
--   fl:write(value, why, meta, done)     write_binding (§5.4): the ONLY caller of ctx.set (C4:SetBindingAddress).
--                               why = "adopt" | "follow" | "click" | "reapply" | "undo" | "clear"; value "" or nil
--                               clears;
--                               done(ok, reason, { t_write }) once the binding has read back (step 7).
--   fl:resume(wrote, done)      a restart in the middle of a write (§5.3 row 1): the confirmation only, from now on
--   fl:confirming() -> bool     fl:busy() -> bool
--   fl:abandon(why) -> bool     the reads of the run in progress stop at once, before anything is written: Follow
--                               Address Off, or the dealer edited or cleared the address (AF13, CT10). done(false, why)
--                               is called; a click's run and a run past its reads are left as they are (the write's
--                               prepare_write and the confirmation decide those)
--   fl:stop()
--
-- What it asks of the address object (address.lua; the bookkeeping, identity and the power machine stay there):
--   ad:prepare_write(value, why, meta) -> true, from | false, reason   steps 3 and 4: the compare with `known`, the
--   record
--   ad:write_applied(value, why)       step 5: `known` = value, the write window opens, the bound address is unverified
--   ad:write_failed(binding)           step 7 failed: the write did nothing
--   ad:binding_now() -> host | nil     the settled read of the binding
--   ad:wrote_confirmed(info)  ad:wrote_undone(info)  ad:wrote_aborted(info)  ad:wrote_unconfirmed(info)
--
-- The rules:
-- * Reads at a candidate are the three standard queries and nothing else (AF21). A follow may rest on its MAC
--   sources alone when the candidate asks for a password; an adoption may not (FM9).
-- * A candidate still booting (G-1, docs/follow-enable-design.md §2.4): its `%2LKUP` comes about 17 s before PJLink
--   accepts, so for a follow, a re-apply and an adoption a read that ends `refused` or `connect_timeout` is read again
--   at VERIFY_RETRY_MS (10, 30 and 90 s from the start of the reads), like a busy one, and the candidate is written
--   once the reads answer; after the last try it is `unreachable` and nothing is written. A click's reads (Use This
--   Address) are not retried: the dealer is waiting. The retries are the finder's timers (A70). Follow Address Off,
--   or an address the dealer edits or clears, ends a run that is still reading at once (fl:abandon, from address.lua:
--   AF13, CT10), so no read goes to the candidate after it and the follower is free again.
-- * The write waits for a quiet point (queue:quiet(), polled every 250 ms, at most QUIET_MAX_MS), re-reads the binding
--   and gives way to an edit made meanwhile (prepare_write), closes the kept 4660 link at once, and reads the binding
--   back within WRITE_READBACK_MS. No NetConnect follows it (departure AF-D1).
-- * The confirmation (AF7): identity:arp_now() (GetDeviceMAC(6001)) must show the expected MAC in two reads in a row at
--   least a second apart, the first at least ARP_LAG_MS after the write, at the times of CONFIRM_READS_MS, within
--   CONFIRM_MS. A nil or a different read keeps waiting and resets the pair. A report's vouch never confirms (AF7);
--   an ARP
--   MAC that identity vouched for earlier, for the same stored MAC, counts as equal (a follow only, AF19).
-- * Not confirmed: a follow or a re-apply is written back to the address it replaced; a failed adoption clears the
--   binding
--   only when config.ADOPT_UNDO_CLEARS is true (K3d showed the cycle write, clear, write works), else it keeps the
--   address and identity holds against the tentative MAC (AF12). After a restart (resume) a missing ARP entry is not a
--   mismatch: the write stays unconfirmed and the next identity check decides (§5.3 row 1).
-- * Every callback checks the generation number and returns at once when stale (CT16).
--
-- Persists nothing itself. Logs addresses; a MAC only as its last two octets.

local pjlink = require("projector.pjlink")
local finder = require("projector.finder")

local M = {}

M.POLL_MS = 250
M.PAIR_GAP_MS = 1000   -- the two good ARP reads are at least this far apart

local function short(mac)
	if type(mac) ~= "string" or #mac < 5 then return "none" end
	return "\226\128\166" .. mac:sub(-6)
end

local F = {}
F.__index = F

function M.new(ctx)
	assert(type(ctx) == "table" and ctx.config and type(ctx.timer) == "function" and type(ctx.now) == "function"
		and type(ctx.set) == "function", "follower.new: ctx needs config, timer, now and set")
	return setmetatable({
		ctx = ctx,
		log = ctx.log or require("common.log"),
		config = ctx.config,
		stopped = false,
		gen = 0,
		timers = {},
		cur = nil,        -- the run in progress
		conf = nil,       -- the confirmation in progress
		private = nil,
	}, F)
end

function F:cfg(name, default)
	local v = self.config[name]
	if v == nil then return default end
	return v
end

function F:now()
	local ok, v = pcall(self.ctx.now)
	return (ok and tonumber(v)) or 0
end

function F:obj(name)
	local o = self.ctx[name]
	if type(o) == "function" then
		local ok, v = pcall(o)
		if not ok then
			self.log.warn("follower: %s failed: %s", name, tostring(v))
			return nil
		end
		o = v
	end
	if type(o) == "table" then return o end
	return nil
end

-- obj:method(...) under pcall: ok, a, b.
function F:call(name, method, ...)
	local o = self:obj(name)
	if not o or type(o[method]) ~= "function" then return false end
	local ok, a, b = pcall(o[method], o, ...)
	if not ok then
		self.log.warn("follower: %s:%s failed: %s", name, method, tostring(a))
		return false
	end
	return true, a, b
end

function F:after(ms, fn)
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

function F:cancel(entry)
	if not entry then return end
	self.timers[entry] = nil
	if entry.handle then pcall(function() entry.handle:cancel() end) end
end

function F:finder()
	local f = self:obj("finder")
	if f then return f end
	if not self.private then
		self.private = finder.new({ log = self.log, now = self.ctx.now, timer = self.ctx.timer, config = self.config,
			transport = self.ctx.transport })
	end
	return self.private
end

local function stale(self, r)
	return self.stopped or self.cur ~= r or r.gen ~= self.gen
end

function F:finish(r, ok, why, detail)
	if self.cur == r then self.cur = nil end
	if self.conf and self.conf.r == r then self.conf = nil end
	if r.done then
		local done = r.done
		r.done = nil
		local okc, err = pcall(done, ok, why, detail)
		if not okc then self.log.error("follower: a callback failed: %s", tostring(err)) end
	end
end

function F:busy()
	return self.cur ~= nil
end

function F:confirming()
	return self.conf ~= nil and not self.conf.ended
end

-- The reads (§7.4) ---------------------------------------------------------------------------

-- nil when the candidate may be written, else the reason it may not.
function F:judge(r, status, strings)
	if status == "capped" then return "capped" end
	if status == "busy" then return "busy" end
	if status == "unreachable" then return "unreachable" end
	if status == "not_pjlink" then return "not_ltv" end
	if status == "password" then
		-- a follow rests on the datagram's MAC and the ARP reads; an adoption has no family check (FM9)
		if r.how == "adopt" then return "password" end
		return nil
	end
	if strings.clss ~= "CLASS2" or type(strings.sver) ~= "string" or not strings.sver:match("^V1%.") then
		return "not_ltv"
	end
	if r.how == "adopt" then
		for _, m in ipairs(self:cfg("ADOPT_MODELS", { "LTV-3500Pro" })) do
			if m == strings.model then return nil end
		end
		return "other_model"
	end
	local okc, info = self:call("identity", "info")
	local stored = okc and type(info) == "table" and info.model or nil
	-- a changed name or firmware, or a lost product name (the bare LTV), is not a mismatch (A9, S6, 08 R2.2)
	if stored and strings.model and strings.model ~= stored and strings.model ~= "LTV" then return "other_model" end
	return nil
end

function F:run(cand, how, done)
	if self.stopped then return false, "stopped" end
	if self.cur then return false, "busy" end
	if type(cand) ~= "table" or type(cand.address) ~= "string" or cand.address == "" then return false, "no candidate" end
	local r = { cand = cand, how = how or "follow", done = type(done) == "function" and done or nil, gen = self.gen }
	self.cur = r
	-- G-1: a follow, a re-apply or an adoption waits for a candidate still booting (refused or connect_timeout read again
	-- at VERIFY_RETRY_MS); a click's reads end at once, and only a click reads past the hourly cap
	local click = r.how == "click"
	local fd = self:finder()
	r.fd, r.reading = fd, true
	local handle = fd:read(cand.address, { force = click, click = click }, function(status, strings, meta)
		if stale(self, r) then return end
		r.reading = false
		local why = self:judge(r, status, strings or {})
		if why then
			self.log.info("follower: %s is not written (%s)", cand.address, why)
			return self:finish(r, false, why, { status = status, strings = strings, meta = meta })
		end
		r.strings = strings
		self:write(cand.address, r.how, { mac = cand.mac }, function(ok, reason, detail)
			if stale(self, r) then return end
			if not ok then return self:finish(r, false, reason, detail) end
			r.from = detail and detail.from
			if r.how == "click" then
				self:call("address", "wrote_confirmed", { how = "click", address = cand.address, from = r.from, mac = cand.mac })
				return self:finish(r, true, nil, { address = cand.address, from = r.from })
			end
			self:confirm(r, detail and detail.t_write or self:now())
		end)
	end)
	if r.reading then r.read = handle end
	return true
end

-- Follow Address Off, or the dealer edited or cleared the address (address.lua: switched, dealer_edit, dealer_cleared):
-- a run still reading at its candidate ends now (AF13: Off means no verification read; CT10: Off cancels a verification
-- not yet written). G-1 made those reads last up to 90 s at a candidate that does not accept. A click's reads are one
-- try, and a run that has read is decided by prepare_write (it refuses an automatic write after any of these) and by
-- the confirmation (AF12).
function F:abandon(why)
	local r = self.cur
	if self.stopped or not r or not r.reading or r.how == "click" then return false end
	r.reading = false
	if r.fd and type(r.fd.read_cancel) == "function" then
		local ok, err = pcall(r.fd.read_cancel, r.fd, r.read)
		if not ok then self.log.warn("follower: finder:read_cancel failed: %s", tostring(err)) end
	end
	why = why or "abandoned"
	self.log.info("follower: the reads at %s stop (%s): nothing is written", r.cand.address, tostring(why))
	self:finish(r, false, why, { status = "abandoned" })
	return true
end

-- write_binding (§5.4) -----------------------------------------------------------------------

function F:quiet(go)
	local started = self:now()
	local limit = self:cfg("QUIET_MAX_MS", 10000)
	local function poll()
		local quiet = true
		local ok, q = self:call("queue", "quiet")
		if ok and q == false then quiet = false end
		if quiet or self:now() - started >= limit then return go() end
		self:after(M.POLL_MS, poll)
	end
	poll()
end

function F:write(value, why, meta, done)
	if self.stopped then return end
	meta = type(meta) == "table" and meta or {}
	done = type(done) == "function" and done or function() end
	local target = (type(value) == "string" and value ~= "") and value or nil
	self:quiet(function()
		local okp, ok, from = self:call("address", "prepare_write", target, why, meta)
		if not okp then return done(false, "no address module") end
		if ok ~= true then
			self.log.info("follower: the write of %s is abandoned (%s)", tostring(target or "(clear)"), tostring(from))
			return done(false, from or "refused")
		end
		local t_write = self:now()
		local oks, err = pcall(self.ctx.set, target or "")
		if not oks then
			self.log.warn("follower: SetBindingAddress failed: %s", tostring(err))
			-- the call raised: nothing is known to have changed, so the page is read again, never taken as empty
			local _, b = self:call("address", "binding_now")
			self:call("address", "write_failed", b)
			return done(false, "write_refused", { binding = b, from = from })
		end
		self.log.always("address: write %s: %s -> %s", tostring(why), tostring(from or "none"), tostring(target or "none"))
		self:call("address", "write_applied", target, why)
		-- step 6: a press into a dead socket is the owner's original complaint, so the kept 4660 link closes at once,
		-- whether or not a callback ever arrives; late results of exchanges to the old address are dropped by host
		local tr = self:obj("transport")
		if tr and type(tr.k01_close) == "function" then pcall(tr.k01_close, tr, "address") end
		local deadline = t_write + self:cfg("WRITE_READBACK_MS", 2000)
		local function poll()
			local _, b = self:call("address", "binding_now")
			if b == target then return done(true, nil, { from = from, t_write = t_write }) end
			if self:now() >= deadline then
				self.log.warn("follower: the binding reads %s after the write of %s: the write did nothing",
					tostring(b), tostring(target))
				self:call("address", "write_failed", b)
				return done(false, "write_refused", { binding = b, from = from })
			end
			self:after(M.POLL_MS, poll)
		end
		poll()
	end)
end

-- The confirmation (§7.5) --------------------------------------------------------------------

function F:confirm(r, t_write, resume)
	local c = { r = r, ended = false, resume = resume == true, good_at = nil, seen = nil, timers = {} }
	self.conf = c
	local lag = self:cfg("ARP_LAG_MS", 1000)
	for _, off in ipairs(self:cfg("CONFIRM_READS_MS", { 0, 1000, 3000, 6000 })) do
		c.timers[#c.timers + 1] = self:after(t_write + lag + off - self:now(), function() self:confirm_read(c) end)
	end
	c.timers[#c.timers + 1] = self:after(t_write + self:cfg("CONFIRM_MS", 10000) - self:now(), function()
		self:confirm_end(c)
	end)
end

function F:confirm_stop(c)
	c.ended = true
	for _, t in ipairs(c.timers) do self:cancel(t) end
	c.timers = {}
end

function F:confirm_read(c)
	local r = c.r
	if c.ended or stale(self, r) then return end
	local _, bound = self:call("address", "binding_now")
	if bound ~= r.cand.address then
		-- an edit made during the confirmation: the dealer's address stands (AF2)
		self:confirm_stop(c)
		self:call("address", "wrote_aborted", { how = r.how, address = r.cand.address, binding = bound })
		return self:finish(r, false, "edited")
	end
	local _, raw = self:call("identity", "arp_now")
	local arp = pjlink.mac(raw)
	local expected = r.cand.mac
	local good = arp ~= nil and arp == expected
	if arp ~= nil and not good and r.how ~= "adopt" then
		-- AF19: an ARP MAC identity vouched for earlier, for this stored MAC, at an address the dealer chose
		local okv, v = self:call("identity", "vouched", expected, arp)
		good = okv and v == true
	end
	local now = self:now()
	if good then
		if c.good_at == nil then
			c.good_at = now
		elseif now - c.good_at >= M.PAIR_GAP_MS then
			return self:confirmed(c, arp)
		end
	else
		c.good_at = nil
		if arp ~= nil then c.seen = arp end
	end
	self.log.debug("follower: ARP at %s reads %s (expected %s)", r.cand.address, short(arp), short(expected))
end

function F:confirmed(c, arp)
	local r = c.r
	self:confirm_stop(c)
	self.log.info("follower: %s confirmed as %s (ARP)", r.cand.address, short(arp))
	self:call("address", "wrote_confirmed",
		{ how = r.how, address = r.cand.address, from = r.from, mac = r.cand.mac, arp = arp })
	self:finish(r, true, nil, { address = r.cand.address, from = r.from })
end

function F:confirm_end(c)
	local r = c.r
	if c.ended or stale(self, r) then return end
	self:confirm_stop(c)
	if c.resume and c.seen == nil then
		-- §5.3 row 1: no ARP entry (the projector in standby, a table empty after a boot) is not a mismatch
		self.log.info("follower: no ARP entry for %s after the restart: the write stays unconfirmed", r.cand.address)
		self:call("address", "wrote_unconfirmed", { how = r.how, address = r.cand.address, mac = r.cand.mac })
		return self:finish(r, false, "unconfirmed")
	end
	self:undo(r, c.seen)
end

-- The undo (AF12) ----------------------------------------------------------------------------

function F:undo(r, seen)
	local ad_info = { how = r.how, address = r.cand.address, mac = r.cand.mac, seen = seen, from = r.from }
	self.log.warn("follower: %s is not confirmed (ARP shows %s, expected %s): undoing", r.cand.address, short(seen),
		short(r.cand.mac))
	if r.how == "adopt" then
		if self:cfg("ADOPT_UNDO_CLEARS", false) == true then
			return self:write("", "clear", {}, function(ok)
				if stale(self, r) then return end
				ad_info.cleared, ad_info.kept = ok == true, ok ~= true
				self:call("address", "wrote_undone", ad_info)
				self:finish(r, false, "unconfirmed", ad_info)
			end)
		end
		-- K3d has not shown that a cleared binding takes another write: keep the address, identity holds (AF12)
		ad_info.kept = true
		self:call("address", "wrote_undone", ad_info)
		return self:finish(r, false, "unconfirmed", ad_info)
	end
	if type(r.from) ~= "string" or r.from == "" then
		ad_info.kept = true
		self:call("address", "wrote_undone", ad_info)
		return self:finish(r, false, "unconfirmed", ad_info)
	end
	self:write(r.from, "undo", {}, function(ok)
		if stale(self, r) then return end
		ad_info.restored, ad_info.kept = ok == true and r.from or nil, ok ~= true
		self:call("address", "wrote_undone", ad_info)
		self:finish(r, false, "unconfirmed", ad_info)
	end)
end

-- §5.3 row 1: the confirmation of a write a restart interrupted, from now on.
function F:resume(wrote, done)
	if self.stopped then return false, "stopped" end
	if self.cur then return false, "busy" end
	if type(wrote) ~= "table" or type(wrote.address) ~= "string" or pjlink.mac(wrote.mac) == nil then
		return false, "no record"
	end
	local r = { cand = { address = wrote.address, mac = pjlink.mac(wrote.mac) }, how = wrote.how or "follow",
		from = wrote.from, done = type(done) == "function" and done or nil, gen = self.gen }
	self.cur = r
	self:confirm(r, self:now(), true)
	return true
end

function F:stop()
	if self.stopped then return end
	self.stopped = true
	self.gen = self.gen + 1
	for entry in pairs(self.timers) do
		if entry.handle then pcall(function() entry.handle:cancel() end) end
	end
	self.timers = {}
	self.cur, self.conf = nil, nil
	if self.private then self.private:stop() end
end

return M

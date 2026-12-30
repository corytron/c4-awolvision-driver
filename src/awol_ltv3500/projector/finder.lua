-- Searches, the heard list, the reads at a candidate, the classes, the decision and the discovery ladder
-- (docs/address-follow-design.md §6, §7.4, §12.3, AF3, AF5, AF11, AF20, AF21; docs/v1-design.md §4.23, V34).
--
--   local fd = finder.new(ctx)
--   -- ctx: log, now, timer, config, listener, transport, hub          the objects of those names, or
--   --                                      fn() -> object (the build order has cycles; late-bound)
--   --      anchor   = fn() -> host | nil   the /24 anchor (AF20): address:anchor()
--   --      mac      = fn() -> mac | nil    identity:mac(), the MAC in use (the override wins)
--   --      override = fn() -> mac | nil    the typed MAC Address Override, normalised
--   --    optional:
--   --      bound    = fn() -> host | nil   the address on Connections > Network (6001); without it a
--   --                                      candidate carrying the MAC in use is never told from "this"
--   --      id       = fn() -> n            this device's id: the ladder's slot and its jitter seed
--   fd:window(done, opts)        one search window (§6.2): the broadcast through listener:search(owner), then
--                                SEARCH_WINDOW_MS of replies, then (opts.classify ~= false) the reads and the classes;
--                                done(list, meta)
--                                opts = { owner = "ladder" | "wake" | "outage" | "click" | ..., classify = bool }
--                                meta = { sent = bool, why = "gap" | "hour" | "not listening" | ..., more = n }
--                                returns true | false, why (false: nothing was sent; done is still called, 1 ms later)
--   fd:heard(item)               a datagram item { cmd, mac, ip, port, at }: only ACKN and LKUP enter, deduplicated by
--                                address and MAC, at most LISTED_MAX (the rest counted in fd:more())
--   fd:evaluate(done, opts)      classify every heard entry that has no class yet, then done(list)
--                                opts = { click = bool }; without it, a call made while a click's window is open, or
--                                from inside the done of a window that a click joined, is that click's (Find
--                                Projector, actions_address.lua; the passive path of an armed device that hears the
--                                click's answers)
--   fd:classify(candidate, done, opts)   one entry: done(class, strings, entry); opts = { click = bool }
--   fd:read(host, opts, done)    the three standard reads (CLSS ?, SVER ?, INF2 ?), one line a connection, after a
--                                "PJLINK 0" greeting only, never a digest (AF21): done(status, strings, meta);
--                                status = "ok" | "password" | "busy" | "unreachable" | "not_pjlink" | "capped"
--                                opts = { force = bool (past VERIFY_PER_HOUR), click = bool (G-1: refused and
--                                connect_timeout end at once instead of being read again) }; returns a handle for
--                                fd:read_cancel once the reads have started (nil when done is called without a read)
--   fd:read_cancel(handle) -> bool   the reads stop now, retries and deadline with them; done is not called
--   fd:abort_pass(why) -> bool   the pass under way ends now, its reads and retries with it (#79); false when there is
--                                none or a click waits on it
--   fd:decide(list, ctl) -> "adopt", entry [, "override"] | "offer", entry, why | "offers", { entry... }
--                                | "none", why, entry
--                                ctl = { can_adopt = bool, why = key, alone = true | false | nil }       (§6.3)
--                                With a typed MAC Address Override "offers" also means that more than one eligible
--                                candidate carries it (the wired and the Wi-Fi interface of one unit): none is adopted.
--   fd:list(all) -> { { address, mac, class, model, claimed_by, adoptable, rejected, private, capped, next_at,
--                      strings, at }, ... }   (this device's own entry first, then by address; all = also entries not
--                      yet classified)
--   fd:offer() -> entry | nil, stale   the one candidate `Use This Address` takes (AF14), younger than OFFER_MS
--   fd:clear_offer()
--   fd:claims(done)              done(list of AWOL_IAM tables, complete): the sibling round (hub:who), cached 10 s
--   fd:claimed(max_ms) -> list | nil   the last round that ended, if younger than max_ms; starts none (2.0, L4)
--   fd:reject(address, mac, ms)  fd:rejected(address, mac) -> bool          the REJECT_MS list (AF11)
--   fd:last() -> { at, sent, why, found, ended } | nil                      the last window
--   fd:more() -> n               fd:ladder_start(step(n)) / fd:ladder_stop() / fd:ladder_active() /
--   fd:ladder_next_at() -> ms | nil
--   fd:stop()
--   finder.ipv4, finder.private, finder.link_local, finder.same_net, finder.in_network, finder.claimant (pure)
--
-- The rules:
-- * Only the three standard queries go to a candidate, each on its own connection, only after a "PJLINK 0"
--   greeting (the transport's pjlink_at never authenticates), at most VERIFY_PER_HOUR classification windows
--   an hour for one address (a click is exempt), the busy retries at VERIFY_RETRY_MS counted from the start of
--   the window, the whole window ended at VERIFY_MS. A stranger costs one read: `CLSS ?` other than CLASS2 ends
--   the reads. No digest, no key, no 4660 byte, no write to the projector ever goes through this module.
-- * A candidate still booting (G-1, docs/follow-enable-design.md §2.4; DS7): its `%2LKUP` comes 25.6 s into the
--   boot and PJLink accepts about 17 s later (v1 §11, C12), so a read that ends `refused` or `connect_timeout` is
--   read again at VERIFY_RETRY_MS like a busy one, and after the last try the status is `unreachable`. This holds
--   for the reads of a follow, a re-apply and an adoption, and for every classification that is not a click's
--   (the ladder, the passive path). A click's reads are not retried: the dealer is waiting (Find Projector's
--   classification, Use This Address). Which classification is a click's: a window a click opened or joined (the
--   window's entries are the click's answers, whoever opened it, so a click that joins the ladder's window makes
--   that window's reads a click's), a pass started while a click's window is open (the passive path of an armed
--   device hears the click's answers too), and an fd:evaluate made from inside the done of a window a click
--   joined; a click that waits on a pass already under way makes the entries that pass has not yet started a
--   click's, and the read already under way keeps its retries. Any other connect error (`unreachable`: no route to
--   the host) ends the reads at once, as before. The retries are timers; nothing waits in a loop (A70).
-- * A candidate outside the anchor's /24 (or not private) is never read (§6.2 step 2); a candidate a sibling
--   holds (an AWOL_IAM whose verdict is not "mismatch": AF3, MD8) is not read either; nor is the bound address,
--   which is the transport's (transport:pjlink_at refuses it): an entry there is `this` (or `other_unit` when the
--   MAC in use says another), unread.
-- * Discovery reads every listed candidate (at most LISTED_MAX, a stranger costs one read, §6.5); the cap of
--   CANDIDATES_MAX a window is the follower's, for candidates carrying the stored MAC (FW13).
-- * The ladder (§6.1): the first search at DISCOVER_LADDER_MS[1] plus a slot of two seconds per device id modulo
--   8, then the later steps of the list counted from the step before, then DISCOVER_REPEAT_MS, each step moved
--   later (never earlier: the 60 s gap) by up to 10 % from a generator seeded with the device id.
--
-- Persists nothing. Logs addresses; a MAC only as its last two octets.

local pjlink = require("projector.pjlink")

local M = {}

M.CLASSES = { "this", "claimed", "eligible", "other_unit", "other_model", "not_ltv", "outside", "busy",
	"password", "unreachable" }
M.CLAIMS_TTL_MS = 10000
M.SLOT_MS = 2000
M.JITTER = 0.10
M.HOUR_MS = 3600000
M.REJECT_MAX = 64

-- Pure helpers ------------------------------------------------------------------------------

-- "10.0.2.160" -> { 10, 0, 2, 160 }; nil for anything that is not a dotted quad (a hostname, an
-- address with a leading zero, a part above 255).
function M.ipv4(host)
	if type(host) ~= "string" then return nil end
	local parts = { host:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$") }
	if #parts ~= 4 then return nil end
	local out = {}
	for i = 1, 4 do
		local s = parts[i]
		if #s > 3 or (#s > 1 and s:sub(1, 1) == "0") then return nil end
		out[i] = tonumber(s)
		if out[i] > 255 then return nil end
	end
	return out
end

function M.private(host)
	local o = M.ipv4(host)
	if not o then return false end
	return o[1] == 10 or (o[1] == 172 and o[2] >= 16 and o[2] <= 31) or (o[1] == 192 and o[2] == 168)
end

function M.link_local(host)
	local o = M.ipv4(host)
	return o ~= nil and o[1] == 169 and o[2] == 254
end

local function bits(o)
	return ((o[1] * 256 + o[2]) * 256 + o[3]) * 256 + o[4]
end

function M.same_net(a, b, prefix)
	local x, y = M.ipv4(a), M.ipv4(b)
	if not x or not y then return false end
	prefix = tonumber(prefix) or 24
	local block = 2 ^ (32 - prefix)
	return math.floor(bits(x) / block) == math.floor(bits(y) / block)
end

-- AF20: private IPv4 sharing the anchor's /24; link-local only against a link-local anchor.
-- true | false, "not_ipv4" | "not_private" | "no_anchor" | "outside"
function M.in_network(host, anchor, prefix)
	if not M.ipv4(host) then return false, "not_ipv4" end
	local ll = M.link_local(host)
	if not (ll or M.private(host)) then return false, "not_private" end
	if not M.ipv4(anchor) then return false, "no_anchor" end
	if ll ~= M.link_local(anchor) then return false, "outside" end
	if not M.same_net(host, anchor, prefix) then return false, "outside" end
	return true
end

-- AF3, MD8: the sibling (an AWOL_IAM table) that holds this address or this MAC, unless its own verdict
-- says it is at a wrong address.
function M.claimant(list, address, mac)
	for _, iam in ipairs(list or {}) do
		if type(iam) == "table" and iam.verdict ~= "mismatch" then
			local mine = (address ~= nil and iam.address == address) or (mac ~= nil and iam.mac ~= nil and iam.mac == mac)
			if mine then return iam end
		end
	end
	return nil
end

local function short(mac)
	if type(mac) ~= "string" or #mac < 5 then return "none" end
	return "\226\128\166" .. mac:sub(-6)
end

local function family_of(strings)
	local clss, sver = strings and strings.clss, strings and strings.sver
	if clss ~= "CLASS2" then return "other" end
	if type(sver) ~= "string" or not sver:match("^V1%.") then return "other" end
	return "ltv"
end

local function trimmed(v)
	if type(v) ~= "string" then return nil end
	v = v:gsub("[%c]", ""):gsub("^%s+", ""):gsub("%s+$", "")
	if v == "" then return nil end
	return v:sub(1, 128)
end

local function addr_key(a)
	local o = M.ipv4(a)
	if o then return bits(o) end
	return math.huge
end

-- The object --------------------------------------------------------------------------------

local F = {}
F.__index = F

local READS = {
	{ name = "CLSS_Q", key = "clss" },
	{ name = "SVER_Q", key = "sver" },
	{ name = "INF2_Q", key = "model" },
}

function M.new(ctx)
	assert(type(ctx) == "table" and ctx.config and type(ctx.timer) == "function" and type(ctx.now) == "function",
		"finder.new: ctx needs config, timer and now")
	return setmetatable({
		ctx = ctx,
		log = ctx.log or require("common.log"),
		config = ctx.config,
		stopped = false,
		gen = 0,
		timers = {},
		entries = {},      -- the heard list of the current window (or of the passive path)
		overflow = 0,      -- heard but not listed (LISTED_MAX)
		overflow_keys = {},
		windows = {},      -- address -> { ms of each classification window in the last hour }
		rejects = {},      -- "address|mac" -> ms
		offer_ = nil,
		window_ = nil,
		evaluating = false,
		eval_q = {},
		pass = 0,           -- bumped by abort_pass: a classification of an older pass ends where it stands
		cur_run = nil,      -- the read of the classification under way, for abort_pass
		eval_click = false, -- the pass under way classifies for a click (G-1: no retry of refused reads)
		click_scope = false, -- true while the dones of a window a click opened or joined run
		claims_ = nil,
		last_ = nil,
		ladder = nil,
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

-- ctx.<name> as an object, or the object the late-bound function returns.
function F:obj(name)
	local o = self.ctx[name]
	if type(o) == "function" then
		local ok, v = pcall(o)
		if not ok then
			self.log.warn("finder: %s failed: %s", name, tostring(v))
			return nil
		end
		o = v
	end
	if type(o) == "table" then return o end
	return nil
end

-- ctx.<name>(...) under pcall: the closures anchor, mac, override, bound, id.
function F:val(name, ...)
	local fn = self.ctx[name]
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	if not ok then
		self.log.warn("finder: %s failed: %s", name, tostring(v))
		return nil
	end
	return v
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

local function guard(self, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then self.log.error("finder: a callback failed: %s", tostring(err)) end
end

-- The heard list ----------------------------------------------------------------------------

function F:heard(item)
	if self.stopped or type(item) ~= "table" then return false end
	local cmd = type(item.cmd) == "string" and item.cmd:upper() or nil
	if cmd ~= "ACKN" and cmd ~= "LKUP" then return false end
	local mac = pjlink.mac(item.mac)
	local ip = item.ip or item.address
	if not mac or type(ip) ~= "string" or ip == "" then return false end
	local at = tonumber(item.at) or self:now()
	for _, e in ipairs(self.entries) do
		if e.address == ip and e.mac == mac then
			e.at = at
			return true
		end
	end
	if #self.entries >= self:cfg("LISTED_MAX", 8) then
		local key = ip .. "|" .. mac
		if not self.overflow_keys[key] and self.overflow < M.REJECT_MAX then
			self.overflow_keys[key] = true
			self.overflow = self.overflow + 1
		end
		return false
	end
	self.entries[#self.entries + 1] = { address = ip, mac = mac, cmd = cmd, port = item.port, at = at }
	self.log.debug("finder: %s from %s (%s) heard", cmd, ip, short(mac))
	return true
end

function F:more()
	return self.overflow
end

-- Whether the candidate is inside its REJECT_MS (AF11): judged at every call, never kept as a flag on a heard entry (a
-- flag outlived the rejection when the same entry was heard again). A rejection without a MAC covers the address.
function F:rejected(address, mac)
	local function inside(key)
		local until_ms = self.rejects[key]
		if not until_ms then return false end
		if self:now() >= until_ms then
			self.rejects[key] = nil
			return false
		end
		return true
	end
	local a = tostring(address)
	return inside(a .. "|" .. tostring(mac)) or inside(a .. "|nil")
end

function F:reject(address, mac, ms)
	if type(address) ~= "string" then return end
	local count = 0
	for _ in pairs(self.rejects) do count = count + 1 end
	if count >= M.REJECT_MAX then self.rejects = {} end
	self.rejects[address .. "|" .. tostring(mac)] = self:now() + (ms or self:cfg("REJECT_MS", 600000))
	self.log.warn("finder: %s (%s) rejected for %d s", address, short(mac),
		math.floor((ms or self:cfg("REJECT_MS", 600000)) / 1000))
end

function F:last()
	local l = self.last_
	if not l then return nil end
	return { at = l.at, ended = l.ended, sent = l.sent, why = l.why, found = l.found }
end

-- The sibling round (AF3) ---------------------------------------------------------------------

-- done(list, complete): the AWOL_IAM answers of this device's siblings. No hub, or one that cannot ask, gives
-- an empty list and `complete` false: unknown, never "no siblings".
function F:claims(done)
	local now = self:now()
	local c = self.claims_
	if c and not c.pending and now - c.at < M.CLAIMS_TTL_MS then
		return self:after(1, function() done(c.list, c.complete) end)
	end
	if c and c.pending then
		table.insert(c.waiting, done)
		return
	end
	local hub = self:obj("hub")
	if not hub or type(hub.who) ~= "function" then
		return self:after(1, function() done({}, false) end)
	end
	c = { pending = true, at = now, waiting = { done }, list = {}, complete = false }
	self.claims_ = c
	local gen, called = self.gen, false
	local function finish(list, complete)
		if called or self.stopped or gen ~= self.gen then return end
		called = true
		self:cancel(c.limit)
		c.pending, c.list, c.complete, c.at = false, type(list) == "table" and list or {}, complete == true, self:now()
		for _, fn in ipairs(c.waiting) do guard(self, fn, c.list, c.complete) end
		c.waiting = {}
	end
	-- a hub that never answers must not hold a window for ever
	local limit = self:after(self:cfg("WHO_WAIT_MS", 3000) + 1000, function() finish({}, false) end)
	c.limit = limit
	local ok, err = pcall(hub.who, hub, finish)
	if not ok then
		self.log.warn("finder: the sibling round failed: %s", tostring(err))
		finish({}, false)
	end
end

-- The answers of the last sibling round that ended (AWOL_IAM tables), if it ended less than max_ms ago, else nil:
-- what the driver's "Also controlled by" check reads for the MAC (2.0, docs/projector-driver-design.md L4), only
-- while the hub is on (SHARE_UDP; a 1.0 device answers no round). It starts no round of its own.
function F:claimed(max_ms)
	local c = self.claims_
	if not c or c.pending then return nil end
	if tonumber(max_ms) and self:now() - c.at > tonumber(max_ms) then return nil end
	return c.list
end

-- The reads (§7.4) ---------------------------------------------------------------------------

function F:read(host, opts, done)
	if self.stopped then return end
	opts = type(opts) == "table" and opts or {}
	done = type(done) == "function" and done or function() end
	local tr = self:obj("transport")
	if type(host) ~= "string" or not tr or type(tr.pjlink_at) ~= "function" then
		self:after(1, function() done("unreachable", {}, { why = "no transport" }) end)
		return
	end
	local now = self:now()
	local list = self.windows[host] or {}
	local keep = {}
	for _, t in ipairs(list) do
		if now - t < M.HOUR_MS then keep[#keep + 1] = t end
	end
	if not opts.force and #keep >= self:cfg("VERIFY_PER_HOUR", 6) then
		self.windows[host] = keep
		local next_at = keep[1] + M.HOUR_MS
		self.log.info("finder: %s was checked %d times this hour: not again until %d s from now", host, #keep,
			math.floor((next_at - now) / 1000))
		self:after(1, function() done("capped", {}, { next_at = next_at }) end)
		return
	end
	keep[#keep + 1] = now
	self.windows[host] = keep
	local stale = 0
	for _ in pairs(self.windows) do stale = stale + 1 end
	if stale > 32 then
		for h, l in pairs(self.windows) do
			if h ~= host and (l[#l] == nil or now - l[#l] >= M.HOUR_MS) then self.windows[h] = nil end
		end
	end
	local run = { host = host, started = now, strings = {}, step = 1, try = 0, done = done, gen = self.gen, ended = false,
		click = opts.click == true }
	run.deadline = self:after(self:cfg("VERIFY_MS", 120000), function()
		self:read_end(run, "busy", { deadline = true })
	end)
	self:read_step(run)
	return run
end

function F:read_step(run)
	if self.stopped or run.gen ~= self.gen or run.ended then return end
	local spec = READS[run.step]
	if not spec then return self:read_end(run, "ok") end
	local tr = self:obj("transport")
	local called = false
	local ok, err = pcall(tr.pjlink_at, tr, run.host, pjlink.line(spec.name), { op = "identity_read" }, function(r)
		if called or run.ended or self.stopped or run.gen ~= self.gen then return end
		called = true
		self:read_result(run, spec, r)
	end)
	if not ok then
		self.log.warn("finder: pjlink_at failed: %s", tostring(err))
		self:read_end(run, "unreachable", { why = "error" })
	end
end

function F:read_result(run, spec, r)
	local o = type(r) == "table" and r.outcome or nil
	if o == "replied" and type(r.reply) == "table" then
		local rep = r.reply
		if rep.err then
			self.log.debug("finder: %s answered %s to %s", run.host, tostring(rep.err), spec.name)
			return self:read_end(run, "ok")
		end
		run.strings[spec.key] = trimmed(rep.value)
		-- the reads stop at the first answer that decides (§6.2 step 3): another brand costs one read
		if spec.key == "clss" and run.strings.clss ~= "CLASS2" then return self:read_end(run, "ok") end
		if spec.key == "sver" and not (run.strings.sver or ""):match("^V1%.") then return self:read_end(run, "ok") end
		run.step, run.try = run.step + 1, 0
		return self:read_step(run)
	elseif o == "auth_required" then
		return self:read_end(run, "password")
	elseif o == "refused" or o == "connect_timeout" or o == "unreachable" then
		-- G-1: refused and connect_timeout are a candidate still booting, read again below, unless a click asked
		if run.click or o == "unreachable" then return self:read_end(run, "unreachable", { outcome = o }) end
	elseif o == "not_pjlink" or o == "auth_rejected" then
		return self:read_end(run, "not_pjlink", { outcome = o })
	end
	-- busy, resting, unusable, greeting_closed, no_reply, reply_timeout, reply_closed, overflow, error, cancelled,
	-- and (G-1, not a click) refused and connect_timeout: unresolved. Retry at VERIFY_RETRY_MS after the start of the
	-- window, while it lasts (FW11, DS7). After the last try the status is the last answer's: unreachable for a
	-- connection that was not accepted, busy for the rest.
	local closed = o == "refused" or o == "connect_timeout"
	run.try = run.try + 1
	local waits = self:cfg("VERIFY_RETRY_MS", { 10000, 30000, 90000 })
	local at = waits[run.try]
	local limit = self:cfg("VERIFY_MS", 120000)
	if not at or at >= limit then
		return self:read_end(run, closed and "unreachable" or "busy", { outcome = o })
	end
	local delay = run.started + at - self:now()
	run.retry_at = run.started + at
	local say = closed and self.log.info or self.log.debug
	say("finder: %s answered %s: reading again in %d s%s", run.host, tostring(o), math.floor(math.max(delay, 0) / 1000),
		closed and " (a projector still booting accepts later)" or "")
	run.retry = self:after(delay, function() self:read_step(run) end)
end

-- A read its caller no longer wants (the follower's, when Follow Address goes Off or the dealer edits or clears the
-- address while the read waits for a candidate still booting: AF13, CT10, G-1): its retry and its deadline end now,
-- and a late answer to the try in flight is dropped. done is not called: the caller has already moved on.
function F:read_cancel(run)
	if type(run) ~= "table" or run.ended then return false end
	run.ended = true
	self:cancel(run.deadline)
	self:cancel(run.retry)
	self.log.debug("finder: the reads at %s were cancelled", tostring(run.host))
	return true
end

function F:read_end(run, status, meta)
	if run.ended then return end
	run.ended = true
	self:cancel(run.deadline)
	self:cancel(run.retry)
	meta = meta or {}
	self.log.debug("finder: reads at %s ended %s", run.host, status)
	guard(self, run.done, status, run.strings, meta)
end

-- Classes (§6.2) -----------------------------------------------------------------------------

function F:entry(cand)
	for _, e in ipairs(self.entries) do
		if e.address == cand.address and e.mac == cand.mac then return e end
	end
	local e = { address = cand.address, mac = cand.mac, cmd = cand.cmd or "ACKN", at = self:now() }
	if #self.entries < self:cfg("LISTED_MAX", 8) then self.entries[#self.entries + 1] = e end
	return e
end

function F:model_ok(model)
	for _, m in ipairs(self:cfg("ADOPT_MODELS", { "LTV-3500Pro" })) do
		if m == model then return true end
	end
	return false
end

function F:finish_class(e, done)
	self.log.debug("finder: %s (%s) is %s", e.address, short(e.mac), tostring(e.class))
	guard(self, done, e.class, e.strings or {}, e)
end

function F:classify(cand, done, opts)
	if self.stopped or type(cand) ~= "table" then return end
	done = type(done) == "function" and done or function() end
	local click = type(opts) == "table" and opts.click == true
	local e = self:entry(cand)
	local pass = self.pass
	self:after(1, function()
		if pass ~= self.pass then return end
		if e.class then return guard(self, done, e.class, e.strings or {}, e) end
		local mine = self:val("mac")
		local bound = self:val("bound")
		e.is_this = mine ~= nil and e.mac == mine
		local ok, why = M.in_network(e.address, self:val("anchor"), self:cfg("SUBNET_PREFIX", 24))
		if not ok then
			e.class, e.private, e.why = "outside", (why == "outside" or why == "no_anchor"), why
			return self:finish_class(e, done)
		end
		if bound ~= nil and (e.is_this or e.address == bound) then
			-- This device's own unit is not read (the driver's own probes and the identity check cover the bound
			-- address, and transport:pjlink_at refuses it): with no MAC in use yet the entry at the bound address is
			-- this device's projector, and with another MAC in use it is another unit (its family is unread).
			e.is_this = e.is_this or mine == nil
			e.class = e.is_this and "this" or "other_unit"
			e.unread = e.address == bound
			return self:finish_class(e, done)
		end
		self:claims(function(list)
			if pass ~= self.pass then return end
			local who = M.claimant(list, e.address, e.mac)
			if who then
				e.class, e.claimed_by, e.claimed_name = "claimed", who.from or who.id, who.room
				return self:finish_class(e, done)
			end
			self.cur_run = self:read(e.address, { force = cand.force, click = click }, function(status, strings, meta)
				self.cur_run = nil
				e.strings, e.model = strings, strings.model
				if status == "password" then
					e.class = "password"
				elseif status == "unreachable" then
					e.class = "unreachable"
				elseif status == "busy" then
					e.class, e.retry_at = "busy", meta.retry_at
				elseif status == "capped" then
					e.class, e.capped, e.next_at = "busy", true, meta.next_at
				elseif status == "not_pjlink" or family_of(strings) ~= "ltv" then
					e.class = "not_ltv"
				elseif e.is_this then
					e.class, e.adoptable = "this", self:model_ok(strings.model)
				elseif mine ~= nil then
					e.class = "other_unit"
				elseif self:model_ok(strings.model) then
					e.class = "eligible"
				else
					e.class = "other_model"
				end
				self:finish_class(e, done)
			end)
		end)
	end)
end

-- Every heard entry without a class, one at a time, then done(list). A click's pass reads no refused candidate
-- again (G-1); a click that waits on a pass already under way makes the entries it has not started a click's.
function F:evaluate(done, opts)
	if self.stopped then return end
	local click
	if type(opts) == "table" and opts.click ~= nil then
		click = opts.click == true
	else
		-- the passive path while a click's window is open classifies that click's answers (G-1)
		click = self.click_scope == true or (self.window_ ~= nil and self.window_.click == true)
	end
	if type(done) == "function" then self.eval_q[#self.eval_q + 1] = done end
	if click then self.eval_click = true end
	if self.evaluating then return end
	self.evaluating = true
	local gen, pass = self.gen, self.pass
	local function nextone()
		if self.stopped or gen ~= self.gen or pass ~= self.pass then return end
		local pending
		for _, e in ipairs(self.entries) do
			if not e.class then
				pending = e
				break
			end
		end
		if not pending then return self:eval_finish() end
		self:classify(pending, nextone, { click = self.eval_click })
	end
	nextone()
end

-- The end of a pass: the offer settles and the dones waiting on it run with the list.
function F:eval_finish()
	self.evaluating, self.eval_click = false, false
	self:settle_offer()
	local waiting = self.eval_q
	self.eval_q = {}
	local list = self:list()
	for _, fn in ipairs(waiting) do guard(self, fn, list) end
end

-- #79: a pass no click waits on ends now (Follow Address Off, or the dealer edited or cleared the address): the read
-- under way and its retries are cancelled, the candidates not classified yet are forgotten (the next pass hears and
-- reads them afresh), an open window that would classify closes without classifying, and the dones waiting run with
-- what is known, as at any end. A pass a click waits on is not touched: false. No timer of a read, no retry and no
-- queued classification is left behind; an exchange already on the wire ends, and closes, by the transport's rules.
function F:abort_pass(why)
	if self.stopped then return false end
	local w = self.window_
	if (w and w.click) or (self.evaluating and self.eval_click) then return false end
	if not self.evaluating and not (w and w.classify) then return false end
	self.log.info("finder: the pass under way ends (%s)", tostring(why))
	self.pass = self.pass + 1
	if self.cur_run then
		self:read_cancel(self.cur_run)
		self.cur_run = nil
	end
	local kept = {}
	for _, e in ipairs(self.entries) do
		if e.class then kept[#kept + 1] = e end
	end
	self.entries = kept
	if self.evaluating then self:eval_finish() end
	if w and w.classify and self.window_ == w then
		self:cancel(w.timer)
		w.classify = false
		self:window_end(w)
	end
	return true
end

-- The one candidate `Use This Address` takes (AF14): exactly one eligible entry; else exactly one entry the
-- click would explain a refusal for (this projector away from the bound address, another unit, a claimed
-- address, a private address outside the /24).
function F:settle_offer()
	local bound = self:val("bound")
	local elig, other = {}, {}
	for _, e in ipairs(self.entries) do
		if e.class and not self:rejected(e.address, e.mac) then
			if e.class == "eligible" then
				elig[#elig + 1] = e
			elseif e.class == "other_unit" or e.class == "claimed" or (e.class == "this" and e.address ~= bound)
				or (e.class == "outside" and e.private) then
				other[#other + 1] = e
			end
		end
	end
	local pick = (#elig == 1 and elig[1]) or (#elig == 0 and #other == 1 and other[1]) or nil
	if not pick then
		if self.offer_ then
			self.log.info("finder: the offer of %s is gone: the pass left no single candidate", tostring(self.offer_.address))
		end
		self.offer_ = nil
		return
	end
	self.offer_ = { address = pick.address, mac = pick.mac, class = pick.class, model = pick.model,
		claimed_by = pick.claimed_by, at = self:now(), source = "found" }
end

function F:offer()
	local o = self.offer_
	if not o then return nil, false end
	if self:now() - o.at > self:cfg("OFFER_MS", 600000) then return nil, true end
	local copy = {}
	for k, v in pairs(o) do copy[k] = v end
	return copy, false
end

function F:clear_offer()
	self.offer_ = nil
end

function F:list(all)
	local out = {}
	for _, e in ipairs(self.entries) do
		if e.class or all then
			local s = {}
			if e.strings then
				for k, v in pairs(e.strings) do s[k] = v end
			end
			out[#out + 1] = {
				address = e.address, mac = e.mac, class = e.class, model = e.model, claimed_by = e.claimed_by,
				claimed_name = e.claimed_name, adoptable = e.adoptable, rejected = self:rejected(e.address, e.mac),
				private = e.private, capped = e.capped, next_at = e.next_at, retry_at = e.retry_at, strings = s, at = e.at,
				cmd = e.cmd,
			}
		end
	end
	table.sort(out, function(a, b)
		local ta, tb = a.class == "this", b.class == "this"
		if ta ~= tb then return ta end
		local ka, kb = addr_key(a.address), addr_key(b.address)
		if ka ~= kb then return ka < kb end
		return tostring(a.address) < tostring(b.address)
	end)
	return out
end

-- The decision (§6.3) -----------------------------------------------------------------------

local NONE_ORDER = { "password", "busy", "unreachable", "claimed", "other_model", "other_unit", "outside", "not_ltv" }

function F:decide(list, ctl)
	ctl = ctl or {}
	list = list or self:list()
	local override = self:val("override")
	local live = {}
	for _, e in ipairs(list) do
		if not e.rejected and e.class then live[#live + 1] = e end
	end
	if override then
		-- DS5: the dealer named the unit; the one-device condition of AF5 does not apply. Exactly one eligible
		-- candidate must carry the MAC (§6.3 step 1): the wired and the Wi-Fi interface of one unit answering both
		-- are two, and none is picked (a Wi-Fi address would fail the ARP check after a write).
		local hits, ready = {}, {}
		for _, e in ipairs(live) do
			if e.mac == override then
				hits[#hits + 1] = e
				if e.class == "eligible" or (e.class == "this" and e.adoptable) then ready[#ready + 1] = e end
			end
		end
		if #ready == 1 then
			if ctl.can_adopt then return "adopt", ready[1], "override" end
			return "offer", ready[1], ctl.why or "adopt_off"
		end
		if #ready >= 2 then return "offers", ready end
		-- none eligible: an unresolved one first (it may still turn out to be the unit), then the first that
		-- carries the MAC, by its own class (a unit that did answer is not "missing")
		for _, class in ipairs({ "busy", "password", "unreachable" }) do
			for _, e in ipairs(hits) do
				if e.class == class then return "none", (class == "busy" and e.capped) and "capped" or class, e end
			end
		end
		if hits[1] then
			local e = hits[1]
			return "none", (e.class == "this") and "other_model" or e.class, e
		end
		return "none", "override_missing", override
	end
	local elig, unresolved, password = {}, false, nil
	for _, e in ipairs(live) do
		if e.class == "eligible" then
			elig[#elig + 1] = e
		elseif e.class == "busy" or e.class == "unreachable" then
			unresolved = true
		elseif e.class == "password" then
			password = e
		end
	end
	if #elig == 1 then
		local cand = elig[1]
		if password then return "offer", cand, "password" end
		if unresolved then return "offer", cand, "unresolved" end
		if not ctl.can_adopt then return "offer", cand, ctl.why or "adopt_off" end
		if ctl.alone ~= true then return "offer", cand, ctl.alone == false and "other_devices" or "devices_unknown" end
		return "adopt", cand
	end
	if #elig >= 2 then return "offers", elig end
	for _, class in ipairs(NONE_ORDER) do
		for _, e in ipairs(live) do
			if e.class == class then
				return "none", (class == "busy" and e.capped) and "capped" or class, e
			end
		end
	end
	return "none", "nothing", nil
end

-- Windows (§6.2) -----------------------------------------------------------------------------

function F:refused(done, why)
	self.last_ = { at = self:now(), ended = self:now(), sent = false, why = why, found = #self.entries }
	if type(done) == "function" then
		self:after(1, function() guard(self, done, self:list(), { sent = false, why = why, more = self.overflow }) end)
	end
	return false, why
end

function F:window(done, opts)
	if self.stopped then return false, "stopped" end
	opts = type(opts) == "table" and opts or {}
	local w = self.window_
	if w then
		if type(done) == "function" then w.dones[#w.dones + 1] = done end
		-- the window's answers are now a click's too (G-1): a window that classifies reads them as a click's (a pass
		-- already under way from its next entry on), and in one that classifies nothing the click classifies the list
		-- itself, from inside this window's done
		if opts.owner == "click" then
			w.click = true
			if self.evaluating then self.eval_click = true end
		end
		return true, "joined"
	end
	local lst = self:obj("listener")
	if not lst or type(lst.search) ~= "function" then return self:refused(done, "not listening") end
	local ok, sent, why = pcall(lst.search, lst, opts.owner or "finder")
	if not ok then
		self.log.warn("finder: the search failed: %s", tostring(sent))
		return self:refused(done, "the search failed")
	end
	if sent ~= true then return self:refused(done, why or "refused") end
	if self.offer_ then self.log.info("finder: the offer of %s is gone: a new search", tostring(self.offer_.address)) end
	self.entries, self.overflow, self.overflow_keys, self.offer_ = {}, 0, {}, nil
	w = { dones = { done }, started = self:now(), classify = opts.classify ~= false, owner = opts.owner,
		click = opts.owner == "click" }
	self.window_ = w
	if w.classify then self:claims(function() end) end
	self.log.debug("finder: search window open (%s)", tostring(opts.owner))
	w.timer = self:after(self:cfg("SEARCH_WINDOW_MS", 5000), function() self:window_end(w) end)
	return true
end

function F:window_end(w)
	local function finish(list)
		if self.window_ == w then self.window_ = nil end
		self.last_ = { at = w.started, ended = self:now(), sent = true, found = #self.entries }
		local meta = { sent = true, more = self.overflow }
		list = list or self:list(true)
		self.click_scope = w.click == true
		for _, fn in ipairs(w.dones) do
			if type(fn) == "function" then guard(self, fn, list, meta) end
		end
		self.click_scope = false
	end
	if w.classify then
		-- a window a click opened or joined reads as a click's: not retried (G-1)
		self:evaluate(finish, { click = w.click == true })
	else
		finish(self:list(true))
	end
end

-- The ladder (§6.1) --------------------------------------------------------------------------

function F:rand()
	local l = self.ladder
	l.seed = (l.seed * 16807) % 2147483647
	return l.seed / 2147483647
end

function F:ladder_delay(n)
	local steps = self:cfg("DISCOVER_LADDER_MS", { 5000, 60000, 120000, 300000, 600000 })
	local base = steps[n] or self:cfg("DISCOVER_REPEAT_MS", 900000)
	if n == 1 then base = base + (self.ladder.id % 8) * M.SLOT_MS end
	return math.floor(base * (1 + M.JITTER * self:rand()))
end

function F:ladder_start(step)
	self:ladder_stop()
	if self.stopped or type(step) ~= "function" then return end
	local id = tonumber(self:val("id")) or 1
	self.ladder = { n = 1, step = step, id = math.floor(math.abs(id)), seed = (math.floor(math.abs(id)) % 2147483646) + 1 }
	self:ladder_arm()
end

function F:ladder_arm()
	local l = self.ladder
	if not l then return end
	local delay = self:ladder_delay(l.n)
	l.due = self:now() + delay
	l.timer = self:after(delay, function()
		local n = l.n
		l.n = n + 1
		l.timer, l.due = nil, nil
		guard(self, l.step, n)
		if self.ladder == l and not self.stopped then self:ladder_arm() end
	end)
end

function F:ladder_stop()
	local l = self.ladder
	if not l then return end
	self.ladder = nil
	self:cancel(l.timer)
end

function F:ladder_next_at()
	return self.ladder and self.ladder.due or nil
end

function F:ladder_active()
	return self.ladder ~= nil
end

function F:stop()
	if self.stopped then return end
	self.stopped = true
	self.gen = self.gen + 1
	self.ladder = nil
	for entry in pairs(self.timers) do
		if entry.handle then pcall(function() entry.handle:cancel() end) end
	end
	self.timers = {}
end

return M

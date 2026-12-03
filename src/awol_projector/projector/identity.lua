-- The projector this device is: its MAC, the check after every silence, the hold, the history
-- (docs/v1-design.md §4.13, V16, V17, §3.11 `awol.identity`; docs/edge-cases-projector.md A1 to
-- A9, rules 2 and 4; docs/edge-cases-control4.md L11, L15, N1, N11).
--
--   local id = identity.new(ctx)
--   -- ctx: log, epoch, timer, config, store,
--   --      arp = fn() -> mac | nil        C4:GetDeviceMAC(6001), the controller's ARP table
--   --                                     (API 32_serial_network_device/_7-GetDeviceMAC.md)
--   --      override = fn() -> text        the MAC Address Override property
--   --      search = fn() -> false | other listener:search(): false when nothing was sent
--   --      listening = fn() -> bool       the UDP 4352 listener is bound
--   --      on_change = fn(verdict, info)  info as id:info()
--   --    optional:
--   --      address = fn() -> host | nil   the address on Connections ▸ Network (6001): which
--   --                                     projector report comes "from the bound address"
--   --      project = fn() -> text         the MAC Address row as the project kept it (EC L15)
--   id:mac() -> mac | nil, how          the override wins over the stored MAC
--   id:reset()                          after a silence or an address change: not verified
--   id:check(done)                      after the first answer: learn, confirm or doubt; done(verdict)
--   id:report(ip, mac)                  the projector's own report (an ACKN, from the listener)
--   id:strings(t)                       { model, sver, name, clss } -> "changed" when sver differs
--   id:held() -> bool                   id:verdict() -> "unknown" | "same" | "learned" | "unverified" | "mismatch"
--   id:accept_current() -> info | nil, why     Use This Projector
--   id:use_previous() -> info | nil, why       Use Previous Projector
--   id:locate() -> bool                 a wake got no answer (EP A1): one search, if allowed
--   id:info() -> table                  what Composer shows (below)
--   id:stop()
--
-- The rules:
-- * The MAC is the only per-unit identity the network offers (EP F7). It is learned from the
--   controller's ARP table after an exchange at the dealer's address, only when none is stored
--   and no override is typed (EP A8). The projector's own report (`%2ACKN=`, its wired MAC in
--   upper case, 08 R2.4) is the second source; nothing is ever learned from it, nor from
--   another address. A typed MAC Address Override wins over both.
-- * Verdicts: learned (nothing stored: the ARP MAC); same (ARP equals the MAC in use, or ARP
--   differs and the report from the bound address equals it: another interface, Wi-Fi, EP A6);
--   unverified (ARP has no entry: another segment, EP N3; not a hold); mismatch (ARP differs and
--   the report differs or does not come within IDENTITY_REPORT_MS, or no listener is bound, or
--   no search may be sent): held.
-- * held() is true from a mismatch until a click (Use This Projector, Use Previous Projector) or
--   a later check that finds the MAC in use again (§10.3: "a click, or the right device
--   answers"); while a doubt waits for the report; and while the identity strings show another
--   AWOL line (EP A4, `CLSS ?` other than `CLASS2`). An absent ARP entry, a silence or a reset
--   never releases a hold. Reads are never held: held() gates only state-changing jobs (§4.7).
-- * Searches: at most one per SRCH_MIN_GAP_MS from this module (§5.6); a search Find Projector
--   sends is the listener's and does not count. An ARP MAC that a report once vouched for, for
--   the same MAC in use, is accepted again without a search.
-- * Never: overwrites the stored MAC except on first learning or a click; moves the address
--   (V17: a report of the stored MAC from another address only sets info.moved, for Attention);
--   logs a MAC whole (only its last two octets, §4.1).
--
-- id:info() = { mac, how, at, stored, override, arp, reported, verdict, held, checking, wifi,
--   moved = ip | nil, family = "ltv" | "other" | nil, model, sver, name, clss,
--   history = { { mac | nil, until = epoch }, ... } }
--
-- Persists `awol.identity` = { mac, how, at, model, sver, name, history } (§3.11) through
-- ctx.store, only when it changes.

local M = {}

M.KEY = "awol.identity"
M.HISTORY_MAX = 3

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
		pending = nil,      -- a doubt waiting for the report: { done = { fn... }, ref, arp, timer }
		arp = nil,          -- the ARP MAC of the last check
		reported = nil,     -- the bound address's own report since the last reset
		moved = nil,        -- { ip, address }: the MAC in use reported from another address
		clss = nil,
		vouched = {},       -- "ref>arp" -> true: an ARP MAC the projector's report vouched for
		last_search = nil,  -- epoch of this module's last search
		signature = nil,    -- what on_change last told
	}, I)
	self:restore()
	return self
end

function I:call(name, ...)
	local fn = self.ctx[name]
	if type(fn) ~= "function" then return nil end
	local ok, a, b = pcall(fn, ...)
	if not ok then
		self.log.warn("identity: %s failed: %s", name, tostring(a))
		return nil
	end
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
	return nil
end

function I:read_arp()
	return M.normalize(self:call("arp"))
end

function I:verdict()
	return self.verdict_
end

function I:held()
	return self.hold or self.pending ~= nil or M.family(self.clss, self.id.sver) == "other"
end

-- Searches ------------------------------------------------------------------------------

function I:may_search()
	if self:call("listening") ~= true then return false end
	local gap = (self.config.SRCH_MIN_GAP_MS or 300000) / 1000
	return self.last_search == nil or self:epoch() - self.last_search >= gap
end

function I:try_search()
	if not self:may_search() then return false end
	local sent = self:call("search")
	if sent == false then return false end
	self.last_search = self:epoch()
	return true
end

function I:locate()
	if self.stopped or not self:mac() then return false end
	return self:try_search()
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

function I:finish(verdict, done)
	self:settle(verdict)
	self:notify()
	self:run_done({ done })
end

function I:mismatch_log(ref, arp, reported)
	self.log.warn("identity: %s answers as %s (ARP)%s, not %s: state-changing commands held",
		tostring(self:address() or "the address"), M.short(arp),
		reported and (", reports " .. M.short(reported)) or "", M.short(ref))
end

-- The report decides a doubt: the MAC in use, or another one.
function I:decide(ref, arp, reported)
	if reported == ref then
		self.vouched[ref .. ">" .. arp] = true
		self.log.info("identity: ARP shows %s, the projector reports %s: the same projector (another interface)",
			M.short(arp), M.short(ref))
		return "same"
	end
	self:mismatch_log(ref, arp, reported)
	return "mismatch"
end

function I:check(done)
	if self.stopped then return end
	if self.pending then
		table.insert(self.pending.done, done)
		return
	end
	local arp = self:read_arp()
	self.arp = arp
	local ref = self:mac()
	if not ref then
		if not arp then return self:finish("unverified", done) end
		-- A report already in hand cross-checks it (info.wifi, EP A6, A8); no search is sent for it,
		-- so the next doubt still has its search.
		self:learn(arp)
		return self:finish("learned", done)
	end
	if not arp then return self:finish("unverified", done) end
	if arp == ref or self.vouched[ref .. ">" .. arp] then return self:finish("same", done) end
	if self.reported then return self:finish(self:decide(ref, arp, self.reported), done) end
	if not self:try_search() then
		self:mismatch_log(ref, arp, nil)
		return self:finish("mismatch", done)
	end
	local ms = self.config.IDENTITY_REPORT_MS or 3000
	self.pending = { done = { done }, ref = ref, arp = arp }
	self.pending.timer = self.ctx.timer(ms, function()
		if self.stopped or not self.pending then return end
		self:mismatch_log(ref, arp, nil)
		self:end_pending("mismatch")
	end)
	self:notify()
end

function I:learn(mac)
	local id, now = self.id, self:epoch()
	table.insert(id.history, 1, { mac = id.mac, ["until"] = now })
	while #id.history > M.HISTORY_MAX do table.remove(id.history) end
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
		self.reported = mac
		if mac == ref then self.moved = nil end
		local p = self.pending
		if p then return self:end_pending(self:decide(p.ref, p.arp, mac)) end
	elseif ref and mac == ref then
		if not (self.moved and self.moved.ip == ip) then
			self.log.warn("identity: the projector (%s) now answers at %s, not %s: the address is left as it is",
				M.short(mac), ip, tostring(address or "no address"))
		end
		self.moved = { ip = ip, address = address }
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

-- Clicks --------------------------------------------------------------------------------

function I:replace(mac, how)
	local id, now = self.id, self:epoch()
	table.insert(id.history, 1, { mac = id.mac, ["until"] = now })
	while #id.history > M.HISTORY_MAX do table.remove(id.history) end
	id.mac, id.how, id.at = mac, mac and how or nil, mac and now or nil
	self:persist()
end

function I:accept_current()
	if self.stopped then return nil, "stopped" end
	if M.family(self.clss, self.id.sver) == "other" then
		return nil, "another AWOL line answers at the address: this driver controls the LTV series"
	end
	local candidate = self.reported or self:read_arp() or self.arp
	if not candidate then return nil, "nothing answers at the address" end
	local previous = self.id.mac
	if candidate ~= previous then self:replace(candidate, "accepted") end
	self.log.info("identity: Use This Projector: now %s (was %s)", M.short(candidate), M.short(previous))
	self:end_pending("same")
	self:settle("same")
	self:notify()
	local o = self:override()
	return { mac = candidate, previous = previous, override = (o ~= nil and o ~= candidate) and o or nil }
end

function I:use_previous()
	if self.stopped then return nil, "stopped" end
	local entry = self.id.history[1]
	if not entry or (entry.mac == nil and self.id.mac == nil) then return nil, "no previous projector" end
	table.remove(self.id.history, 1)
	local current = self.id.mac
	self:replace(entry.mac, "accepted")
	self.log.info("identity: Use Previous Projector: now %s (was %s)", M.short(entry.mac), M.short(current))
	self.hold, self.vouched = false, {}
	self:end_pending("unknown")
	self.verdict_ = "unknown"
	self:notify()
	-- The projector answers: compare it with the restored MAC now (an undone first learning is
	-- learned again only at the next check, after the dealer corrected the address).
	if self.arp and entry.mac then self:check() end
	return { mac = entry.mac, previous = current }
end

-- What Composer shows -------------------------------------------------------------------

function I:info()
	local mac, how = self:mac()
	local address = self:address()
	if self.moved and (self.moved.address ~= address or self.moved.ip == address) then self.moved = nil end
	local wifi = false
	if mac and self.arp and self.reported then
		wifi = (self.arp ~= mac and self.reported == mac) or (self.arp == mac and self.reported ~= mac)
	end
	local id = self.id
	return {
		mac = mac, how = how, at = (how ~= "override") and id.at or nil, stored = id.mac, override = self:override(),
		arp = self.arp, reported = self.reported, verdict = self.verdict_, held = self:held(),
		checking = self.pending ~= nil, wifi = wifi, moved = self.moved and self.moved.ip or nil,
		family = M.family(self.clss, id.sver), model = id.model, sver = id.sver, name = id.name, clss = self.clss,
		history = copy_history(id.history),
	}
end

function I:notify()
	if self.stopped then return end
	local info = self:info()
	local parts = {}
	for _, k in ipairs({ "mac", "how", "stored", "override", "arp", "reported", "verdict", "held", "checking",
		"wifi", "moved", "family", "model", "sver", "name", "clss" }) do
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
	self.stopped = true
end

return M

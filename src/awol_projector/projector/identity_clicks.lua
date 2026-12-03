-- identity's searches, its adoption of a found MAC and its two clicks, split from projector/identity.lua
-- (docs/v1-design.md §4.13, V61; docs/address-follow-design.md §12.3), whose object they extend:
-- identity.lua's header holds the contract, the rules and the interface. install(I, M) adds these methods to
-- identity's class table (M is identity's module table: normalize, short, family, HISTORY_MAX); nothing here is
-- called from outside identity.lua except through the object.
--
--   id:adopt(mac) -> true | nil, why        a TENTATIVE MAC (address-follow AF12, AF19), in memory, how "ackn"
--   id:settle_adopted() -> true | nil, why  the ARP confirmation held: persist it, history as a first learning
--   id:drop_adopted(mac) -> bool            forget an adopted MAC (AF4), tentative or settled; history kept
--   id:accept_current() -> info | nil, why  Use This Projector
--   id:use_previous() -> info | nil, why    Use Previous Projector
--
-- The rules:
-- * A tentative MAC is the one the projector's own report gave (`%2ACKN=`, the wired MAC). It is never
--   vouched for: check() against it is strict, ARP must equal it, and a different ARP MAC holds as `mismatch`
--   (address-follow AF12) without waiting for a report, which any host could send (F14). It is never
--   persisted before it is settled, so a restart in the middle of an adoption loses it and the address module
--   restores it from `wrote.mac` (address-follow §5.3 row 1).
-- * A device that already has a MAC refuses to adopt another one (address-follow AF22: no adoption of another
--   MAC for a device that has one); the same MAC is accepted, so an override that names the unit can be adopted.
-- * Searches: at most one per SRCH_MIN_GAP_MS from this module, on top of listener:search(owner)'s own gap and
--   hourly cap, which refuse with `gap` or `hour` (address-follow AF11). identity:locate() is gone: the address
--   module owns the searches after a failed wake (V46).

local M = {}

function M.install(I, ID)
	-- Searches ----------------------------------------------------------------------------

	function I:may_search()
		if self:call("listening") ~= true then return false end
		local gap = (self.config.SRCH_MIN_GAP_MS or 300000) / 1000
		return self.last_search == nil or self:epoch() - self.last_search >= gap
	end

	-- listener:search("identity") answers false (and a reason) when nothing was sent: the stricter gap here,
	-- or the listener's own (gap, hour), or no listener.
	function I:try_search()
		if not self:may_search() then return false end
		-- Nothing was sent when there is no search callback, when it raised, or when it answers false; a callback
		-- that answers nothing (nil) or anything else is taken to have sent it.
		local ran, sent = self:invoke("search", "identity")
		if not ran or sent == false then return false end
		self.last_search = self:epoch()
		return true
	end

	-- Adoption -----------------------------------------------------------------------------

	function I:adopt(mac)
		if self.stopped then return nil, "stopped" end
		mac = ID.normalize(mac)
		if not mac then return nil, "not a MAC address" end
		local stored = self.id.mac
		if stored and stored ~= mac then return nil, "this device already has a MAC" end
		local was = self.tentative
		self.tentative = { mac = mac, at = self:epoch() }
		for key in pairs(self.vouches) do
			if key:sub(1, #mac + 1) == mac .. ">" then self.vouches[key] = nil end
		end
		if not was or was.mac ~= mac then
			self.log.info("identity: adopting MAC %s from the projector's own report, not yet confirmed", ID.short(mac))
		end
		self:notify()
		return true
	end

	function I:settle_adopted()
		if self.stopped then return nil, "stopped" end
		local t = self.tentative
		if not t then return nil, "nothing was adopted" end
		self.tentative = nil
		if self.id.mac ~= t.mac then
			self:push_history(self.id.mac)
			self.id.mac, self.id.how, self.id.at = t.mac, "ackn", self:epoch()
			self:persist()
		end
		self.log.info("identity: adopted MAC %s confirmed by the controller's ARP table", ID.short(t.mac))
		self:notify()
		return true
	end

	-- The dealer typed another address before any command relied on the adopted projector (AF4): the
	-- tentative MAC is forgotten, or the settled one taken back. History keeps it, so Use Previous Projector
	-- still brings it back. Only an adopted MAC (how "ackn") is ever dropped, never a learned, typed or
	-- accepted one.
	function I:drop_adopted(mac)
		if self.stopped then return false end
		if mac ~= nil then
			mac = ID.normalize(mac)
			if not mac then return false end
		end
		local id = self.id
		local before = self:mac()
		local gone = nil
		local t = self.tentative
		if t and (mac == nil or t.mac == mac) then
			self.tentative = nil
			gone = t.mac
		end
		if id.mac and id.how == "ackn" and (mac == nil or id.mac == mac) then
			gone = id.mac
			self:push_history(id.mac)
			id.mac, id.how, id.at = nil, nil, nil
			self:persist()
		end
		if not gone then return false end
		self.log.info("identity: the adopted MAC %s was forgotten", ID.short(gone))
		-- The MAC in use is what the hold and the verdict were about: they go with it, unless it stays
		-- (a tentative MAC that was also the stored one, or a typed override that outranks it).
		if self:mac() ~= before then
			self.hold = false
			self.vouches = {}
			self:end_pending("unknown")
			self.verdict_ = "unknown"
		end
		self:notify()
		return true
	end

	-- Clicks ---------------------------------------------------------------------------------

	function I:replace(mac, how)
		local id, now = self.id, self:epoch()
		self:push_history(id.mac, now)
		id.mac, id.how, id.at = mac, mac and how or nil, mac and now or nil
		self.tentative = nil
		self:persist()
	end

	function I:accept_current()
		if self.stopped then return nil, "stopped" end
		if ID.family(self.clss, self.id.sver) == "other" then
			return nil, "another AWOL line answers at the address: this driver controls the LTV series"
		end
		local candidate = self.reported or self:read_arp() or self.arp
		if not candidate then return nil, "nothing answers at the address" end
		local previous = self.id.mac
		if candidate ~= previous then self:replace(candidate, "accepted") end
		self.tentative = nil
		self.log.info("identity: Use This Projector: now %s (was %s)", ID.short(candidate), ID.short(previous))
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
		self.log.info("identity: Use Previous Projector: now %s (was %s)", ID.short(entry.mac), ID.short(current))
		self.hold, self.vouches = false, {}
		self:end_pending("unknown")
		self.verdict_ = "unknown"
		self:notify()
		-- The projector answers: compare it with the restored MAC now (an undone first learning is
		-- learned again only at the next check, after the dealer corrected the address).
		if self.arp and entry.mac then self:check() end
		return { mac = entry.mac, previous = current }
	end
end

return M

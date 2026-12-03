-- Find Projector, the ACKN code and Use This Address: the address actions of projector/actions.lua
-- (docs/v1-design.md sections 3.6, 4.17, V46, V61; docs/address-follow-design.md AF14, section 12.3, 12.5).
-- Cut out of actions.lua as a pure move first (V61); install(A, h) adds these methods to actions.lua's
-- object, and nothing here is called from outside it.
--
--   h = { call, try, outcome, later, cancel, obj, address }   actions.lua's helpers: call(self, object, name,
--       ...) and try(self, what, fn, ...) return ok and the results (every call into another object is under
--       pcall; call passes the object as the method's self, try calls a plain function); outcome(self, record) ends
--       an action in its one record; later(self, ms, fn) and cancel(self, handle) are its timers; obj(self, name)
--       is a late-bound collaborator (the object, or nil while it is not built); address(self) is the bound host.
--
-- Find Projector (v1 section 3.6, address-follow AF14): one search through the finder's window
-- (fd:window(done, { owner = "click", classify = true }): a click is exempt from the 60 s gap and the hourly
-- cap of listener:search), SEARCH_WINDOW_MS of replies fed to the finder by ac:ackn, then the finder reads and
-- classifies each answer (`CLSS ?`, `SVER ?`, `INF2 ?`, never a digest) and sets the offer Use This Address
-- takes. The list goes into Found Projectors with each answer's class, this device's own first, and the action
-- ends in its one record. It never writes the address. It ends at FIND_MAX_MS whatever is still being read,
-- with what is known (the finder goes on reading and still sets the offer).
--
-- A click that arrives while another owner's window is open (the address module's wake, outage, mismatch and
-- start searches classify nothing) is not given a search of its own: the finder lets it join (true, "joined")
-- and hands it the other window's list, which may hold answers with no class and sets no offer. So when the
-- list that comes back has an answer without a class, this file asks the finder to classify the heard list
-- (fd:evaluate, which also sets the offer) before it reports, under the same cap.
--
-- Use This Address (AF14): the address module's ad:use_this(done) reads the offer again, skips the gates that
-- protect the dealer from the driver, and writes the address; this file turns its answer into the action's one
-- record. done(true, nil, { address, was }) is "now ADDRESS (was OLD)"; done(false, reason, detail) is
-- "not done (phrase)", the reason a key of texts.REASONS (nothing_to_use, offer_stale, other_mac, claimed,
-- address_switched_off, write_refused), which this file never rewords. The five of them that mean the click had
-- nothing it may take are `refused`; anything else (write_refused, the driver's own error, no answer by
-- USE_MAX_MS) is `failed`. A `claimed` refusal names the device that holds the address (detail.device): the
-- module's own detail when it has one, else the claimed_by of the finder's offer. The click is an action's
-- counted record (v1 section 1.2, 10.6), not an address record, so it never goes through
-- surface:address_outcome.
--
-- "Can hear": Find Projector reads listener:status().receiving, not .bound (a device that hears UDP 4352
-- through the hub can search, address-follow section 8.5).

local M = {}

M.FIND_MS = 5000 -- Find Projector collects answers this long (section 3.6; config SEARCH_WINDOW_MS)
-- The latest each action reports. Find Projector: the window, then one candidate's reads (VERIFY_MS) and a
-- margin. Use This Address: what the address module can take at the very most, then a margin. The module asks
-- the finder's sibling round (finder:claims gives up at WHO_WAIT_MS plus CLAIMS_EXTRA_MS), reads the offered
-- projector (VERIFY_MS), the follower's write waits for a quiet point (QUIET_MAX_MS) and reads the binding back
-- (WRITE_READBACK_MS). The cap must be longer than all of that, or a write that lands late is reported as
-- "no result" while the Network page shows the new address. These are the defaults of config.lua's values;
-- with ctx.config the caps follow it.
M.MARGIN_MS = 5000
M.CLAIMS_EXTRA_MS = 1000
M.FIND_MAX_MS = M.FIND_MS + 120000 + M.MARGIN_MS
M.USE_MAX_MS = 3000 + M.CLAIMS_EXTRA_MS + 120000 + 10000 + 2000 + M.MARGIN_MS

-- The reasons a click is refused: it had no offer, the offer is old, it is another unit or another device's
-- address. Every other reason is a failure.
local REFUSED = { nothing_to_use = true, offer_stale = true, other_mac = true, claimed = true,
	address_switched_off = true }

-- How many answers of a finder list have no class yet.
local function unclassified(list)
	local n = 0
	for _, entry in ipairs(list) do
		if entry.class == nil then
			n = n + 1
		end
	end
	return n
end

function M.install(A, h)
	local call, try, outcome, later, cancel, obj = h.call, h.try, h.outcome, h.later, h.cancel, h.obj

	local function cfg(self, name, default)
		local v = type(self.config) == "table" and tonumber(self.config[name]) or nil
		return v or default
	end

	local function find_cap(self, window_ms)
		return window_ms + cfg(self, "VERIFY_MS", 120000) + M.MARGIN_MS
	end

	local function use_cap(self)
		return cfg(self, "WHO_WAIT_MS", 3000) + M.CLAIMS_EXTRA_MS + cfg(self, "VERIFY_MS", 120000)
			+ cfg(self, "QUIET_MAX_MS", 10000) + cfg(self, "WRITE_READBACK_MS", 2000) + M.MARGIN_MS
	end

	-- Find Projector -----------------------------------------------------------------------------

	-- What Found Projectors and Last Action show for one finder entry: the entry as it is, with `ip` (the
	-- old name of its address) and `this` (its MAC is the one in use).
	local function item_of(entry, mine)
		local item = {}
		for k, v in pairs(entry) do
			item[k] = v
		end
		item.ip = entry.address
		item.this = entry.class == "this" or (mine ~= nil and entry.mac == mine)
		return item
	end

	-- list and meta are the finder's (done(list, meta)); both are nil when FIND_MAX_MS ended the wait.
	-- `evaluated` is true on the second call, with the list fd:evaluate gave back.
	local function finish_find(self, find, list, meta, evaluated)
		if self.find ~= find then
			return
		end
		if list ~= nil then
			-- the finder's window is over: no later answer is handed on
			find.closed = true
		end
		local function over()
			self.find = nil
			cancel(self, find.cap)
		end
		local function failed(reason, result)
			over()
			return outcome(self, { cmd = "action", what = "Find Projector", result = result or "failed", reason = reason })
		end
		if type(meta) == "table" and meta.sent == false then
			self.log.warn("actions: Find Projector: nothing was sent (%s)", tostring(meta.why))
			if meta.why == "not listening" then
				return failed("not_listening", "refused")
			end
			return failed(meta.why == "error" and "error" or "search_failed")
		end
		local fd = obj(self, "finder")
		if type(list) == "table" and not evaluated and unclassified(list) > 0 and fd ~= nil
			and type(fd.evaluate) == "function" then
			-- a window another owner opened (this click joined it) hands back answers it did not classify, and
			-- set no offer: the finder classifies them now, as the click's own window would have
			self.log.debug("actions: Find Projector: %d answers have no class: asking the finder to classify them",
				unclassified(list))
			local ok = call(self, fd, "evaluate", function(done_list)
				finish_find(self, find, type(done_list) == "table" and done_list or list, meta, true)
			end)
			if ok then
				return
			end
		end
		over()
		local more = type(meta) == "table" and tonumber(meta.more) or nil
		if type(list) ~= "table" then
			local ok, all = call(self, fd, "list", true)
			list = ok and type(all) == "table" and all or {}
			local okm, n = call(self, fd, "more")
			more = okm and tonumber(n) or nil
		end
		more = more or 0
		local ok, mine = call(self, self.identity, "mac")
		mine = ok and mine and tostring(mine):lower() or nil
		local items, pending = {}, 0
		for _, entry in ipairs(list) do
			items[#items + 1] = item_of(entry, mine)
			if entry.class == nil then
				pending = pending + 1
			end
		end
		local okt, text = try(self, "texts.found", self.texts.found, items, find.window_ms, more)
		if okt then
			call(self, self.surface, "row", "Found Projectors", text)
		end
		outcome(self, { cmd = "action", what = "Find Projector", result = "landed",
			detail = { count = #items + more, window_ms = find.window_ms, more = more, pending = pending },
			ms = self.now() - find.t0 })
	end

	function A:find_projector()
		if self.find then
			return outcome(self, { cmd = "action", what = "Find Projector", result = "refused", reason = "searching" })
		end
		local ok, status = call(self, self.listener, "status")
		if not ok or type(status) ~= "table" or not status.receiving then
			return outcome(self, { cmd = "action", what = "Find Projector", result = "refused", reason = "not_listening" })
		end
		local fd = obj(self, "finder")
		if fd == nil or type(fd.window) ~= "function" then
			self.log.error("actions: Find Projector: the finder is not available")
			return outcome(self, { cmd = "action", what = "Find Projector", result = "failed", reason = "error" })
		end
		-- the window this click collects answers for, read once: the cutoff of ac:ackn, the cap and the text
		-- of Found Projectors all use it
		local window_ms = cfg(self, "SEARCH_WINDOW_MS", M.FIND_MS)
		local find = { t0 = self.now(), window_ms = window_ms }
		self.find = find
		find.cap = later(self, find_cap(self, window_ms), function()
			finish_find(self, find)
		end)
		local okw, started, why = call(self, fd, "window", function(list, meta)
			finish_find(self, find, list, meta)
		end, { owner = "click", classify = true })
		if not okw then
			return finish_find(self, find, {}, { sent = false, why = "error" })
		end
		if started == false then
			-- Nothing was sent (the finder still calls done once, a moment later: it finds the find over).
			return finish_find(self, find, {}, { sent = false, why = why })
		end
		if why == "joined" then
			self.log.info("actions: Find Projector joined a search that was already running")
		end
	end

	-- An ACKN from the listener (its on_ackn): handed to the finder while this action's search window is open,
	-- so that it is read, classified and listed with the others. The finder dedupes by address and MAC; an
	-- answer after the window (the config's SEARCH_WINDOW_MS from the click, or the finder's own end of it) is
	-- not collected, though the reads of the ones before it may still be running. The finder is fed by the
	-- driver's wiring for every other window; this is the click's own.
	function A:ackn(ip, mac)
		local find = self.find
		if self.stopped or not find or find.closed or ip == nil or mac == nil then
			return
		end
		if self.now() - find.t0 >= find.window_ms then
			return
		end
		local fd = obj(self, "finder")
		if fd ~= nil then
			call(self, fd, "heard", { cmd = "ACKN", mac = tostring(mac), ip = tostring(ip), at = self.now() })
		end
	end

	-- Use This Address ------------------------------------------------------------------------------

	-- The one record of the click, once: whatever answers later (the module's done, the cap) finds it over.
	local function end_use(self, use, record)
		if self.use ~= use or use.finished then
			return
		end
		use.finished = true
		self.use = nil
		cancel(self, use.cap)
		record.cmd, record.what, record.ms = "action", "Use This Address", self.now() - use.t0
		outcome(self, record)
	end

	-- The device that holds the offered address, from the finder's offer (the module's click-time sibling round
	-- names it itself; a class the finder already knew as claimed reaches the click with no detail).
	local function claimed_device(self)
		local fd = obj(self, "finder")
		if fd == nil or type(fd.offer) ~= "function" then
			return nil
		end
		local ok, offer = call(self, fd, "offer")
		if ok and type(offer) == "table" then
			return offer.claimed_by
		end
		return nil
	end

	local function finish_use(self, use, ok, reason, detail)
		if self.use ~= use or use.finished then
			return
		end
		local d = type(detail) == "table" and detail or nil
		if ok == true then
			local now_at = d and d.address or h.address(self)
			return end_use(self, use, { result = "landed",
				detail = { address = now_at, was = d and d.was or use.was } })
		end
		if type(reason) ~= "string" or reason == "" then
			reason = "write_refused"
		end
		if reason == "claimed" and (d == nil or d.device == nil) then
			local device = claimed_device(self)
			if device ~= nil then
				local copy = {}
				for k, v in pairs(d or {}) do
					copy[k] = v
				end
				copy.device = device
				d = copy
			end
		end
		self.log.info("actions: Use This Address: not done (%s)", reason)
		end_use(self, use, { result = REFUSED[reason] and "refused" or "failed", reason = reason, detail = d })
	end

	function A:use_this_address()
		if self.use then
			return outcome(self, { cmd = "action", what = "Use This Address", result = "refused", reason = "in_flight" })
		end
		local ad = obj(self, "address_object")
		if ad == nil or type(ad.use_this) ~= "function" then
			self.log.error("actions: Use This Address: the address module is not available")
			return outcome(self, { cmd = "action", what = "Use This Address", result = "failed", reason = "error" })
		end
		local use = { t0 = self.now(), was = h.address(self) }
		self.use = use
		use.cap = later(self, use_cap(self), function()
			-- the module gave no result in the longest it can take: this row's own reason, not the network layer's
			end_use(self, use, { result = "failed", reason = "use_no_result" })
		end)
		local ok, started, why = call(self, ad, "use_this", function(done_ok, reason, detail)
			finish_use(self, use, done_ok, reason, detail)
		end)
		if not ok then
			return finish_use(self, use, false, "error")
		end
		if started ~= true then
			-- Refused at once (the reason is a key), or a module that answered nothing usable.
			finish_use(self, use, false, (type(why) == "string" and why ~= "") and why or "error")
		end
	end
end

return M

-- projector/actions.lua and projector/actions_address.lua: the Composer actions of docs/v1-design.md
-- section 3.6 and the programming commands of section 3.10. Test Connection and Find Projector only read;
-- Use This Address writes only the address, through the address module (address-follow AF14); Use This
-- Projector and Use Previous Projector change only the driver's own identity; Picture Blank and Send Key go
-- through the same modules as the proxy (AV A2); each action and command ends in exactly one outcome (AC1).
-- Spec doubles stand for the queue, identity, listener, finder, address module, power, picture and keys as
-- sections 4.7 to 4.14, 4.22 and 4.23 state them.

local actions = require("projector.actions")
local texts = require("projector.texts")

local MAC1, MAC2, MAC3 = "00:00:5e:00:53:01", "00:00:5e:00:53:02", "00:00:5e:00:53:03"

-- A clock with timers (ctx.now, ctx.timer).
local function clock()
	local c = { ms = 0, list = {} }
	local Handle = { cancel = function(self) self.cancelled = true end }
	Handle.__index = Handle
	function c.now() return c.ms end
	function c.timer(ms, fn)
		local h = setmetatable({ due = c.ms + ms, fn = fn }, Handle)
		c.list[#c.list + 1] = h
		return h
	end
	function c.advance(ms)
		local stop = c.ms + ms
		while true do
			local next_h
			for _, h in ipairs(c.list) do
				if not h.cancelled and not h.fired and h.due <= stop and (next_h == nil or h.due < next_h.due) then next_h = h end
			end
			if not next_h then break end
			c.ms = next_h.due
			next_h.fired = true
			next_h.fn()
		end
		c.ms = stop
	end
	function c.pending()
		local n = 0
		for _, h in ipairs(c.list) do
			if not h.cancelled and not h.fired then n = n + 1 end
		end
		return n
	end
	return c
end

-- The finder as address-follow section 12.3 states it, as far as the actions call it: window(done, opts) (the
-- search, 5 s of answers, then the reads, then done(list, meta)), heard(item), list(all), more(), offer().
local function addr_key(a)
	local p1, p2, p3, p4 = a:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
	return string.format("%03d.%03d.%03d.%03d", p1, p2, p3, p4)
end

local function world(opts)
	opts = opts or {}
	local w = { jobs = {}, records = {}, rows = {}, calls = {}, errors = {}, found_calls = {}, heard = {},
		clock = clock(), epoch = os.time({ year = 2026, month = 12, day = 3, hour = 21, min = 10 }),
		host = opts.address == nil and "10.0.2.160" or opts.address or nil }
	local c = w.clock
	local function log_error(fmt, ...) w.errors[#w.errors + 1] = string.format(fmt, ...) end
	local log = { error = log_error, warn = function() end, info = function() end, debug = function() end }
	-- the queue answers each job after `delay` ms with answers[op](job), or never
	w.answers = opts.answers or {
		identity_read = function() return { outcome = "replied", server = "pjlink", written = true,
			reply = { class = "2", cmd = "SVER", value = "V1.00.1A.20250506.0101.0202" } } end,
		probe = function() return { outcome = "connected", server = "k01", written = false } end,
	}
	w.queue = {
		submit = function(_, job)
			w.jobs[#w.jobs + 1] = job
			if opts.refuse_jobs then return nil, "identity held" end
			local answer = w.answers[job.op]
			if answer then
				c.timer(opts.delay or 100, function() job.done(answer(job), { attempts = 1 }) end)
			end
			return #w.jobs
		end,
	}
	w.identity = {
		current = opts.mac == nil and MAC1 or opts.mac or nil,
		verdict_ = opts.verdict or "same",
		mac = function(self) return self.current, "arp" end,
		verdict = function(self) return self.verdict_ end,
		check = function(self, done)
			w.calls[#w.calls + 1] = "identity:check"
			if opts.check_never then return end
			c.timer(10, function() done(self.verdict_) end)
		end,
		accept_current = function(self)
			w.calls[#w.calls + 1] = "identity:accept_current"
			if opts.accept_fails then return nil, "nothing answers at the address" end
			local previous = self.current
			self.current = opts.candidate or MAC2
			return { mac = self.current, previous = previous }
		end,
		use_previous = function(self)
			w.calls[#w.calls + 1] = "identity:use_previous"
			if opts.no_previous then return nil, "no previous projector" end
			local previous = self.current
			self.current = MAC1
			return { mac = MAC1, previous = previous }
		end,
	}
	-- "can hear": bound (this device holds UDP 4352), or receiving through the hub (opts.hub)
	w.listener = {
		status = function()
			local bound = opts.bound ~= false
			local receiving = bound
			if opts.hub then bound, receiving = false, true end
			if opts.receiving ~= nil then receiving = opts.receiving end
			return { bound = bound, receiving = receiving, err = (not bound and not receiving) and "in use" or nil }
		end,
		search = function() w.calls[#w.calls + 1] = "listener:search"; return true end,
	}
	local function classes(entry)
		if opts.classes and opts.classes[entry.address] then return opts.classes[entry.address] end
		return entry.mac == MAC1 and "this" or "eligible"
	end
	-- the classes of the finder's entries and the one eligible candidate it offers (finder:settle_offer)
	local function classify_all(self)
		local elig
		for _, e in ipairs(self.entries) do
			e.class = e.class or classes(e)
			if e.class == "eligible" then elig = (elig == nil) and e or false end
		end
		self.offer_ = elig and { address = elig.address, mac = elig.mac, class = "eligible", at = c.ms } or nil
	end
	w.finder = {
		entries = {},
		offer_ = opts.offer,
		-- opts.join = { ms, heard = { { address, mac, class? } } }: another owner's window is open and this click joins
		-- it (true, "joined"): it ends opts.join.ms from now with the answers heard so far, and the finder sets no
		-- offer for them unless they carry a class (a window that classifies)
		window = function(self, done, o)
			w.calls[#w.calls + 1] = "finder:window " .. tostring(o.owner) .. (o.classify and " classify" or "")
			if opts.finder_raises then error("boom") end
			if opts.finder_refuses then
				c.timer(1, function() done({}, { sent = false, why = opts.finder_refuses }) end)
				return false, opts.finder_refuses
			end
			self.entries, self.offer_, self.done = {}, nil, done
			if opts.join then
				for _, h in ipairs(opts.join.heard or {}) do
					self.entries[#self.entries + 1] = { address = h.address, mac = h.mac, class = h.class }
				end
				c.timer(opts.join.ms, function()
					done(self:list(not opts.join.classified), { sent = true, more = 0 })
				end)
				return true, "joined"
			end
			if opts.finder_never then return true end
			c.timer((opts.window_ms or actions.FIND_MS) + (opts.classify_ms or 0), function()
				classify_all(self)
				done(self:list(), { sent = true, more = opts.more or 0 })
			end)
			return true
		end,
		-- every heard entry without a class gets one, the offer is set, then done(list)
		evaluate = function(self, done)
			w.calls[#w.calls + 1] = "finder:evaluate"
			if opts.evaluate_raises then error("boom") end
			self.eval_done = done
			if opts.evaluate_never then return end
			c.timer(opts.evaluate_ms or 200, function()
				classify_all(self)
				done(self:list())
			end)
		end,
		heard = function(self, item)
			w.calls[#w.calls + 1] = "finder:heard " .. item.ip
			w.heard[#w.heard + 1] = item
			local mac = item.mac:lower()
			for _, e in ipairs(self.entries) do
				if e.address == item.ip and e.mac == mac then return true end
			end
			self.entries[#self.entries + 1] = { address = item.ip, mac = mac }
			return true
		end,
		list = function(self, all)
			local out = {}
			for _, e in ipairs(self.entries) do
				if e.class or all then out[#out + 1] = { address = e.address, mac = e.mac, class = e.class } end
			end
			table.sort(out, function(x, y)
				if (x.class == "this") ~= (y.class == "this") then return x.class == "this" end
				return addr_key(x.address) < addr_key(y.address)
			end)
			return out
		end,
		more = function() return opts.more or 0 end,
		offer = function(self) return self.offer_ end,
	}
	-- the address module's click: ad:use_this(done) -> true (under way, done follows) | false, reason
	-- opts.use: nil (take the finder's offer, else refuse nothing_to_use) or a plan
	-- { refuse = key } | { bare_false } | { ok = true, address, detail, ms, sync, never } | { reason = key, detail } |
	-- { returns_nil }
	w.address_object = {
		use_this = function(_, done)
			w.calls[#w.calls + 1] = "address:use_this"
			if opts.use_raises then error("boom") end
			local plan = opts.use
			if plan == nil then
				local offer = w.finder:offer()
				plan = offer and { ok = true, address = offer.address } or { refuse = "nothing_to_use" }
			end
			if plan.refuse then return false, plan.refuse end
			if plan.bare_false then return false end
			if plan.returns_nil then return nil end
			w.use_done = done
			local function finish()
				if plan.ok then
					local was = w.host
					w.host = plan.address or "10.0.2.161"
					done(true, nil, plan.detail ~= false and (plan.detail or { address = w.host, was = was }) or nil)
				else
					done(false, plan.reason, plan.detail)
				end
			end
			if plan.sync then finish() return true end
			if plan.never then return true end
			c.timer(plan.ms or 1500, finish)
			return true
		end,
		proven = function() w.calls[#w.calls + 1] = "address:proven" end,
	}
	w.power = { hint = function(_, kind) w.calls[#w.calls + 1] = "power:hint " .. kind end }
	local function emit(r) w.records[#w.records + 1] = r end
	w.picture = { blank = function(_, state, from)
		w.calls[#w.calls + 1] = "picture:blank " .. state .. " " .. from
		emit({ cmd = "blank", what = state, result = "landed", detail = { stored = state }, from = from })
	end }
	w.keys = { press = function(_, key, from)
		w.calls[#w.calls + 1] = "keys:press " .. key .. " " .. from
		emit({ cmd = "key", what = key, result = "accepted", from = from })
	end }
	-- an action's record never goes through surface:address_outcome (address records only, v1 section 10.6)
	w.surface = { row = function(_, name, text) w.rows[name] = text end,
		address_outcome = function() w.calls[#w.calls + 1] = "surface:address_outcome" end }
	w.transport = { health = function(_, server) return { state = (opts.health or {})[server] or "ok" } end }
	-- texts.found is spied on: what Find Projector hands it is the contract between this file and texts
	w.texts_ = setmetatable({ found = function(items, ms, more)
		w.found_calls[#w.found_calls + 1] = { items = items, ms = ms, more = more }
		if opts.texts_found_raises then error("boom") end
		return texts.found(items, ms, more)
	end }, { __index = texts })
	local ctx = {
		log = log, now = c.now, epoch = function() return w.epoch end, timer = c.timer,
		transport = w.transport, queue = w.queue, identity = w.identity, listener = w.listener, power = w.power,
		picture = w.picture, keys = w.keys, surface = w.surface, texts = w.texts_,
		on_outcome = emit,
		address = function() return w.host end,
		pjlink = { line = function(name) return name == "SVER_Q" and "%2SVER ?\r" or nil end },
		config = opts.config,
	}
	if opts.direct then
		-- the objects themselves, as a spec or a driver that has them already built may pass them
		ctx.finder, ctx.address_object = w.finder, w.address_object
	else
		-- late-bound, as driver.lua passes them (the build order has cycles): nil while not built
		ctx.finder = function()
			if opts.no_finder then return nil end
			return w.finder
		end
		ctx.address_object = function()
			if opts.no_address_object then return nil end
			return w.address_object
		end
	end
	w.ac = actions.new(ctx)
	-- the Last Action texts, without the "21:10 " every record of this world carries
	function w.texts()
		local out = {}
		for _, r in ipairs(w.records) do
			local text = texts.last_action(r)
			assert.equal("21:10 ", text:sub(1, 6))
			out[#out + 1] = text:sub(7)
		end
		return out
	end
	return w
end

-- A record without the fields every record of this world carries (when, who sent it, how long it took).
local function core(r)
	local out = {}
	for k, v in pairs(r) do
		if k ~= "at" and k ~= "from" and k ~= "ms" then out[k] = v end
	end
	return out
end

local function no_state_changes(w)
	for _, job in ipairs(w.jobs) do
		assert.is_false(job.changes_state, job.op)
		assert.equal("user", job.prio, job.op)
	end
end

describe("projector.actions", function()
	describe("registration", function()
		it("registers the five actions and the two commands in common/dispatch.lua", function()
			package.loaded["common.dispatch"] = nil
			local dispatch = require("common.dispatch")
			local w = world()
			w.ac:register(dispatch)
			for _, name in ipairs({ "TestConnection", "FindProjector", "UseThisAddress", "UseThisProjector",
				"UsePreviousProjector" }) do
				assert.is_function(dispatch.actions[name], name)
			end
			assert.is_function(dispatch.commands.Picture_Blank)
			assert.is_function(dispatch.commands.Send_Key)
			dispatch.execute_command("LUA_ACTION", { ACTION = "UsePreviousProjector" })
			dispatch.execute_command("Send Key", { Key = "Home" })
			dispatch.execute_command("Picture Blank", { State = "Toggle" })
			assert.same({ "identity:use_previous", "power:hint identity", "keys:press home programming",
				"picture:blank Toggle programming" }, w.calls)
			package.loaded["common.dispatch"] = nil
		end)

		it("every action ends in exactly one record, however it is reached (AC1)", function()
			package.loaded["common.dispatch"] = nil
			local dispatch = require("common.dispatch")
			for _, action in ipairs(actions.ACTIONS) do
				local w = world()
				w.ac:register(dispatch)
				dispatch.execute_command("LUA_ACTION", { ACTION = action.command })
				w.clock.advance(actions.FIND_MAX_MS + actions.USE_MAX_MS)
				assert.equal(1, #w.records, action.name)
				assert.equal("action", w.records[1].cmd, action.name)
				assert.equal(action.name, w.records[1].what, action.name)
				assert.equal(0, w.clock.pending(), action.name .. " leaves no timer")
			end
			package.loaded["common.dispatch"] = nil
		end)

		it("lists the actions and commands of sections 3.6 and 3.10 with unique sort orders", function()
			local seen = {}
			for _, a in ipairs(actions.ACTIONS) do
				assert.is_nil(seen[a.order])
				seen[a.order] = true
			end
			-- Use This Address is order 2 since 2026-12-03 and the two after it moved up (v1 section 3.6)
			local rows = {}
			for _, a in ipairs(actions.ACTIONS) do rows[#rows + 1] = a.order .. " " .. a.name .. " " .. a.command end
			assert.same({ "0 Test Connection TestConnection", "1 Find Projector FindProjector",
				"2 Use This Address UseThisAddress", "3 Use This Projector UseThisProjector",
				"4 Use Previous Projector UsePreviousProjector" }, rows)
			assert.same({ "Picture Blank", "Send Key" }, { actions.COMMANDS[1].name, actions.COMMANDS[2].name })
			assert.same({ 0, 1 }, { actions.COMMANDS[1].order, actions.COMMANDS[2].order })
		end)
	end)

	describe("Test Connection", function()
		it("reads each server once, checks the identity, and writes one summary", function()
			local w = world()
			w.ac:test_connection()
			w.clock.advance(1000)
			-- G3: the MAC and the firmware are left to their own rows; the record still carries both
			-- beta 4 (H4): all fine reads "all ok" with PJLink's time; the parts stay in the record
			assert.same({ "Test: all ok, PJLink 0.1 s" }, w.texts())
			assert.same({ MAC1, "same", "V1.00.1A.20250506.0101.0202", "answer", 100, "answer" },
				{ w.records[1].detail.mac, w.records[1].detail.verdict, w.records[1].detail.sver,
					w.records[1].detail.pjlink.seen, w.records[1].detail.pjlink.ms, w.records[1].detail.k01.seen })
			assert.same({ "identity_read", "probe" }, { w.jobs[1].op, w.jobs[2].op })
			assert.equal("%2SVER ?\r", w.jobs[1].pjlink)
			assert.equal("query", w.jobs[1].kind)
			assert.equal("probe", w.jobs[2].kind)
			assert.same({ "identity:check" }, w.calls)
			no_state_changes(w)
			assert.equal("landed", w.records[1].result)
			assert.equal(0, w.clock.pending())
		end)

		it("reports what did not answer, and checks no identity when nothing answered", function()
			local w = world({ verdict = "unknown", answers = {
				identity_read = function() return { outcome = "busy", server = "pjlink", written = false } end,
				probe = function() return { outcome = "connect_timeout", server = "k01", written = false } end,
			} })
			w.ac:test_connection()
			w.clock.advance(1000)
			-- beta 4 (H4): the worst first, then a count; what the count stands for is in the record
			assert.same({ "Test: PJLink busy, +2 more" }, w.texts())
			assert.same({ MAC1, "unknown", "busy", "silent" }, { w.records[1].detail.mac, w.records[1].detail.verdict,
				w.records[1].detail.pjlink.seen, w.records[1].detail.k01.seen })
			assert.is_nil(w.records[1].detail.sver)
			assert.same({}, w.calls)
			assert.equal("failed", w.records[1].result)
		end)

		it("names PJLink switched off when the queue finds no usable route", function()
			local w = world({ health = { pjlink = "off" }, answers = {
				identity_read = function() return { outcome = "unusable", written = false } end,
				probe = function() return { outcome = "connected", written = false } end,
			} })
			w.ac:test_connection()
			w.clock.advance(1000)
			assert.same({ "Test: PJLink off" }, w.texts())
			assert.same({ MAC1, "same", "answer" },
				{ w.records[1].detail.mac, w.records[1].detail.verdict, w.records[1].detail.k01.seen })
		end)

		it("words what PJLink showed from the result's reason key", function()
			local w = world({ answers = {
				identity_read = function()
					return { outcome = "unusable", reason = "pjlink_password_required", written = false }
				end,
				probe = function() return { outcome = "error", reason = "k01_mute", written = false } end,
			} })
			w.ac:test_connection()
			w.clock.advance(1000)
			assert.same({ "Test: PJLink pw set, 4660 mute" }, w.texts())
			assert.same({ MAC1, "same", "auth_required", "mute" }, { w.records[1].detail.mac,
				w.records[1].detail.verdict, w.records[1].detail.pjlink.seen, w.records[1].detail.k01.seen })
		end)

		it("ends in one outcome when the queue refuses at once", function()
			local w = world({ refuse_jobs = true, verdict = "unknown" })
			w.ac:test_connection()
			w.clock.advance(1000)
			assert.equal(1, #w.records)
			assert.same({ "Test: PJLink unusable, +2 more" }, w.texts())
			assert.same({ MAC1, "unknown", "unusable", "unusable" }, { w.records[1].detail.mac,
				w.records[1].detail.verdict, w.records[1].detail.pjlink.seen, w.records[1].detail.k01.seen })
		end)

		it("ends in one outcome by its cap when nothing ever answers", function()
			local w = world({ answers = {} })
			w.ac:test_connection()
			w.clock.advance(actions.TEST_MAX_MS - 1)
			assert.same({}, w.records)
			w.clock.advance(1)
			assert.equal(1, #w.records)
			w.clock.advance(60000)
			assert.equal(1, #w.records)
		end)

		it("ends in one outcome when the identity check never answers", function()
			local w = world({ check_never = true })
			w.ac:test_connection()
			w.clock.advance(actions.CHECK_MAX_MS + 1000)
			assert.same({ "Test: MAC unchecked" }, w.texts())
			assert.same({ MAC1, "unknown", "V1.00.1A.20250506.0101.0202", "answer", 100, "answer" },
				{ w.records[1].detail.mac, w.records[1].detail.verdict, w.records[1].detail.sver,
					w.records[1].detail.pjlink.seen, w.records[1].detail.pjlink.ms, w.records[1].detail.k01.seen })
		end)

		it("is refused without an address, and while a test runs", function()
			local w = world({ address = false })
			w.ac:test_connection()
			assert.same({ "Test: no address" }, w.texts())
			assert.same({}, w.jobs)
			w = world()
			w.ac:test_connection()
			w.ac:test_connection()
			w.clock.advance(1000)
			assert.same({ "Test: a test is running", "Test: all ok, PJLink 0.1 s" }, w.texts())
			assert.same({ MAC1, "V1.00.1A.20250506.0101.0202" }, { w.records[2].detail.mac, w.records[2].detail.sver })
		end)
	end)

	describe("Find Projector", function()
		it("one search through the finder's window, answers fed to it for 5 s, the classified list in Found Projectors",
			function()
				local w = world()
				w.ac:find_projector()
				w.ac:ackn("10.0.2.162", MAC2:upper())
				w.ac:ackn("10.0.2.160", MAC1)
				w.ac:ackn("10.0.2.160", MAC1)
				w.clock.advance(actions.FIND_MS - 1)
				assert.same({}, w.records)
				w.clock.advance(1)
				-- the finder sends the search and owns the reads; this file sends nothing itself
				assert.same({ "finder:window click classify", "finder:heard 10.0.2.162", "finder:heard 10.0.2.160",
					"finder:heard 10.0.2.160" }, w.calls)
				assert.same({}, w.jobs, "nothing sent to the projector but what the finder sends")
				assert.same({ cmd = "ACKN", mac = MAC2:upper(), ip = "10.0.2.162", at = 0 }, w.heard[1])
				assert.equal(1, #w.found_calls)
				local found = w.found_calls[1]
				assert.equal(actions.FIND_MS, found.ms)
				assert.equal(0, found.more)
				assert.equal(2, #found.items)
				-- each answer with its class, this device's own first, the address under both names
				local this, other = found.items[1], found.items[2]
				assert.same({ "10.0.2.160", "10.0.2.160", MAC1, "this", true },
					{ this.address, this.ip, this.mac, this.class, this.this })
				assert.same({ "10.0.2.162", "10.0.2.162", MAC2, "eligible", false },
					{ other.address, other.ip, other.mac, other.class, other.this })
				-- several answers: an address and a word each (G3); the MACs are in the items above
				assert.equal("10.0.2.160 (this) · 10.0.2.162 (free)", w.rows["Found Projectors"])
				assert.same({ "Find: 2 answers" }, w.texts())
				assert.same({ cmd = "action", what = "Find Projector", result = "landed",
					detail = { count = 2, window_ms = 5000, more = 0, pending = 0 } }, core(w.records[1]))
				w.ac:ackn("10.0.2.161", MAC3)
				assert.equal(3, #w.heard, "an answer after the window is not collected")
				assert.equal(1, #w.records)
			end)

		it("sets the offer through the finder and never writes the address", function()
			local w = world()
			w.ac:find_projector()
			w.ac:ackn("10.0.2.162", MAC2)
			w.clock.advance(actions.FIND_MS)
			assert.is_table(w.finder:offer(), "the finder holds the offer Use This Address takes")
			assert.equal("10.0.2.162", w.finder:offer().address)
			assert.same({ "finder:window click classify", "finder:heard 10.0.2.162" }, w.calls)
			assert.equal("10.0.2.160", w.host)
			assert.is_nil(w.use_done, "the address module was not asked to write anything")
			-- ... and the click that follows takes it
			w.ac:use_this_address()
			w.clock.advance(5000)
			assert.same({ "Find Projector", "Use This Address" }, { w.records[1].what, w.records[2].what })
			assert.same({ "landed", { address = "10.0.2.162", was = "10.0.2.160" } },
				{ w.records[2].result, w.records[2].detail })
		end)

		it("reports no answers", function()
			local w = world()
			w.ac:find_projector()
			w.clock.advance(actions.FIND_MS)
			assert.equal("No answers in 5 s", w.rows["Found Projectors"])
			assert.same({ "Find: no answers in 5 s" }, w.texts())
			assert.equal(0, w.records[1].detail.count)
		end)

		it("ends when the finder has read every answer: the record waits for the reads", function()
			local w = world({ classify_ms = 20000 })
			w.ac:find_projector()
			w.ac:ackn("10.0.2.162", MAC2)
			w.clock.advance(actions.FIND_MS + 1000)
			w.ac:ackn("10.0.2.161", MAC3)
			assert.equal(1, #w.heard, "the window is closed: a later answer is not handed on")
			w.clock.advance(19000 - 1)
			assert.same({}, w.records)
			w.clock.advance(1)
			assert.equal(1, #w.records)
			assert.equal(1, w.records[1].detail.count)
			assert.equal(actions.FIND_MS + 20000, w.records[1].ms)
		end)

		it("counts the answers the finder only counted (more than it lists)", function()
			local w = world({ more = 3 })
			w.ac:find_projector()
			w.ac:ackn("10.0.2.162", MAC2)
			w.clock.advance(actions.FIND_MS)
			assert.equal(3, w.found_calls[1].more)
			assert.same({ 4, 3 }, { w.records[1].detail.count, w.records[1].detail.more })
		end)

		it("reports by its cap with what is known when the reads never finish, once", function()
			local w = world({ finder_never = true })
			w.ac:find_projector()
			w.ac:ackn("10.0.2.162", MAC2)
			w.ac:ackn("10.0.2.163", MAC3)
			w.clock.advance(actions.FIND_MAX_MS - 1)
			assert.same({}, w.records)
			w.clock.advance(1)
			assert.equal(1, #w.records)
			assert.same({ cmd = "action", what = "Find Projector", result = "landed",
				detail = { count = 2, window_ms = 5000, more = 0, pending = 2 } }, core(w.records[1]))
			assert.is_string(w.rows["Found Projectors"])
			w.finder.done({}, { sent = true, more = 0 }) -- a late answer of the finder
			w.clock.advance(60000)
			assert.equal(1, #w.records)
			w.ac:find_projector() -- the action is free again
			assert.same({ "finder:window click classify", "finder:heard 10.0.2.162", "finder:heard 10.0.2.163",
				"finder:window click classify" }, w.calls)
		end)

		it("its cap follows the config's windows when it is given one", function()
			local w = world({ finder_never = true, config = { SEARCH_WINDOW_MS = 5000, VERIFY_MS = 20000 } })
			w.ac:find_projector()
			w.clock.advance(30000 - 1)
			assert.same({}, w.records)
			w.clock.advance(1)
			assert.equal(1, #w.records)
			w = world({ finder_never = true, config = { SEARCH_WINDOW_MS = 8000, VERIFY_MS = 20000 } })
			w.ac:find_projector()
			w.clock.advance(33000 - 1)
			assert.same({}, w.records)
			w.clock.advance(1)
			assert.equal(1, #w.records)
		end)

		it("hands an answer on up to the last millisecond before the window's end, and not at it", function()
			local w = world({ finder_never = true })
			w.ac:find_projector()
			w.clock.advance(actions.FIND_MS - 1)
			w.ac:ackn("10.0.2.162", MAC2)
			assert.equal(1, #w.heard, "4999 ms: inside the window")
			w.clock.advance(1)
			w.ac:ackn("10.0.2.163", MAC3)
			assert.equal(1, #w.heard, "5000 ms: the window is over")
		end)

		it("the window, the cutoff and the text follow the config's SEARCH_WINDOW_MS", function()
			-- a longer window: an answer at 7 s is collected, the text and the record say 8 s
			local w = world({ config = { SEARCH_WINDOW_MS = 8000 }, window_ms = 8000 })
			w.ac:find_projector()
			w.clock.advance(7999)
			w.ac:ackn("10.0.2.162", MAC2)
			w.clock.advance(1)
			assert.equal(1, #w.heard)
			assert.equal(8000, w.found_calls[1].ms)
			assert.equal(8000, w.records[1].detail.window_ms)
			-- the window's end is the finder's: nothing is handed on after it either
			w.ac:ackn("10.0.2.163", MAC3)
			assert.equal(1, #w.heard)
			-- a shorter window: an answer at 2 s is past it
			w = world({ finder_never = true, config = { SEARCH_WINDOW_MS = 2000 } })
			w.ac:find_projector()
			w.clock.advance(1999)
			w.ac:ackn("10.0.2.162", MAC2)
			w.clock.advance(1)
			w.ac:ackn("10.0.2.163", MAC3)
			assert.equal(1, #w.heard)
			-- the default stays 5 s without a config
			w = world({ window_ms = actions.FIND_MS })
			w.ac:find_projector()
			w.clock.advance(actions.FIND_MS)
			assert.equal(5000, w.records[1].detail.window_ms)
		end)

		it("is refused while this device cannot hear UDP 4352, and while a search runs", function()
			local w = world({ bound = false })
			w.ac:find_projector()
			assert.same({}, w.calls)
			assert.same({ "Find: no UDP listener" }, w.texts())
			assert.equal("refused", w.records[1].result)
			w = world()
			w.ac:find_projector()
			w.ac:find_projector()
			w.clock.advance(actions.FIND_MS)
			assert.same({ "Find: search running", "Find: no answers in 5 s" }, w.texts())
			assert.same({ "finder:window click classify" }, w.calls)
		end)

		it("reads `receiving`, not `bound`: a device that hears UDP 4352 through the hub can search", function()
			local w = world({ hub = true })
			assert.is_false(w.listener.status().bound)
			w.ac:find_projector()
			w.clock.advance(actions.FIND_MS)
			assert.same({ "finder:window click classify" }, w.calls)
			assert.same({ "Find: no answers in 5 s" }, w.texts())
			w = world({ receiving = false })
			assert.is_true(w.listener.status().bound)
			w.ac:find_projector()
			assert.same({}, w.calls)
			assert.same({ "Find: no UDP listener" }, w.texts())
		end)

		it("a finder that sends nothing ends the action once, whatever it reports later", function()
			local w = world({ finder_refuses = "gap" })
			w.ac:find_projector()
			w.clock.advance(1000)
			assert.same({ "Find: search not sent" }, w.texts())
			assert.equal("failed", w.records[1].result)
			w = world({ finder_refuses = "not listening" })
			w.ac:find_projector()
			w.clock.advance(1000)
			assert.same({ "Find: no UDP listener" }, w.texts())
			assert.equal("refused", w.records[1].result)
			assert.equal(1, #w.records)
		end)

		it("ends failed, once, when the finder is not built or raises", function()
			local w = world({ no_finder = true })
			w.ac:find_projector()
			w.clock.advance(actions.FIND_MAX_MS)
			assert.same({ "Find: driver error (log)" }, w.texts())
			assert.same({}, w.calls)
			assert.equal(1, #w.errors)
			w = world({ finder_raises = true })
			w.ac:find_projector()
			w.ac:find_projector() -- the failed search left nothing running
			w.clock.advance(actions.FIND_MAX_MS)
			assert.same({ "Find: driver error (log)", "Find: driver error (log)" },
				w.texts())
		end)

		it("takes the finder as an object as well as a late-bound function", function()
			local w = world({ direct = true })
			w.ac:find_projector()
			w.ac:ackn("10.0.2.162", MAC2)
			w.clock.advance(actions.FIND_MS)
			assert.same({ "Find: 1 answer" }, w.texts())
		end)

		it("hands nothing to the finder while no search of its own is open", function()
			local w = world()
			w.ac:ackn("10.0.2.162", MAC2)
			assert.same({}, w.calls)
			w.ac:find_projector()
			w.clock.advance(actions.FIND_MS)
			w.ac:ackn("10.0.2.162", MAC2)
			assert.same({ "finder:window click classify" }, w.calls)
		end)

		it("a finder that calls done twice, or after the cap, still ends the action once", function()
			local w = world()
			w.ac:find_projector()
			w.ac:ackn("10.0.2.162", MAC2)
			w.clock.advance(actions.FIND_MS)
			assert.equal(1, #w.records)
			w.finder.done({ { address = "10.0.2.163", mac = MAC3, class = "eligible" } }, { sent = true, more = 0 })
			w.clock.advance(actions.FIND_MAX_MS)
			assert.equal(1, #w.records)
			assert.equal(1, #w.found_calls)
			assert.equal(0, w.clock.pending())
		end)

		it("a texts.found that raises skips the row, still writes the one record, and logs it", function()
			local w = world({ texts_found_raises = true })
			w.ac:find_projector()
			w.ac:ackn("10.0.2.162", MAC2)
			w.clock.advance(actions.FIND_MS)
			assert.is_nil(w.rows["Found Projectors"])
			assert.equal(1, #w.records)
			assert.equal("landed", w.records[1].result)
			assert.equal(1, w.records[1].detail.count)
			assert.equal(1, #w.errors)
			assert.truthy(w.errors[1]:find("texts.found", 1, true))
		end)

		it("keeps no handle of a timer that fired or was cancelled", function()
			local w = world({ use = { ok = true, address = "10.0.2.161" } })
			local function held()
				local n = 0
				for _ in pairs(w.ac.timers) do n = n + 1 end
				return n
			end
			w.ac:find_projector()
			assert.equal(1, held(), "the cap of the search")
			w.clock.advance(actions.FIND_MS)
			assert.equal(0, held(), "it ended, so the cap was cancelled and forgotten")
			w.ac:use_this_address()
			assert.equal(1, held())
			w.clock.advance(1500)
			assert.equal(0, held())
			w.ac:test_connection()
			w.clock.advance(1000)
			assert.equal(0, held())
			for _ = 1, 20 do
				w.ac:find_projector()
				w.clock.advance(actions.FIND_MS)
			end
			assert.equal(0, held(), "twenty clicks later nothing has piled up")
			assert.equal(0, w.clock.pending())
		end)

		describe("a click that arrives while another owner's search window is open (v1 section 4.23: it joins)", function()
			-- the wake, outage, mismatch and start searches of the address module classify nothing: the click gets
			-- that window's list, answers without a class, and no offer
			local heard = { { address = "10.0.2.160", mac = MAC1 }, { address = "10.0.2.162", mac = MAC2 } }

			it("asks the finder to classify what the other window left, so the offer is set", function()
				local w = world({ join = { ms = 2000, heard = heard } })
				w.ac:find_projector()
				w.clock.advance(2000)
				assert.same({ "finder:window click classify", "finder:evaluate" }, w.calls)
				assert.same({}, w.records, "the click's reads are still running")
				w.clock.advance(200)
				assert.same({ cmd = "action", what = "Find Projector", result = "landed",
					detail = { count = 2, window_ms = 5000, more = 0, pending = 0 } }, core(w.records[1]))
				assert.equal("10.0.2.160 (this) · 10.0.2.162 (free)", w.rows["Found Projectors"])
				local items = w.found_calls[#w.found_calls].items
				assert.same({ { "10.0.2.160", MAC1, "this" }, { "10.0.2.162", MAC2, "eligible" } },
					{ { items[1].address, items[1].mac, items[1].class }, { items[2].address, items[2].mac, items[2].class } })
				assert.same({ "Find: 2 answers" }, w.texts())
				assert.equal("10.0.2.162", w.finder:offer().address, "the offer Use This Address takes")
				-- ... which the next click takes
				w.ac:use_this_address()
				w.clock.advance(1500)
				assert.same({ "landed", { address = "10.0.2.162", was = "10.0.2.160" } },
					{ w.records[2].result, w.records[2].detail })
				assert.equal(0, w.clock.pending())
			end)

			it("hands the finder no answer after that window's end, and refuses a second click meanwhile", function()
				local w = world({ join = { ms = 2000, heard = heard }, evaluate_ms = 20000 })
				w.ac:find_projector()
				w.ac:ackn("10.0.2.163", MAC3) -- inside the window: collected
				w.clock.advance(2000)
				w.ac:ackn("10.0.2.164", "00:00:5e:00:53:04") -- the window is over, the click's 5 s are not
				assert.same({ "finder:window click classify", "finder:heard 10.0.2.163", "finder:evaluate" }, w.calls)
				w.ac:find_projector()
				assert.same({ cmd = "action", what = "Find Projector", result = "refused", reason = "searching" },
					core(w.records[1]))
				w.clock.advance(20000)
				assert.equal(2, #w.records)
				assert.equal(3, w.records[2].detail.count)
			end)

			it("does not ask when the other window classified (a ladder window) or heard nothing", function()
				local w = world({ join = { ms = 2000, classified = true,
					heard = { { address = "10.0.2.160", mac = MAC1, class = "this" },
						{ address = "10.0.2.162", mac = MAC2, class = "eligible" } } } })
				w.ac:find_projector()
				w.clock.advance(2000)
				assert.same({ "finder:window click classify" }, w.calls)
				assert.equal(2, w.records[1].detail.count)
				w = world({ join = { ms = 2000, heard = {} } })
				w.ac:find_projector()
				w.clock.advance(2000)
				assert.same({ "finder:window click classify" }, w.calls)
				assert.equal("No answers in 5 s", w.rows["Found Projectors"])
			end)

			it("reports by its cap with what is known when the classification never ends, once", function()
				local w = world({ join = { ms = 2000, heard = heard }, evaluate_never = true })
				w.ac:find_projector()
				w.clock.advance(actions.FIND_MAX_MS - 1)
				assert.same({}, w.records)
				w.clock.advance(1)
				assert.same({ cmd = "action", what = "Find Projector", result = "landed",
					detail = { count = 2, window_ms = 5000, more = 0, pending = 2 } }, core(w.records[1]))
				w.finder.eval_done(w.finder:list()) -- a late answer of the finder
				w.clock.advance(60000)
				assert.equal(1, #w.records)
				assert.equal(0, w.clock.pending())
			end)

			it("reports what it has when the finder cannot classify, once, and logs the failure", function()
				local w = world({ join = { ms = 2000, heard = heard }, evaluate_raises = true })
				w.ac:find_projector()
				w.clock.advance(2000)
				assert.equal(1, #w.records)
				assert.same({ count = 2, window_ms = 5000, more = 0, pending = 2 }, w.records[1].detail)
				assert.equal(1, #w.errors)
				assert.equal(0, w.clock.pending())
			end)
		end)
	end)

	describe("Find Projector with the real finder (projector/finder.lua)", function()
		-- the finder as driver.lua builds it, over the clock of the world, a listener that sends every search and a
		-- transport that answers the three standard reads of every host as an LTV-3500Pro: what no double can show,
		-- that the two files agree about the window, the classes and the offer
		local finder = require("projector.finder")
		local config = require("projector.config")
		local pjlink = require("projector.pjlink")
		local LINE = {}
		for name, key in pairs({ CLSS_Q = "clss", SVER_Q = "sver", INF2_Q = "model" }) do LINE[pjlink.line(name)] = key end
		local CMD = { clss = "CLSS", sver = "SVER", model = "INF2" }
		local VALUE = { clss = "CLASS2", sver = "V1.00.1A.20250506", model = "LTV-3500Pro" }

		-- opts.no_mac: no MAC is in use yet (the device has never found its projector), so the finder calls a
		-- reachable LTV-3500 Pro `eligible`; else MAC1 is in use and any other unit is `another unit`
		local function real_world(opts)
			opts = opts or {}
			local w = world(opts)
			local quiet = setmetatable({}, { __index = function() return function() end end })
			w.searches = {}
			w.finder = finder.new({
				log = quiet, now = w.clock.now, timer = w.clock.timer, config = setmetatable({}, { __index = config }),
				listener = { search = function(_, owner) w.searches[#w.searches + 1] = owner return true end },
				transport = { pjlink_at = function(_, host, line, _, done)
					local key = assert(LINE[line], "a line that is not one of the three standard queries")
					w.clock.timer(1, function()
						done({ outcome = "replied", server = "pjlink", host = host, written = true,
							reply = { class = "2", cmd = CMD[key], value = VALUE[key] } })
					end)
				end },
				anchor = function() return "10.0.2.10" end,
				mac = function() return not opts.no_mac and MAC1 or nil end,
				bound = function() return w.host end,
			})
			return w
		end
		-- beta 4 (H4): one answer shows the short MAC when the whole one does not fit; the items carry the whole MAC
		-- and the class
		local ELIGIBLE = "10.0.2.162 …:53:02 LTV-3500Pro"
		local function eligible_item(w)
			local items = w.found_calls[#w.found_calls].items
			assert.equal(1, #items)
			assert.same({ "10.0.2.162", MAC2, "eligible" }, { items[1].address, items[1].mac, items[1].class })
		end

		it("a click's own search: answers fed by ackn, classified, listed, the offer set, never written", function()
			local w = real_world()
			w.ac:find_projector()
			w.ac:ackn("10.0.2.162", MAC2)
			w.ac:ackn("10.0.2.160", MAC1)
			w.clock.advance(actions.FIND_MS + 100)
			assert.same({ "click" }, w.searches)
			assert.same({ cmd = "action", what = "Find Projector", result = "landed",
				detail = { count = 2, window_ms = 5000, more = 0, pending = 0 } }, core(w.records[1]))
			-- beta 4 (H4): over 40 characters the row names the first and counts the rest; the items below carry both
			assert.equal("10.0.2.160 (this) +1 more", w.rows["Found Projectors"])
			local items = w.found_calls[#w.found_calls].items
			assert.same({ { "10.0.2.160", MAC1, "this" }, { "10.0.2.162", MAC2, "other_unit" } },
				{ { items[1].address, items[1].mac, items[1].class }, { items[2].address, items[2].mac, items[2].class } })
			assert.same({ "10.0.2.162", "other_unit" }, { w.finder:offer().address, w.finder:offer().class })
			assert.equal("10.0.2.160", w.host)
			assert.equal(0, w.clock.pending())
		end)

		it("a click that joins another owner's window still classifies, lists and sets the offer", function()
			local w = real_world({ no_mac = true })
			-- the address module's wake search: it classifies nothing
			assert.is_true(w.finder:window(function() end, { owner = "wake", classify = false }))
			w.finder:heard({ cmd = "ACKN", mac = MAC2, ip = "10.0.2.162" })
			w.clock.advance(1000)
			w.ac:find_projector()
			assert.same({ "wake" }, w.searches, "the click joined: it sent no search of its own")
			w.clock.advance(actions.FIND_MS - 1000 + 100)
			assert.equal(1, #w.records)
			assert.same({ cmd = "action", what = "Find Projector", result = "landed",
				detail = { count = 1, window_ms = 5000, more = 0, pending = 0 } }, core(w.records[1]))
			assert.equal(ELIGIBLE, w.rows["Found Projectors"])
			eligible_item(w)
			assert.equal("10.0.2.162", w.finder:offer().address, "so that Use This Address has something to take")
			w.ac:use_this_address()
			w.clock.advance(1500)
			assert.same({ "landed", { address = "10.0.2.162", was = "10.0.2.160" } },
				{ w.records[2].result, w.records[2].detail })
			assert.equal(0, w.clock.pending())
		end)

		it("a click that joins a window that classifies needs nothing more", function()
			local w = real_world({ no_mac = true })
			assert.is_true(w.finder:window(function() end, { owner = "ladder", classify = true }))
			w.finder:heard({ cmd = "ACKN", mac = MAC2, ip = "10.0.2.162" })
			w.clock.advance(1000)
			w.ac:find_projector()
			w.clock.advance(actions.FIND_MS - 1000 + 100)
			assert.same({ "ladder" }, w.searches)
			assert.equal("landed", w.records[1].result)
			assert.same({ 1, 0 }, { w.records[1].detail.count, w.records[1].detail.pending })
			assert.equal(ELIGIBLE, w.rows["Found Projectors"])
			eligible_item(w)
			assert.equal("10.0.2.162", w.finder:offer().address)
		end)
	end)

	describe("Use This Address", function()
		-- the record without when, who sent it and how long it took
		local function one(w)
			assert.equal(1, #w.records, "exactly one record per click")
			return core(w.records[1])
		end

		it("lands: now the offered address, was the old one; one counted action record", function()
			local w = world({ use = { ok = true, address = "10.0.2.161" } })
			w.ac:use_this_address()
			assert.same({}, w.records, "reads and the write take time: nothing is claimed before the module says so")
			w.clock.advance(1500)
			assert.same({ cmd = "action", what = "Use This Address", result = "landed",
				detail = { address = "10.0.2.161", was = "10.0.2.160" } }, one(w))
			assert.equal("action", w.records[1].from, "an action's record, not an address record (v1 section 10.6)")
			assert.equal(1500, w.records[1].ms)
			assert.same({ "address:use_this" }, w.calls, "nothing else: no hint, no surface:address_outcome")
			assert.same({}, w.jobs)
			assert.equal(0, w.clock.pending())
		end)

		it("fills the detail from the bound address when the module gives none", function()
			local w = world({ use = { ok = true, address = "10.0.2.161", detail = false } })
			w.ac:use_this_address()
			w.clock.advance(1500)
			assert.same({ address = "10.0.2.161", was = "10.0.2.160" }, one(w).detail)
		end)

		it("a click into an empty binding has no old address to name", function()
			local w = world({ address = false,
				use = { ok = true, address = "10.0.2.161", detail = { address = "10.0.2.161" } } })
			w.ac:use_this_address()
			w.clock.advance(1500)
			assert.same({ address = "10.0.2.161", was = nil }, one(w).detail)
		end)

		it("is refused, at once, with each reason the address module gives, never reworded", function()
			local rule = { "nothing_to_use", "offer_stale", "other_mac", "claimed", "address_switched_off" }
			for _, key in ipairs(rule) do
				local w = world({ use = { refuse = key } })
				w.ac:use_this_address()
				assert.same({ cmd = "action", what = "Use This Address", result = "refused", reason = key }, one(w), key)
				assert.same({ "address:use_this" }, w.calls)
				assert.equal(0, w.clock.pending(), "no timer is left behind")
			end
			local w = world({ use = { refuse = "write_refused" } })
			w.ac:use_this_address()
			assert.same({ cmd = "action", what = "Use This Address", result = "failed", reason = "write_refused" }, one(w))
		end)

		it("is refused, after its reads, with the same reasons and the detail the module names", function()
			for _, key in ipairs({ "nothing_to_use", "offer_stale", "other_mac", "claimed", "address_switched_off" }) do
				local w = world({ use = { reason = key, detail = { device = 1204 }, ms = 3000 } })
				w.ac:use_this_address()
				w.clock.advance(3000)
				assert.same({ cmd = "action", what = "Use This Address", result = "refused", reason = key,
					detail = { device = 1204 } }, one(w), key)
			end
			local w = world({ use = { reason = "write_refused", ms = 2000 } })
			w.ac:use_this_address()
			w.clock.advance(2000)
			assert.same({ cmd = "action", what = "Use This Address", result = "failed", reason = "write_refused" }, one(w))
			w = world({ use = { reason = nil, ms = 2000 } }) -- a module that gave no reason at all
			w.ac:use_this_address()
			w.clock.advance(2000)
			assert.same({ cmd = "action", what = "Use This Address", result = "failed", reason = "write_refused" }, one(w))
		end)

		it("a second click while the first is under way is refused; each click has its own record", function()
			local w = world({ use = { ok = true, address = "10.0.2.161", ms = 4000 } })
			w.ac:use_this_address()
			w.clock.advance(1000)
			w.ac:use_this_address()
			assert.same({ cmd = "action", what = "Use This Address", result = "refused", reason = "in_flight" },
				core(w.records[1]))
			assert.same({ "address:use_this" }, w.calls, "the module was asked once")
			w.clock.advance(3000)
			assert.equal(2, #w.records)
			assert.equal("landed", w.records[2].result)
			w.ac:use_this_address() -- free again
			assert.same({ "address:use_this", "address:use_this" }, w.calls)
		end)

		it("reports by its cap when the module never answers, once, and ignores a late answer", function()
			local w = world({ use = { never = true } })
			w.ac:use_this_address()
			w.clock.advance(actions.USE_MAX_MS - 1)
			assert.same({}, w.records)
			w.clock.advance(1)
			-- its own reason, not the network layer's no_result
			assert.same({ cmd = "action", what = "Use This Address", result = "failed", reason = "use_no_result" }, one(w))
			w.use_done(true, nil, { address = "10.0.2.161", was = "10.0.2.160" })
			w.clock.advance(60000)
			assert.equal(1, #w.records)
		end)

		it("its cap is longer than the longest the address module can take (v1 section 1.2)", function()
			-- the sibling round (WHO_WAIT_MS + 1 s), the reads (VERIFY_MS), the write's wait for a quiet point
			-- (QUIET_MAX_MS) and its read-back (WRITE_READBACK_MS), with the config's defaults
			local worst = (3000 + 1000) + 120000 + 10000 + 2000
			assert.equal(worst + 5000, actions.USE_MAX_MS)
			local w = world({ use = { ok = true, address = "10.0.2.161", ms = worst } })
			w.ac:use_this_address()
			w.clock.advance(worst)
			assert.same({ cmd = "action", what = "Use This Address", result = "landed",
				detail = { address = "10.0.2.161", was = "10.0.2.160" } }, one(w), "the write that lands late is reported")
			w.clock.advance(actions.USE_MAX_MS)
			assert.equal(1, #w.records)
		end)

		it("its cap follows the config's windows when it is given one", function()
			local w = world({ use = { never = true }, config = { VERIFY_MS = 20000, WHO_WAIT_MS = 1000,
				QUIET_MAX_MS = 4000, WRITE_READBACK_MS = 1000 } })
			w.ac:use_this_address()
			-- (1000 + 1000) + 20000 + 4000 + 1000 + a 5 s margin
			w.clock.advance(32000 - 1)
			assert.same({}, w.records)
			w.clock.advance(1)
			assert.equal("use_no_result", one(w).reason)
		end)

		it("its cap's Last Action text is the row's own, not the network layer's", function()
			if type(texts.REASONS.use_no_result) ~= "string" then
				return pending("projector/texts_reasons.lua has no phrase for use_no_result yet (agent P10)")
			end
			assert.not_equal(texts.REASONS.no_result, texts.REASONS.use_no_result)
			local w = world({ use = { never = true } })
			w.ac:use_this_address()
			w.clock.advance(actions.USE_MAX_MS)
			assert.same({ "Use Address: " .. texts.REASONS.use_no_result }, w.texts())
		end)

		it("a module that calls done twice, or after an immediate answer, still ends the click once", function()
			local w = world({ use = { ok = true, address = "10.0.2.161" } })
			w.ac:use_this_address()
			w.clock.advance(1500)
			w.use_done(false, "other_mac")
			w.use_done(true, nil, { address = "10.0.2.199", was = "10.0.2.161" })
			assert.equal("landed", one(w).result)
			assert.equal("10.0.2.161", w.records[1].detail.address)
			w = world({ use = { ok = true, address = "10.0.2.161", sync = true } })
			w.ac:use_this_address()
			w.use_done(false, "claimed", { device = 1204 })
			assert.equal(1, #w.records)
			assert.equal("landed", w.records[1].result)
		end)

		it("a refusal that is not a key (a table, a number, an empty string) is the driver's error or the write's", function()
			-- at once: the module answered nothing usable
			for _, junk in ipairs({ {}, 42, "" }) do
				local w = world({ use = { refuse = junk } })
				w.ac:use_this_address()
				assert.same({ cmd = "action", what = "Use This Address", result = "failed", reason = "error" }, one(w))
			end
			-- after its reads: not ok, and no reason it can name: the write was refused
			for _, junk in ipairs({ {}, 42, "" }) do
				local w = world({ use = { reason = junk, ms = 1000 } })
				w.ac:use_this_address()
				w.clock.advance(1000)
				assert.same({ cmd = "action", what = "Use This Address", result = "failed", reason = "write_refused" },
					one(w))
			end
			local w = world({ use = { bare_false = true } }) -- a module that says no and gives no reason
			w.ac:use_this_address()
			assert.same({ cmd = "action", what = "Use This Address", result = "failed", reason = "error" }, one(w))
		end)

		describe("a claimed address names the device that holds it (v1 section 10.6)", function()
			local offer = { address = "10.0.2.162", mac = MAC2, class = "claimed", claimed_by = 1204, at = 0 }

			it("from the finder's offer when the module refuses at once with no detail", function()
				local w = world({ offer = offer, use = { refuse = "claimed" } })
				w.ac:use_this_address()
				assert.same({ cmd = "action", what = "Use This Address", result = "refused", reason = "claimed",
					detail = { device = 1204 } }, one(w))
				assert.same({ "Use Address: device 1204 has it" }, w.texts())
				assert.equal(0, w.clock.pending())
			end)

			it("from the finder's offer when the module refuses after its reads with no detail", function()
				local w = world({ offer = offer, use = { reason = "claimed", ms = 3000 } })
				w.ac:use_this_address()
				w.clock.advance(3000)
				assert.same({ device = 1204 }, one(w).detail)
			end)

			it("the module's own detail wins, and its other fields are kept", function()
				local w = world({ offer = offer,
					use = { reason = "claimed", detail = { device = 1301, room = "Den" }, ms = 3000 } })
				w.ac:use_this_address()
				w.clock.advance(3000)
				assert.same({ device = 1301, room = "Den" }, one(w).detail)
				w = world({ offer = offer, use = { reason = "claimed", detail = { room = "Den" }, ms = 3000 } })
				w.ac:use_this_address()
				w.clock.advance(3000)
				assert.same({ device = 1204, room = "Den" }, one(w).detail)
			end)

			it("says the generic words when no device is known, and adds nothing to another reason", function()
				local w = world({ use = { refuse = "claimed" } })
				w.ac:use_this_address()
				assert.same({ cmd = "action", what = "Use This Address", result = "refused", reason = "claimed" }, one(w))
				w = world({ offer = offer, use = { refuse = "other_mac" } })
				w.ac:use_this_address()
				assert.same({ cmd = "action", what = "Use This Address", result = "refused", reason = "other_mac" }, one(w))
				w = world({ no_finder = true, use = { refuse = "claimed" } })
				w.ac:use_this_address()
				assert.same({ cmd = "action", what = "Use This Address", result = "refused", reason = "claimed" }, one(w))
			end)
		end)

		it("one record when the module answers inside the call", function()
			local w = world({ use = { ok = true, address = "10.0.2.161", sync = true } })
			w.ac:use_this_address()
			assert.equal("landed", one(w).result)
			assert.equal(0, w.clock.pending())
			w.clock.advance(actions.USE_MAX_MS)
			assert.equal(1, #w.records)
		end)

		it("ends failed, once, when the address module is not built, raises or answers nothing usable", function()
			local w = world({ no_address_object = true })
			w.ac:use_this_address()
			assert.same({ cmd = "action", what = "Use This Address", result = "failed", reason = "error" }, one(w))
			assert.equal(1, #w.errors)
			w = world({ use_raises = true })
			w.ac:use_this_address()
			assert.same({ cmd = "action", what = "Use This Address", result = "failed", reason = "error" }, one(w))
			assert.equal(0, w.clock.pending())
			w = world({ use = { returns_nil = true } })
			w.ac:use_this_address()
			assert.same({ cmd = "action", what = "Use This Address", result = "failed", reason = "error" }, one(w))
			w.ac:use_this_address() -- the failed click left nothing running
			assert.equal(2, #w.records)
		end)

		it("takes the address module as an object as well as a late-bound function", function()
			local w = world({ direct = true, use = { ok = true, address = "10.0.2.161" } })
			w.ac:use_this_address()
			w.clock.advance(1500)
			assert.equal("landed", one(w).result)
		end)

		it("is registered with its sort order, and an ExecuteCommand LUA_ACTION runs it", function()
			package.loaded["common.dispatch"] = nil
			local dispatch = require("common.dispatch")
			local w = world({ use = { refuse = "nothing_to_use" } })
			w.ac:register(dispatch)
			assert.is_function(dispatch.actions.UseThisAddress)
			dispatch.execute_command("LUA_ACTION", { ACTION = "UseThisAddress" })
			assert.same({ "address:use_this" }, w.calls)
			assert.equal("nothing_to_use", one(w).reason)
			package.loaded["common.dispatch"] = nil
		end)

		it("its Last Action texts are the contract's (v1 section 10.6)", function()
			local probe = texts.last_action({ cmd = "action", what = "Use This Address", result = "landed",
				detail = { address = "10.0.2.161", was = "10.0.2.160" }, at = 0 })
			if not probe:find("Use Address: 10.0.2.161", 1, true) then
				return pending("projector/texts.lua does not word Use This Address yet (agent P10, texts_address.lua)")
			end
			local cases = {
				{ { ok = true, address = "10.0.2.161" }, "Use Address: 10.0.2.161" },
				{ { refuse = "nothing_to_use" }, "Use Address: run Find Projector" },
				{ { refuse = "other_mac" }, "Use Address: other unit: type IP" },
				{ { reason = "claimed", detail = { device = 1204 } }, "Use Address: device 1204 has it" },
				{ { refuse = "offer_stale" }, "Use Address: stale: Find again" },
				{ { refuse = "write_refused" }, "Use Address: address not set" },
			}
			for _, case in ipairs(cases) do
				local w = world({ use = case[1] })
				w.ac:use_this_address()
				w.clock.advance(1500)
				assert.same({ case[2] }, w.texts(), case[2])
				if case[1].ok then
					-- beta 4 (H4): the address it replaced left the line; the record keeps it
					assert.same({ address = "10.0.2.161", was = "10.0.2.160" }, w.records[1].detail)
				end
			end
		end)
	end)

	describe("Use This Projector and Use Previous Projector", function()
		-- G3: the way back (Use Previous Projector) is the manual's; the line names the MAC it replaced
		it("Use This Projector learns the projector at the address and names the one it replaced", function()
			local w = world()
			w.ac:use_this()
			assert.same({ "Use Projector: …:53:01 to …:53:02" }, w.texts())
			assert.same({ "identity:accept_current", "address:proven", "power:hint identity" }, w.calls)
			assert.same({}, w.jobs)
		end)

		it("Use This Projector tells the address module the projector is relied on, after its one record", function()
			local order = {}
			local w = world()
			w.address_object.proven = function() order[#order + 1] = "proven after " .. #w.records .. " record(s)" end
			w.ac:use_this()
			assert.same({ "proven after 1 record(s)" }, order)
			-- the same projector answering is the dealer's acceptance too
			w = world({ candidate = MAC1 })
			w.ac:use_this()
			assert.same({ "Use Projector: still …:53:01" }, w.texts())
			assert.same({ "identity:accept_current", "address:proven", "power:hint identity" }, w.calls)
		end)

		it("only a landed Use This Projector tells it: not a refusal, not Use Previous Projector", function()
			local w = world({ accept_fails = true })
			w.ac:use_this()
			w.ac:use_previous()
			assert.same({ "identity:accept_current", "identity:use_previous", "power:hint identity" }, w.calls)
		end)

		it("Use This Projector lands without an address module, or when it raises", function()
			local w = world({ no_address_object = true })
			w.ac:use_this()
			assert.same({ "Use Projector: …:53:01 to …:53:02" }, w.texts())
			assert.same({ "identity:accept_current", "power:hint identity" }, w.calls)
			assert.same({}, w.errors, "a module that is not built is no error")
			w = world()
			w.address_object.proven = function() error("boom") end
			w.ac:use_this()
			assert.equal(1, #w.records)
			assert.same({ "identity:accept_current", "power:hint identity" }, w.calls)
			assert.equal(1, #w.errors)
		end)

		it("Use This Projector refused with identity's reason, and no hint", function()
			local w = world({ accept_fails = true })
			w.ac:use_this()
			assert.same({ "Use Projector: nothing answers" }, w.texts())
			assert.same({ "identity:accept_current" }, w.calls)
		end)

		it("Use Previous Projector puts the previous MAC back", function()
			local w = world({ mac = MAC2 })
			w.ac:use_previous()
			assert.same({ "Use Previous: …:53:02 to …:53:01" }, w.texts())
			w = world({ no_previous = true })
			w.ac:use_previous()
			assert.same({ "Use Previous: no previous one" }, w.texts())
		end)

		it("a refusal's text comes from a reason key, never from identity's wording", function()
			local w = world({ accept_fails = true })
			w.identity.info = function() return { family = "other" } end
			w.ac:use_this()
			assert.same({ "Use Projector: other AWOL line" }, w.texts())
		end)
	end)

	describe("programming commands", function()
		it("Picture Blank: On, Off and Toggle reach picture:blank, which reports once", function()
			local w = world()
			w.ac:picture_blank({ State = "On" })
			w.ac:picture_blank({ state = "off" })
			w.ac:picture_blank({ State = "Toggle" })
			assert.same({ "picture:blank On programming", "picture:blank Off programming", "picture:blank Toggle programming" },
				w.calls)
			assert.equal(3, #w.records)
		end)

		it("Picture Blank refuses a state outside its LIST, once", function()
			local w = world()
			w.ac:picture_blank({ State = "Maybe" })
			w.ac:picture_blank({})
			assert.same({}, w.calls)
			assert.same({ "Blank Ma…: not On, Off, Toggle", "Blank ?: not On, Off, Toggle" },
				w.texts())
		end)

		it("Send Key: every item of its LIST reaches keys:press, which reports once", function()
			local w = world()
			for _, item in ipairs(actions.COMMANDS[2].items) do
				w.ac:send_key({ Key = item })
			end
			assert.same({ "keys:press up programming", "keys:press down programming", "keys:press left programming",
				"keys:press right programming", "keys:press ok programming", "keys:press back programming",
				"keys:press menu programming", "keys:press settings programming", "keys:press home programming" }, w.calls)
			assert.equal(9, #w.records)
		end)

		it("Send Key refuses a key outside its LIST, once", function()
			local w = world()
			w.ac:send_key({ Key = "Mute" })
			assert.same({}, w.calls)
			assert.same({ "Key Mute: not a projector key" }, w.texts())
			assert.equal("programming", w.records[1].from)
		end)

		it("a module that raises ends the command failed, once", function()
			local w = world()
			w.keys.press = function() error("boom") end
			w.ac:send_key({ Key = "OK" })
			assert.same({ "Key OK: driver error (log)" }, w.texts())
		end)
	end)

	it("stop cancels the timers: no outcome after it, whatever the finder and the address module answer later",
		function()
			local w = world({ use = { never = true }, finder_never = true })
			w.ac:test_connection()
			w.ac:find_projector()
			w.ac:use_this_address()
			w.ac:stop()
			w.clock.advance(actions.FIND_MAX_MS + actions.USE_MAX_MS)
			assert.same({}, w.records)
			w.finder.done({}, { sent = true, more = 0 })
			w.use_done(true, nil, { address = "10.0.2.161", was = "10.0.2.160" })
			w.ac:ackn("10.0.2.160", MAC1)
			assert.same({}, w.records)
			assert.same({ "finder:window click classify", "address:use_this" }, w.calls)
		end)
end)

-- #55 (docs/projector-driver-design.md §11, G1): on the house, build 50 held the projector's only PJLink session from
-- a power-on until its Lua was torn down, and blamed "another system". The PJLink server is one thread that greets a
-- connection and then waits for its line with no timeout; an end of file before a line sends it back to accept()
-- (FW 08 R2.1; the fakes' PJ3 and PJ4). So the session stays held only while a connection the thread has greeted is
-- still open on the controller's side and sends nothing.
--
-- What this spec finds. The whole driver (src/awol_ltv3500/driver.lua and every module, in the fake runtime) against
-- the Lua fake projector closes every PJLink client it opens, within one exchange, through the house's sequence and
-- its variants below (and through 1200 random sequences of the same commands, faults, updates in place and address
-- clears, a scratch run while #55 was investigated, not kept): with the controller's Close as the SDK describes it,
-- nothing leaks. The house's every symptom comes back only when the controller does not release a socket that the
-- driver closed from a deadline while it had read nothing: common/tcp_tx.lua's greeting deadline (on_connect arms
-- it; finish "busy", stop_conn, then close_now's client:Close(false), from a timer, a ReadUntil pending). tcp_tx then
-- forgets the client, so neither the transport nor the teardown's tcp_tx.invalidate ever closes it again, and only
-- the destruction of the Lua state frees the socket. Any greeting later than GREETING_MS arms that trap: a boot whose
-- PJLink port listens before it serves, or a thread kept busy past 3 s by the line before.
--
-- That Close is not measured. The SDK has Close end an established connection and cancel a pending connect
-- [API 14_lua_tcp_client/_2-Close.md], and keeps a client alive from a Read to its OnRead or OnError
-- [_1-Overview.md]; the cancelled connect is HOUSE (the Hue project's sweep on OS 3.4.2); K14 (a Close made
-- with a read pending, the FIN timed by the VM) has not run, and as v1-design.md plans it, it times a Close made
-- inside OnRead, not the one that matters here (from a timer, a ReadUntil pending, on an established connection that
-- has read nothing). The second part of this spec therefore runs the driver with that Close modelled (hold_closes
-- below, [assumed]) and asks what G1 and G2 ask: whatever the controller's Close does, no connection of the driver's
-- holds the projector's thread longer than one exchange. Those cases fail on build 50 by design (G1) and pass once
-- the driver no longer depends on such a Close to end a connection.
--
-- What this spec does not do. The house's sequence and its variants (the first part's first three cases) pass on
-- build 50 too (run 2026-12-05 against build 50's src): they do not reproduce #55, and no path of build 50 that leaks
-- under the Close the SDK describes has been found. The first part's last case fails on build 50 only because it asks
-- for G1's harmless read, not because the thread stays held. Only the second and third parts fail on build 50 for a
-- held thread, and only under an [assumed] Close; so does the e2e check of
-- tests/e2e/projector_e2e.lua, which injects the same Close. If Director's Close does release such a socket, build
-- 50's leak went through a path nobody has named, and these cases stay green while it is still there. Until a K14
-- variant of the shape above has run on the controller, the cause in #55 is [assumed], and #55 stays open for it. That
-- variant is in the net probe (tools/probes/README.md, K14 steps 7 to 9: a Close(false) and a Close(true) from a timer
-- at 3 s on a connection the VM listener leaves silent; the listener records the FIN, then whether its late greeting
-- draws a reset or an ACK); it has not run.
--
-- The fix (projector/transport.lua, amended 2026-12-05): the transport gives up on a greeting itself, GREETING_MS
-- after OnConnect, and, before anything can close that socket, writes one harmless read on it (`%1CLSS ?`), so the
-- projector's thread ends it itself whenever it reaches it; the connection drains until its greeting, the next
-- exchange or G2's hard cap. A greeting that ends the exchange with the caller's line unsent (a password asked for
-- and none set, an unconfirmed address, a greeting that is not PJLink's, an address the binding has left) gets the
-- same line. Every Close of a PJLink client goes through one watch in the transport, which lines an established
-- connection that carries nothing and closes one that carries a line with flush; the hard cap is the transport's, and
-- lines a drain whose harmless write raised before it closes it. G2's list keeps what is left: a cancelled connect
-- Director did not confirm, a connection whose harmless write raised at every try; the check before a busy, refused
-- or "another system" verdict closes those again, with one warn, before trying once more. The third part widens the
-- assumed fault to every Close of an established PJLink connection (hold_all_closes) and runs the two paths the
-- review of beta 3 named beyond the give-up: a projector with a password and the property empty, and an address
-- cleared while a greeting is awaited; both fail without the harmless read at the greeting. A path that never closes
-- a client at all is beyond all of this.
--
-- The faults are modelled as the SDK has the client (the second review of beta 3): a Write is under way until the
-- Lua turn that made it ends (it completes later, with OnWrite: API 14_lua_tcp_client/_1-Overview.md), a Close(false)
-- in that turn drops it (flush, _2-Close.md), and nothing written on a client after its Close goes anywhere (_2-Close:
-- once Close is called no more data can be written), a second Close included (fake_c4's switches
-- c4.tcp_queue_writes and c4.tcp_close_keeps). So G2 recovers here only what it can recover on a controller: nothing
-- it writes after a Close counts. The last part shows the model itself.
--
-- The fourth part is the review of beta 3's: Director may serve a timer late [API 34_timer/_1-SetTimer.md]. A
-- give-up counted from the start of the exchange then fired before tcp_tx had reported a connect that failed, and a
-- projector in standby (PJLink silent) read as busy: power evidence "up", the proxy told ON and OFF again every two
-- minutes, and "held by another client". The give-up now counts from OnConnect.
--
-- Tracking: fake.tcp_clients (tests/helpers/fake_c4.lua) and the fake projector's pjlink_thread(). Fake time only;
-- placeholders only (projector 10.0.2.160, controller 10.0.2.10).

local fake = require("helpers.fake_c4")
local fake_projector = require("helpers.fake_projector")
local log = require("common.log")
local config = require("projector.config")

local DRIVER = "awol_ltv3500"
local HOST, CONTROLLER, MAC = "10.0.2.160", "10.0.2.10", "00:00:5e:00:53:01"
local PROXY, NET, PJLINK = 5001, 6001, 4352
local HDMI2 = 1001
-- The longest one PJLink exchange of the driver's may take: its connect, its greeting and its reply deadlines.
local EXCHANGE_MS = config.CONNECT_MS + config.GREETING_MS + config.REPLY_MS
-- G2's hard cap on one PJLink connection of the driver's (projector/transport.lua: PJLINK_CAP_MS, 15 s without it).
local CAP_MS = math.max(config.PJLINK_CAP_MS or 15000, EXCHANGE_MS + 1000)
local HARMLESS = "%1CLSS ?\r"

-- The controller's Close as #55 suspects it, [assumed] (see the header): the Close of an established PJLink
-- connection that has read nothing, made outside that client's own callbacks (a deadline's timer, its ReadUntil
-- pending), leaves the socket open: the projector sees no FIN, Lua hears nothing more of the client, and nothing more
-- is written on it. Writes wait for the end of their turn, and a Close(false) drops what is still queued, every Close
-- alike (API 14_lua_tcp_client/_2-Close.md). Every other Close is fake_c4's.
local function hold_closes(c4)
	c4.tcp_queue_writes = true
	c4.tcp_close_keeps = function(client)
		return client.port == PJLINK and client.reads == 0 and not client.in_callback
	end
end

-- A stronger controller fault, [assumed] like hold_closes and wider: every Close of an established PJLink connection,
-- wherever it is made, leaves the socket open, Lua hears nothing more of the client, and nothing more is written on
-- it. Only the projector's own close ends such a socket; so no connection of the driver's may be closed with nothing
-- on it.
local function hold_all_closes(c4)
	c4.tcp_queue_writes = true
	c4.tcp_close_keeps = function(client) return client.port == PJLINK end
end

local World = {}
World.__index = World

-- Director serving every timer of the driver's `late` ms late, or at the next multiple of `tick` ms, or both
-- [API 34_timer/_1-SetTimer.md: Director may be busy before it serves a timer]. The fake runtime's own events
-- (the network's) keep their times.
local function late_timers(c4, late, tick)
	local set = c4.SetTimer
	c4.SetTimer = function(me, ms, cb, repeating)
		local delay = ms
		if tick then delay = math.ceil((c4.now_ms + ms) / tick) * tick - c4.now_ms end
		return set(me, delay + (late or 0), cb, repeating)
	end
end

-- A device of this driver at the house's placeholder address, its MAC in the ARP table, the fake projector attached.
-- opts.start ("on"), opts.profile, opts.set (the fake's settings), opts.close ("documented", the default, "held":
-- hold_closes, or "all": hold_all_closes), opts.dit, opts.late and opts.tick (late_timers).
local function world(opts)
	opts = opts or {}
	log.sink = function() end
	local w = setmetatable({ opts = opts, held_ms = 0, open_ms = 0 }, World)
	local set = { ["settings.notify_ip"] = CONTROLLER }
	for k, v in pairs(opts.set or {}) do set[k] = v end
	w.pj = fake_projector.new({ profile = opts.profile, set = set, start = opts.start or "on", host = HOST,
		controller = CONTROLLER })
	w.env, w.c4 = fake.load_driver(DRIVER, {})
	w.c4.network[NET] = { address = HOST, ports = {} }
	w.c4.device_macs[NET] = MAC
	w.pj:attach(fake, w.c4)
	w:begin(opts.dit or "DIT_ADDING")
	return w
end

function World:begin(dit)
	if self.opts.close == "held" then hold_closes(self.c4) end
	if self.opts.close == "all" then hold_all_closes(self.c4) end
	if self.opts.late or self.opts.tick then late_timers(self.c4, self.opts.late, self.opts.tick) end
	fake.as(self.env, self.env.OnDriverInit, dit)
	fake.as(self.env, self.env.OnDriverLateInit, dit)
	self.c4.advance(0)
end

-- An update in place (Composer's Add or Update Driver): the runtime ends, Director closes what it left open, and the
-- same device starts again with DIT_UPDATING.
function World:update()
	self.env, self.c4 = fake.restart(self.env, { how = "update", gap_ms = 5000, init = false })
	self:begin("DIT_UPDATING")
end

-- How long the projector's PJLink thread has served one connection of the driver's (a holder fault's is no
-- driver's), and how long the oldest PJLink client the driver still has open has been open; the worst of each so far.
function World:note()
	local now = self.c4.now_ms
	local th = self.pj:pjlink_thread()
	if th and th.id and th.since then self.held_ms = math.max(self.held_ms, now - th.since) end
	for _, c in ipairs(fake.tcp_clients({ port = PJLINK, open = true })) do
		self.open_ms = math.max(self.open_ms, now - (c.connect_at or c.created_at))
	end
end

function World:run(ms)
	local left = ms
	while left > 0 do
		local step = math.min(250, left)
		self.c4.advance(step)
		left = left - step
		self:note()
	end
end

function World:proxy(cmd, params)
	return fake.as(self.env, self.env.ReceivedFromProxy, PROXY, cmd, params or {})
end

function World:row(name)
	return tostring(self.env.Properties[name])
end

-- No connection of the driver's held the projector's PJLink thread longer than one exchange (held_max: another
-- bound); the driver closed every PJLink client it opened, or the projector ended it, within G2's hard cap (a Close
-- the controller kept, [assumed], counts as made: the socket's end is then the projector's); none is open now.
function World:check(what, held_max)
	held_max = held_max or EXCHANGE_MS
	local list, late = {}, {}
	for _, c in ipairs(fake.tcp_clients({ port = PJLINK })) do
		local from = c.connect_at or c.created_at
		if c.open then
			list[#list + 1] = string.format("%s %s since %d ms (closed at %s)", tostring(c.id), c.state,
				self.c4.now_ms - from, tostring(c.closed_at))
		end
		local ended = math.min(c.closed_at or math.huge, c.ended_at or math.huge, c.torn_down_at or math.huge)
		if from and ended - from > CAP_MS + 1000 then
			late[#late + 1] = string.format("%s: %s ms", tostring(c.id), tostring(ended - from))
		end
	end
	assert.is_true(self.held_ms <= held_max, string.format("%s: the projector's PJLink thread served one connection of "
		.. "the driver's for %d ms (%d ms at most)", what, self.held_ms, held_max))
	assert.same({}, late, what .. ": PJLink clients past the hard cap")
	assert.same({}, list, what .. ": PJLink clients still open")
end

-- The house on 2026-12-04 (#55): the projector on, build 50 updated in place, Room Off about two minutes later, Room
-- On six minutes after that (the proxy's ON, then SET_INPUT HDMI 2: a wake, PJLink at 42 s), then 15 minutes of
-- polls. opts.fault(w) runs just before the ON, opts.after_on(w) just after it; opts.input_first sends SET_INPUT
-- before ON; opts.composer sends Composer's GET_DEFAULT_INPUT and SET_DEFAULT_INPUT (binding 0) at the load.
local function house(w, opts)
	opts = opts or {}
	w:run(60000)
	w:update()
	if opts.composer then
		w:proxy("GET_DEFAULT_INPUT")
		w:proxy("SET_DEFAULT_INPUT", { BINDING_ID = 0 })
	end
	w:run(120000)
	w:proxy("OFF")
	w:run(360000)
	if opts.fault then opts.fault(w) end
	if opts.input_first then w:proxy("SET_INPUT", { INPUT = HDMI2 }) end
	w:proxy("ON")
	if not opts.input_first then w:proxy("SET_INPUT", { INPUT = HDMI2 }) end
	if opts.after_on then opts.after_on(w) end
	w:run(15 * 60000)
end

-- Another client holds the PJLink thread for `s` seconds from now, once the device is On (the fake's holder, one
-- round): the next poll's connection waits behind it in the backlog. Returns the fake projector's last log seq.
local function held_for(w, s)
	w:run(20000)
	assert.equal("On", w:row("Power State"))
	local seq = w.pj:log({ n = 1 })[1].seq
	w.pj:fault("holder", { server = "pjlink", count = 1, params = { hold_s = s } })
	return seq
end

-- One greeting `ms` late on the next PJLink connection, once the device is On: the poll POLL_ON_MS later meets it.
-- Returns the fake projector's last log seq before the fault.
local function late_greeting(w, ms)
	w:run(20000)
	assert.equal("On", w:row("Power State"))
	local seq = w.pj:count({}) > 0 and w.pj:log({ n = 1 })[1].seq or 0
	w.pj:fault("greeting_delay", { server = "pjlink", count = 1, params = { ms = ms } })
	w:run(config.POLL_ON_MS + EXCHANGE_MS)
	return seq
end

describe("#55: the projector's one PJLink session after the driver's own exchanges (G1)", function()
	after_each(function()
		log.set_debug(false)
		fake.set_net_transport(nil)
	end)

	describe("the whole driver against the fakes, the controller's Close as the SDK describes it", function()
		it("the house's sequence leaves no PJLink client open and never holds the thread past one exchange", function()
			local w = world()
			house(w)
			w:check("the house")
			assert.equal("On, HDMI 2", w:row("Status"))
		end)

		it("so do its variants: SET_INPUT first, Composer's page at the load, OnPIP and the address cleared", function()
			local w = world()
			house(w, { input_first = true, composer = true, after_on = function(x)
				x:run(45000)
				fake.as(x.env, x.env.OnSystemEvent, "")
				x:run(13 * 60000)
				fake.identify_network(x.env, NET, nil)
				x:run(60000)
				fake.identify_network(x.env, NET, HOST)
			end })
			w:check("the variants")
		end)

		it("so do an OFF during the wake and an OFF at the projector's first answers, each followed by an ON", function()
			for _, at in ipairs({ 20000, 43000, 46000 }) do
				local w = world()
				house(w, { after_on = function(x)
					x:run(at)
					x:proxy("OFF")
					x:run(240000)
					x:proxy("ON")
					x:proxy("SET_INPUT", { INPUT = HDMI2 })
				end })
				w:check("an OFF " .. at .. " ms after the ON")
			end
		end)

		it("a greeting later than GREETING_MS ends the exchange busy; its connection carries the harmless read, which "
			.. "the projector answers and closes, freeing the thread at once (G1; FW 08 R2.1)", function()
			local w = world()
			local seq = late_greeting(w, config.GREETING_MS + 500)
			-- no client was closed un-greeted with nothing written: the one given up wrote the harmless read, once
			local unlined, lined = 0, 0
			for _, c in ipairs(fake.tcp_clients({ port = PJLINK })) do
				if c.closed_at and c.reads == 0 and c.writes == 0 and c.close_state == "connected" then
					unlined = unlined + 1
				end
				if c.writes == 1 and c.closes <= 1 and c.close_from == "read" then lined = lined + 1 end
			end
			assert.equal(0, unlined, "a connection closed before its greeting with nothing on it")
			assert.is_true(lined >= 1, "an exchange gave up on its greeting and lined its connection")
			local clss = 0
			for _, e in ipairs(w.pj:log({ kind = "rx", server = "pjlink" })) do
				if e.seq > seq and tostring(e.bytes):find("%1CLSS ?", 1, true) then clss = clss + 1 end
			end
			assert.equal(1, clss, "the projector read the harmless line once")
			w:check("a late greeting")
		end)
	end)

	describe("with the controller's Close #55 suspects (an established, un-greeted connection closed by a deadline "
		.. "stays open; assumed, K14)", function()
		it("one greeting later than GREETING_MS leaves no connection of the driver's holding the thread", function()
			local w = world({ close = "held" })
			late_greeting(w, config.GREETING_MS + 500)
			w:run(2 * 60000)
			w:check("a late greeting")
		end)

		it("the house: a power-on whose PJLink port listens 8 s before it serves leaves PJLink answering", function()
			local w = world({ close = "held", profile = "k01_late" })
			house(w, { fault = function(x)
				x.pj:fault("boot_silent", { server = "pjlink", params = { s = 8 } })
			end })
			assert.is_nil(w:row("Status"):find("PJLink busy", 1, true), w:row("Status"))
			assert.is_nil(w:row("Attention"):find("held by another system", 1, true), w:row("Attention"))
			w:check("the house")
		end)

		it("a connection that waits past the hard cap behind another client carries the harmless read: the thread is "
			.. "never held by it (G1, G2)", function()
			local w = world({ close = "held" })
			-- the next poll comes within POLL_ON_MS and waits from then to the holder's end, longer than the cap
			local seq = held_for(w, config.POLL_ON_MS / 1000 + CAP_MS / 1000 + 5)
			w:run(4 * 60000)
			local clss = 0
			for _, e in ipairs(w.pj:log({ kind = "rx", server = "pjlink" })) do
				if e.seq > seq and e.bytes == HARMLESS:gsub("\r", "\\r") then clss = clss + 1 end
			end
			assert.is_true(clss >= 1, "the connections given up behind the holder carried their line")
			assert.is_nil(w:row("Status"):find("PJLink busy", 1, true), w:row("Status"))
			w:check("a greeting after the cap")
		end)

		it("G2: a connection whose harmless write raised is lined again before anything closes it (the hard cap, with "
			.. "flush), so the thread is freed, PJLink answers again and nothing blames a connection of the driver's",
			function()
			local w = world({ close = "held" })
			-- the first harmless read each client writes outside its callbacks (the give-up's, from a timer) raises; the
			-- next one works. A line written inside OnRead (a caller's CLSS ? read has the same bytes) never raises.
			local create = w.c4.CreateTCPClient
			w.c4.CreateTCPClient = function(me)
				local client = create(me)
				local write, failed = client.Write, false
				client.Write = function(self, data)
					if data == HARMLESS and not failed and not self.in_callback then
						failed = true
						error("Write failed (spec)")
					end
					return write(self, data)
				end
				return client
			end
			local warned, raised = 0, 0
			log.sink = function(line)
				if line:find("of the driver's own may still", 1, true) then warned = warned + 1 end
				if line:find("the harmless read could not be written", 1, true) then raised = raised + 1 end
			end
			held_for(w, config.POLL_ON_MS / 1000 + CAP_MS / 1000 + 5)
			w:run(4 * 60000)
			assert.is_true(raised >= 1, "a give-up's harmless write raised")
			assert.equal(0, warned, "nothing for G2's list: every connection was lined before its Close")
			-- no socket the controller kept was left with nothing on it, and no Close dropped a line
			local kept = 0
			for _, c in ipairs(fake.tcp_clients({ port = PJLINK })) do
				if c.kept then
					kept = kept + 1
					assert.is_true(c.sent > 0, tostring(c.id) .. " was kept with nothing on it")
				end
				assert.equal(0, c.dropped, tostring(c.id) .. ": a write dropped by its Close")
			end
			assert.is_true(kept >= 1, "the controller kept the connections given up behind the holder")
			assert.is_nil(w:row("Status"):find("PJLink busy", 1, true), w:row("Status"))
			w:check("a connection whose harmless write raised")
		end)
	end)

	describe("with a controller that keeps every PJLink socket the driver closes (wider still; assumed)", function()
		it("a projector with a password and an empty PJLink Password: auth_required, and the connection carries the "
			.. "harmless read, so the projector refuses and closes it (G2)", function()
			local w = world({ close = "all", set = { ["settings.password"] = "TEST-PASSWORD-NOT-REAL" } })
			w:run(3 * 60000)
			local status = w:row("Status") .. " " .. w:row("Attention")
			assert.truthy(status:lower():find("password", 1, true), status)
			w:check("a password asked for")
		end)

		it("an address cleared while an exchange waits for its greeting: nothing of the caller's goes to the address it "
			.. "left (AF8), the connection carries the harmless read, which the projector answers and closes, and PJLink "
			.. "answers again once the address is back, with no G2 warn", function()
			local w = world({ close = "all" })
			w:run(20000)
			assert.equal("On", w:row("Power State"))
			local warned = 0
			log.sink = function(line)
				if line:find("of the driver's own may still", 1, true) then warned = warned + 1 end
			end
			w.pj:fault("greeting_delay", { server = "pjlink", count = 1, params = { ms = config.GREETING_MS - 1000 } })
			local waiting = false
			for _ = 1, (config.POLL_ON_MS + 5000) / 50 do
				w.c4.advance(50)
				local th = w.pj:pjlink_thread()
				if th and th.id and th.state == "greeting" then
					waiting = true
					break
				end
			end
			assert.is_true(waiting, "an exchange of the driver's waits for its delayed greeting")
			local seq = w.pj:log({ n = 1 })[1].seq
			fake.identify_network(w.env, NET, nil)
			w:run(config.GREETING_MS)
			local rx = {}
			for _, e in ipairs(w.pj:log({ kind = "rx", server = "pjlink" })) do
				if e.seq > seq then rx[#rx + 1] = e.bytes end
			end
			assert.same({ (HARMLESS:gsub("\r", "\\r")) }, rx, "the harmless read alone reached the address left")
			assert.is_nil(w.pj:pjlink_thread(), "the projector answered it and freed its thread")
			assert.same({}, fake.tcp_clients({ port = PJLINK, open = true }), "nothing of the driver's open")
			fake.identify_network(w.env, NET, HOST)
			w:run(2 * config.POLL_ON_MS + EXCHANGE_MS)
			assert.equal(0, warned, "nothing for G2's list")
			assert.is_nil(w:row("Status"):find("PJLink busy", 1, true), w:row("Status"))
			assert.same({}, fake.tcp_clients({ port = PJLINK, open = true }), "nothing of the driver's open")
			assert.is_nil(w.pj:pjlink_thread(), "the projector's PJLink thread is free")
			w:check("an address cleared and restored")
		end)
	end)

	describe("with Director serving timers late (the review of beta 3; API 34_timer/_1-SetTimer.md)", function()
		for _, t in ipairs({ { late = 2 }, { tick = 10 }, { late = 10 } }) do
			local label = t.tick and ("on a " .. t.tick .. " ms tick") or (t.late .. " ms late")
			it("a projector in standby stays Off, timers " .. label .. ": its silent PJLink is never taken for a busy one, "
				.. "the proxy never hears ON, nothing blames another client", function()
				local w = world({ late = t.late, tick = t.tick })
				w:run(60000)
				w:proxy("OFF")
				w:run(30000)
				assert.equal("Off", w:row("Power State"))
				local from, seen = #w.c4.calls, { Off = true }
				for _ = 1, 330000 / 250 do
					w:run(250)
					seen[w:row("Power State")] = true
				end
				assert.same({ Off = true }, seen, "Power State while the projector sat in standby")
				for i = from + 1, #w.c4.calls do
					local c = w.c4.calls[i]
					if c.name == "SendToProxy" then
						assert.is_true(c.args[2] ~= "ON", "the proxy was told ON")
					end
					if c.name == "SetVariable" and c.args[1] == "IS_ON" then
						assert.is_true(tostring(c.args[2]) ~= "1" and c.args[2] ~= true, "IS_ON went on")
					end
				end
				assert.is_nil(w:row("Attention"):find("another", 1, true), w:row("Attention"))
				assert.is_nil(w:row("Status"):find("busy", 1, true), w:row("Status"))
				w:check("standby")
			end)
		end

		it("the house's ON and HDMI 2 from standby still land, timers 2 ms late", function()
			local w = world({ late = 2 })
			w:run(60000)
			w:proxy("OFF")
			w:run(6 * 60000)
			w:proxy("ON")
			w:proxy("SET_INPUT", { INPUT = HDMI2 })
			w:run(3 * 60000)
			assert.equal("On", w:row("Power State"))
			assert.equal("On, HDMI 2", w:row("Status"))
			w:check("an ON from standby")
		end)
	end)
	-- §12 H1 (#55, beta 3 on the house): build 57 warned "1 connection(s) of the driver's own may still have been open"
	-- every 120 s while the projector sat in standby, each "from 120 s ago", and a wake 35 s after an Off showed "PJLink
	-- held by another client" for 36 s. The first comes back on build 57 only when the OnError that confirms a connect
	-- cancelled at its deadline comes late or never (fake_c4's c4.tcp_cancel_error_ms; the house's OS 3.4.3, [inferred]);
	-- the second with a PJLink port that listens before it serves (the fake's boot_silent, [assumed]).
	describe("with the cancel of a pending connect confirmed late or never (§12 H1; OS 3.4.3, inferred)", function()
		local function capture()
			local lines = {}
			log.set_debug(true)
			log.sink = function(line) lines[#lines + 1] = line end
			return lines
		end

		local function count(lines, text, level)
			local n = 0
			for _, line in ipairs(lines) do
				if line:find(text, 1, true) and (level == nil or line:find("[" .. level .. "]", 1, true)) then n = n + 1 end
			end
			return n
		end

		for _, late in ipairs({ 127000, "never" }) do
			it("20 min of standby, the cancel's OnError " .. (late == "never" and "never coming" or "127 s late")
				.. ": no G2 warn, nothing blamed, every client closed", function()
				local w = world()
				w.c4.tcp_cancel_error_ms = late
				w:run(60000)
				w:proxy("OFF")
				w:run(30000)
				local lines = capture()
				w:run(20 * 60000)
				assert.equal(0, count(lines, "of the driver's own may still", "WARN"))
				assert.equal(0, count(lines, "held by another client"))
				assert.equal("Off", w:row("Power State"))
				assert.is_nil(w:row("Attention"):find("another", 1, true), w:row("Attention"))
				assert.is_nil(w:row("Status"):find("busy", 1, true), w:row("Status"))
				w:check("standby")
			end)
		end

		it("a wake 35 s after an Off whose PJLink port listens 10 s before it serves still lands HDMI 2, with at most one "
			.. "rest in a run of busies (the rows raise the held Attention from the second) and no G2 warn", function()
			local w = world()
			w.c4.tcp_cancel_error_ms = 127000
			w:run(60000)
			w:proxy("OFF")
			w:run(35000)
			local lines = capture()
			w.pj:fault("boot_silent", { server = "pjlink", params = { s = 10, ["then"] = "serve" } })
			w:proxy("ON")
			w:proxy("SET_INPUT", { INPUT = HDMI2 })
			w:run(180000)
			-- rests in a row: one more at each rest, back to 0 at an answer (health.lua's rests, H1 B)
			local run, worst = 0, 0
			for _, line in ipairs(lines) do
				if line:find("transport: PJLink resting", 1, true) then run = run + 1 end
				if line:find("transport: PJLink ok", 1, true) then run = 0 end
				worst = math.max(worst, run)
			end
			assert.is_true(worst <= 1, worst .. " rests in a run")
			assert.equal("On", w:row("Power State"))
			assert.equal("On, HDMI 2", w:row("Status"))
			assert.equal(0, count(lines, "of the driver's own may still", "WARN"))
			w:check("the wake")
		end)
	end)

	-- The model the second and third parts run on (fake_c4's c4.tcp_queue_writes and c4.tcp_close_keeps), against the
	-- Lua fake projector with no driver: a Write is under way until its turn ends, so a Close(false) in that turn drops
	-- it, a Close(true) sends it first [API 14_lua_tcp_client/_2-Close.md: flush; _1-Overview.md: a Write completes
	-- with OnWrite]; and once a client is closed nothing written on it goes anywhere (_2-Close.md).
	describe("the controller's Close as these cases model it", function()
		-- a client of a bare runtime connected to the fake projector's PJLink port, once it has been greeted
		local function greeted(close)
			log.sink = function() end
			local c4 = fake.install_c4()
			local pj = fake_projector.new({ start = "on", host = HOST, controller = CONTROLLER })
			pj:attach(fake, c4)
			if close == "held" then hold_closes(c4) else hold_all_closes(c4) end
			local client, greeting = c4:CreateTCPClient(), nil
			client:OnConnect(function(cl) cl:ReadUntil("\r") end)
			client:OnRead(function(_, data) greeting = data end)
			client:Connect(HOST, PJLINK)
			c4.advance(100)
			assert.truthy(tostring(greeting):find("^PJLINK 0"), tostring(greeting))
			return c4, pj, client
		end

		local function lines_read(pj)
			local out = {}
			for _, e in ipairs(pj:log({ kind = "rx", server = "pjlink" })) do out[#out + 1] = e.bytes end
			return out
		end

		it("Close(false) drops a write still queued: the projector reads nothing, and a socket the controller keeps "
			.. "holds its thread", function()
			local c4, pj, client = greeted("all")
			c4:SetTimer(1, function()
				client:Write(HARMLESS)
				client:Close(false)
			end)
			c4.advance(1000)
			assert.same({}, lines_read(pj))
			local c = fake.tcp_clients({ port = PJLINK })[1]
			assert.equal(1, c.dropped)
			assert.equal(0, c.sent)
			assert.is_true(c.kept and c.open)
			assert.truthy(pj:pjlink_thread(), "the thread waits for a line that never comes")
		end)

		it("Close(true) sends it first: the projector reads the line, answers and closes, and its thread is free",
			function()
			local c4, pj, client = greeted("all")
			c4:SetTimer(1, function()
				client:Write(HARMLESS)
				client:Close(true)
			end)
			c4.advance(1000)
			assert.same({ (HARMLESS:gsub("\r", "\\r")) }, lines_read(pj))
			local c = fake.tcp_clients({ port = PJLINK })[1]
			assert.equal(1, c.sent)
			assert.equal(0, c.dropped)
			assert.is_false(c.open, "the projector closed it")
			assert.is_nil(pj:pjlink_thread())
		end)

		it("a write made in an earlier turn has gone: a later Close(false) loses nothing", function()
			local c4, pj, client = greeted("all")
			client:Write(HARMLESS)
			c4.advance(1)
			client:Close(false)
			c4.advance(1000)
			assert.same({ (HARMLESS:gsub("\r", "\\r")) }, lines_read(pj))
			assert.equal(0, fake.tcp_clients({ port = PJLINK })[1].dropped)
		end)

		it("nothing written after a Close goes anywhere, a second Close included", function()
			local c4, pj, client = greeted("all")
			client:Close(true)
			client:Write(HARMLESS)
			client:Close(true)
			c4.advance(1000)
			assert.same({}, lines_read(pj))
			local c = fake.tcp_clients({ port = PJLINK })[1]
			assert.equal(1, c.dropped)
			assert.equal(2, c.closes)
			assert.is_true(c.open, "still held: only the projector's close or a teardown ends it")
		end)
	end)
end)

-- #110 (the house, 2026-12-12): with the projector off, the driver leaked one socket per timed-out connect, to PJLink
-- and to port 4660 alike, until Director's 4096 descriptors were gone and every network driver on the controller
-- failed. The model, [inferred] from the house's /proc: a Close does not stop a pending connect (fake_c4's
-- c4.tcp_ignore_cancel), the kernel gives up on the SYN after 127 s (c4.tcp_syn_timeout_ms) and Director reports it,
-- and a client the driver lets go without a Close at or after Director's end keeps its descriptor (fake.tcp_clients'
-- `leaked`).
describe("#110: no socket left behind with the projector off (OS 3.4.3's ignored cancel)", function()
	local function leaks(w, settle_ms)
		local out, open = {}, 0
		for _, c in ipairs(fake.tcp_clients()) do
			if c.leaked then
				out[#out + 1] = string.format("%s :%d %s (closed %s, ended %s)", tostring(c.id), c.port, c.state,
					tostring(c.last_close_at), tostring(c.ended_at))
			end
			-- a socket still open is one whose connect may still be under way, never older than the kernel's give-up
			if c.open then
				open = open + 1
				local age = w.c4.now_ms - (c.connect_at or c.created_at)
				if age > settle_ms then out[#out + 1] = string.format("%s :%d open for %d ms", tostring(c.id), c.port, age) end
			end
		end
		return out, open
	end

	for _, ports in ipairs({ "silent", "refused" }) do
		it("30 min in standby (ports " .. ports .. "): every client closed at or after its end, none open past 127 s",
			function()
			local w = world({ set = { ["switches.standby.ports"] = ports } })
			w.c4.tcp_ignore_cancel = true
			w.c4.tcp_syn_timeout_ms = 127000
			w:run(60000)
			w:proxy("OFF")
			w:run(30 * 60000)
			if ports == "silent" then assert.equal("Off", w:row("Power State")) end   -- the house's standby
			local bad, open = leaks(w, 127000 + 1000)
			assert.same({}, bad)
			assert.is_true(open <= 8, open .. " sockets open at once")
			assert.is_true(#fake.tcp_clients() > 20, "the standby polls connected")
			assert.is_true((w.c4.gc_collects or 0) > 10, "the clients let go were collected")
		end)
	end

	it("a wake while timed-out connects are still pending: they complete, are closed at once, and the wake lands",
		function()
		local w = world()
		w.c4.tcp_ignore_cancel = true
		w.c4.tcp_syn_timeout_ms = 127000
		w:run(60000)
		w:proxy("OFF")
		w:run(10 * 60000)
		w:proxy("ON")
		w:proxy("SET_INPUT", { INPUT = HDMI2 })
		w:run(3 * 60000)
		assert.equal("On", w:row("Power State"))
		assert.equal("On, HDMI 2", w:row("Status"))
		local bad = leaks(w, 127000 + 1000)
		assert.same({}, bad)
	end)
end)

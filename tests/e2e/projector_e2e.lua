-- The driver's own flows end to end (docs/v1-design.md §11.2, §11.3): the
-- real driver (src/awol_ltv3500/driver.lua in the fake runtime,
-- tests/helpers/fake_c4.lua) against the Python fake projector's real
-- loopback sockets, through the socket bridge (tests/helpers/real_net.lua,
-- docs/fake-projector-design.md §7.6). The same core cases as
-- tests/spec/complaint_spec.lua: a start that only reads, an input, a key, a
-- laser blank, an off, a wake with its input read back, and a round of the
-- held PJLink thread. Amended 2026-12-03 (docs/v1-design.md §12.2, row P18): a wake
-- with a late TV app and lost sets that lands by repeats (PTA4), and, over real
-- TCP and UDP through the same bridge, the driver's own finder, address module and
-- follower (not the stand-ins of bridge_selftest.lua, which stays the bridge's
-- proof) doing an adoption (a broadcast search, the three reads, the write of the
-- Network page) and a follow after the fake's `address` event (its %2LKUP from the
-- new address, the reads, the write, the ARP confirmation). The address flags
-- (ADDRESS_ADOPT, ADDRESS_FOLLOW, MEASURED_OS) are switched on in the worlds that
-- test them; every other world runs on the fake runtime's controller version
-- (3.4.2), which no list names. Amended 2026-12-05 (#55, G1): a greeting later than
-- GREETING_MS, with the controller's Close that #55 suspects ([assumed]), must
-- leave PJLink answering (the last check). Amended 2026-12-06 (#77,
-- docs/follow-enable-design.md §2.4 G-1 and §8 row P3): beta 6 ships the address
-- flags on (§4.2 row 1); the armed worlds still set them, as row 1, on a version
-- of four numbers, and FW2's follow must come from the boot's %2LKUP or the wake's
-- first search, not its 100 s one. Run by tools/e2e_projector.sh (never by busted or CI):
-- loopback only, fake time at the fake's --time-scale.
--
-- Settings, read by tools/e2e_projector.sh (see its header): the fake is one
-- ltv3500pro at 10.0.2.160, the address the script routes to it; the moved
-- address 10.0.2.161 is routed by the checks that need it.
-- e2e:fake --pj ltv3500pro,id=pj1,host=10.0.2.160,pjlink=0,k01=0,udp=0,wol=0
-- e2e:routes 10.0.2.160=pj1
--
-- Environment (set by tools/e2e_projector.sh):
--   E2E_STATE_DIR   the running fake's state directory (its server.json)
--   E2E_TRACE       non-empty: print every bridge call
--
-- Output: PASS, FAIL or SKIP and the check's name per check, then
-- "e2e: N passed, N failed, N skipped". Every check is skipped, with the
-- reason, until the driver is integrated (driver.lua wired to the modules,
-- driver.xml's frame of §3). Exit 1 when a check failed.

package.path = "tests/?.lua;src/?.lua;src/awol_ltv3500/?.lua;" .. package.path

local fake = require("helpers.fake_c4")
local real_net = require("helpers.real_net")
local log = require("common.log")
local config = require("projector.config")

local DRIVER = "awol_ltv3500"
local HOST = "10.0.2.160"         -- the placeholder projector (docs/scaffold-design.md)
local MOVED = "10.0.2.161"        -- where the fake moves to
local PROXY, NET = 5001, 6001
local STATE_DIR = os.getenv("E2E_STATE_DIR") or "build/fakepj"
local HHMM = "^%d%d:%d%d "
local EPOCH0 = os.time({ year = 2026, month = 12, day = 3, hour = 20, min = 0, sec = 0 })
local ON_WINDOW = config.WAKE_WINDOW_MS + config.BOOT_SETTLE_MS + config.INPUT_WINDOW_MS + 30000
local OFF_WINDOW = config.FRESH_READ_MS + config.CONNECT_MS + config.GREETING_MS + config.REPLY_MS
	+ config.OFF_WINDOW_MS + 30000
local INPUT_WINDOW = config.INPUT_WINDOW_MS + 2 * (config.CONNECT_MS + config.GREETING_MS + config.REPLY_MS) + 10000
local KEY_WINDOW = config.KEY_REPLY_MS + config.CONNECT_MS + config.GREETING_MS + config.K01_REPLY_MS + 10000
local SETTLE = 10000

local trace = (os.getenv("E2E_TRACE") or "") ~= "" and function(line) print("  " .. line) end or nil
local counts = { pass = 0, fail = 0, skip = 0 }

local function read_file(path)
	local f = io.open(path, "rb")
	if not f then return nil end
	local text = f:read("*a")
	f:close()
	return text
end

-- What the driver still waits for (the gate of tests/spec/complaint_spec.lua, in short).
local function missing()
	local out = {}
	for _, name in ipairs({ "transport", "queue", "power", "wol", "inputs", "keys", "picture", "identity", "listener",
		"store", "texts", "surface", "proxy", "actions", "pjlink", "k01" }) do
		if not read_file("src/awol_ltv3500/projector/" .. name .. ".lua") then
			out[#out + 1] = "projector/" .. name .. ".lua"
		end
	end
	for _, name in ipairs({ "tcp_tx", "md5" }) do
		if not read_file("src/common/" .. name .. ".lua") then out[#out + 1] = "common/" .. name .. ".lua" end
	end
	if not (read_file("src/awol_ltv3500/driver.lua") or ""):find("projector%.%a") then
		out[#out + 1] = "driver.lua wired to the modules (§4.18)"
	end
	local xml = (read_file("src/awol_ltv3500/driver.xml") or ""):gsub("<!%-%-.-%-%->", "")
	if not (xml:find('proxybindingid="5001"', 1, true) and xml:find("<id>6001</id>", 1, true)) then
		out[#out + 1] = "driver.xml's frame of §3 (proxy 5001, connection 6001)"
	end
	return out
end
local WAITING = missing()

local function check(name, fn)
	if #WAITING > 0 then
		counts.skip = counts.skip + 1
		print("SKIP " .. name .. ": waits for " .. table.concat(WAITING, "; "))
		return
	end
	local ok, err = pcall(fn)
	if ok then
		counts.pass = counts.pass + 1
		print("PASS " .. name)
	else
		counts.fail = counts.fail + 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

local function expect(cond, ...)
	if not cond then error(table.concat({ ... }, ""), 2) end
end

local function plain(text)
	return (tostring(text):gsub("%p", "%%%0"))
end

-- A world: a fresh runtime of the driver on the fake, which is put back to its start state (on,
-- no fault) or jumped to `power` (PW12). os.time and os.date follow the runtime's clock.
local real_time, real_date = os.time, os.date
local World = {}
World.__index = World

-- opts.armed: the address feature on as beta 6 ships it (docs/follow-enable-design.md §4.2 row 1), set here rather
-- than read from config.lua, on a controller whose software K3b measured (AF24; its version in the four numbers
-- Director gives), the controller's ARP table following the bound address; opts.no_address: the device is added
-- with no address on its page (the adoption's start); opts.before(w): called once the transport is installed and
-- before the device's init (the project it starts in: a 1.0 device, say); opts.standby_at_start is not needed: power
-- does that.
local function world(power, opts)
	opts = opts or {}
	local w = setmetatable({ actions = {}, proxy = {}, writes = {}, power = {}, reads = {} }, World)
	log.sink = function() end
	w.env, w.c4 = fake.load_driver(DRIVER, {})
	local c4 = w.c4
	-- the outcome records (projector/surface.lua sf:history()): beta 4's short Last Action leaves out what the record
	-- still holds (its result, reason and detail); the driver calls surface.new at late init through this table
	local sm = package.loaded["projector.surface"]
	local surface_new = sm.new
	sm.new = function(ctx)
		local sf = surface_new(ctx)
		w.sf = sf
		return sf
	end
	-- the finder's reads at a candidate (fd:read, projector/finder.lua): when each run of the three reads began and how
	-- it ended, on the runtime's clock; the driver calls finder.new at late init through this table
	local fm = package.loaded["projector.finder"]
	local finder_new = fm.new
	fm.new = function(ctx)
		local fd = finder_new(ctx)
		local read = fd.read
		fd.read = function(me, host, ropts, done)
			local run = { host = host, at = c4.now_ms }
			w.reads[#w.reads + 1] = run
			return read(me, host, ropts, function(status, ...)
				run.status, run.ended = status, c4.now_ms
				if type(done) == "function" then return done(status, ...) end
			end)
		end
		return fd
	end
	if opts.armed then
		local frame = require("projector.config")   -- the table the driver just loaded
		frame.ADDRESS_ADOPT, frame.ADDRESS_FOLLOW, frame.MEASURED_OS = true, true, { "3.4.3" }
		c4.os_version = "3.4.3.12345"
		c4.arp_mode = "tracks"
	end
	local t0 = c4.now_ms
	rawset(os, "time", function(t)
		if t ~= nil then return real_time(t) end
		return EPOCH0 + math.floor((c4.now_ms - t0) / 1000)
	end)
	rawset(os, "date", function(fmt, t)
		return real_date(fmt or "%c", t == nil and os.time() or t)
	end)
	w.events = {}
	local fire = c4.FireEventByID
	c4.FireEventByID = function(me, id, ...)
		w.events[#w.events + 1] = tonumber(id)
		return fire(me, id, ...)
	end
	local update, send, set_binding = c4.UpdateProperty, c4.SendToProxy, c4.SetBindingAddress
	c4.SetBindingAddress = function(me, binding, address)
		w.writes[#w.writes + 1] = { binding = binding, address = address, at = c4.now_ms }
		return set_binding(me, binding, address)
	end
	c4.UpdateProperty = function(me, name, value)
		if name == "Last Action" then w.actions[#w.actions + 1] = tostring(value) end
		if name == "Power State" then w.power[#w.power + 1] = tostring(value) end
		return update(me, name, value)
	end
	c4.SendToProxy = function(me, binding, cmd, params, kind)
		if tonumber(binding) == PROXY then w.proxy[#w.proxy + 1] = { cmd = cmd, params = params or {} } end
		return send(me, binding, cmd, params, kind)
	end
	w.T = real_net.new({ state_dir = STATE_DIR, trace = trace, c4 = c4 })
	local pj = w.T:control_get("projectors").projectors[1]
	w.mac, w.pj_id = pj.mac, pj.id
	w.T:control("reset", {})
	if power and power ~= "on" then w.T:control("set", { path = "power", value = power }) end
	w.T:route(HOST, pj.id, "fake")
	w.T:install(fake)
	expect(w.T.attached, "the fake runtime did not take the transport")
	if opts.before then opts.before(w) end   -- the project as Director starts the device in it
	fake.as(w.env, w.env.OnDriverInit, "DIT_ADDING")
	fake.as(w.env, w.env.OnDriverLateInit, "DIT_ADDING")
	w.start_seq = w:mark("start")
	if opts.armed then   -- the controller's ARP table: who answers at which address
		fake.arp(HOST, w.mac)
		fake.arp(MOVED, w.mac)
	end
	if not opts.no_address then fake.identify_network(w.env, NET, HOST, w.mac) end
	return w
end

function World:close()
	self.T:uninstall(fake)
	fake.arp_flush()
	self.T:close()
	rawset(os, "time", real_time)
	rawset(os, "date", real_date)
end

function World:mark(label)
	return self.T:control("mark", { label = label }).seq
end

function World:count(filter)
	return self.T:control_get("count", filter).count
end

function World:state(path)
	return self.T:control_get("state", { path = path }).value
end

function World:send(cmd, params)
	fake.as(self.env, self.env.ReceivedFromProxy, PROXY, cmd, params or {})
end

function World:command(name, params)
	fake.as(self.env, self.env.ExecuteCommand, name, params or {})
end

function World:run(pred, max_ms)
	return self.T:run_until(pred, max_ms)
end

function World:settle(word, max_ms)
	local ok = self:run(function() return self.env.Properties["Power State"] == word end, max_ms or 120000)
	expect(ok, "Power State never read ", word, " (", tostring(self.env.Properties["Power State"]), ")")
end

-- The Last Action writes from index `from` on that report `what`.
function World:outcome(from, what, max_ms)
	local function find()
		for i = from + 1, #self.actions do
			if self.actions[i]:find(HHMM .. plain(what) .. "[: ]") then return self.actions[i] end
		end
	end
	expect(self:run(function() return find() ~= nil end, max_ms), "no outcome for ", what, "; Last Action ",
		tostring(self.env.Properties["Last Action"]))
	return find()
end

-- The latest outcome record whose Last Action text is `text`, or nil.
function World:record_of(text)
	local h = self.sf and self.sf:history() or {}
	for i = #h, 1, -1 do
		if h[i].text == text then return h[i] end
	end
	return nil
end

-- The latest address record (sf:address_history()), or nil.
function World:address_record()
	local h = self.sf and self.sf:address_history() or {}
	return h[#h]
end

-- An On landed with `name` confirmed by read-back: the line, and the record's input_result (beta 4's line no longer
-- says "confirmed"); no Power On Delay is set here, so no ", told +N s".
function World:on_landed(text, name)
	expect(text:find(HHMM .. "On: landed in %d+ s, " .. plain(name) .. "$"), "Last Action ", text)
	local rec = self:record_of(text)
	expect(rec and rec.result == "landed", "no landed record for ", text)
	expect((rec.detail or {}).input_result == "landed", name, " not confirmed by read-back: ",
		tostring((rec.detail or {}).input_result))
end

-- AC6: what the projector logged since `seq` that changes it, done for the driver.
function World:changes(seq)
	local out, holders = {}, {}
	local entries = self.T:control_get("log", { since = seq, n = 20000 }).entries
	for _, e in ipairs(entries) do
		if e.holder then holders[e.conn] = true end
	end
	for _, e in ipairs(entries) do
		local mine = not (e.holder or (e.conn and holders[e.conn]))
		local cmd = tostring(e.cmd or "")
		if mine and e.kind == "exec" and (e.channel == "pjlink" or e.channel == "k01" or e.channel == "wol") then
			out[#out + 1] = "executed " .. tostring(e.action)
		elseif mine and e.kind == "rx" and e.server == "pjlink" and not cmd:find("%?$") then
			out[#out + 1] = "PJLink line " .. tostring(e.bytes)
		elseif mine and e.kind == "rx" and e.server == "k01" then
			out[#out + 1] = "4660 chunk " .. tostring(e.bytes)
		elseif e.kind == "wol" then
			out[#out + 1] = "magic packet"
		end
	end
	return out
end

-- How many times the driver fired event `id` (§3.7's ids) from the Nth firing on.
function World:fired(id, from)
	local n = 0
	for i = (from or 0) + 1, #self.events do
		if self.events[i] == id then n = n + 1 end
	end
	return n
end

-- What Power State read from its write `from` on, each change once ("Turning Off,Off").
function World:power_trail(from)
	local out = {}
	for i = from + 1, #self.power do
		if out[#out] ~= self.power[i] then out[#out + 1] = self.power[i] end
	end
	return table.concat(out, ",")
end

function World:notified(from, cmd)
	local out = {}
	for i = from + 1, #self.proxy do
		if self.proxy[i].cmd == cmd then out[#out + 1] = self.proxy[i] end
	end
	return out
end

-- The checks ---------------------------------------------------------------------

check("a start with the projector on only reads, and tells Control4 ON and HDMI 1 (AC6, AC7)", function()
	local w = world("on")
	local ok, err = pcall(function()
		w:settle("On")
		w:run(function() return false end, 60000)
		local changes = w:changes(w.start_seq)
		expect(#changes == 0, "state-changing at start-up: ", table.concat(changes, ", "))
		expect(#w:notified(0, "ON") == 1, #w:notified(0, "ON"), " proxy ON")
		local changed = w:notified(0, "INPUT_CHANGED")
		expect(#changed == 1 and tostring(changed[1].params.INPUT) == "1000", "INPUT_CHANGED ", #changed)
	end)
	w:close()
	if not ok then error(err, 0) end
end)

check("one SET_INPUT lands with one line, read back (AC2)", function()
	local w = world("on")
	local ok, err = pcall(function()
		w:settle("On")
		local seq, from = w:mark("press"), #w.actions
		w:send("SET_INPUT", { INPUT = "1001" })
		local text = w:outcome(from, "HDMI 2", INPUT_WINDOW)
		w:run(function() return false end, SETTLE)
		expect(text:find(HHMM .. "HDMI 2: landed in [%d%.]+ s$"), "Last Action ", text)
		local lines = w:count({ kind = "rx", server = "pjlink", cmd = "INPT 32", since = seq })
			+ w:count({ kind = "rx", server = "k01", frame = "input_hdmi2", since = seq })
		expect(lines == 1, lines, " input lines")
		expect(w:state("source") == "hdmi2", "source ", tostring(w:state("source")))
		local changed = w:notified(0, "INPUT_CHANGED")
		expect(tostring(changed[#changed].params.INPUT) == "1001", "no INPUT_CHANGED 1001")
	end)
	w:close()
	if not ok then error(err, 0) end
end)

check("one key is injected once and ends accepted (AC2, AC4)", function()
	local w = world("on")
	local ok, err = pcall(function()
		w:settle("On")
		local seq, from = w:mark("press"), #w.actions
		w:send("UP")
		local text = w:outcome(from, "Key Up", KEY_WINDOW)
		w:run(function() return false end, SETTLE)
		expect(text:find(HHMM .. "Key Up: sent$"), "Last Action ", text)
		expect((w:record_of(text) or {}).result == "accepted", "the key's record is not accepted")
		local n = w:count({ kind = "exec", action = "key:up", since = seq })
		expect(n == 1, n, " injections")
	end)
	w:close()
	if not ok then error(err, 0) end
end)

check("the laser blank lands, the projector storing what was set, and lights again (V13)", function()
	local w = world("on")
	local ok, err = pcall(function()
		w:settle("On")
		local seq, from = w:mark("blank"), #w.actions
		w:command("Picture Blank", { State = "On" })
		local text = w:outcome(from, "Blank", INPUT_WINDOW)
		expect(text:find(HHMM .. "Blank On: landed, stores On$"), "Last Action ", text)
		expect(w:count({ kind = "rx", server = "pjlink", cmd = "AVMT 11", since = seq }) == 1, "AVMT 11 once")
		expect(w:state("laser") == false, "the laser is still lit")
		from = #w.actions
		w:command("Picture Blank", { State = "Off" })
		text = w:outcome(from, "Blank", INPUT_WINDOW)
		expect(text:find(HHMM .. "Blank Off: landed, stores Off$"), "Last Action ", text)
		expect(w:state("laser") == true, "the laser is still blanked")
	end)
	w:close()
	if not ok then error(err, 0) end
end)

check("one OFF sends the off once and lands on confirmed silence (AC2, AC4, AC7)", function()
	local w = world("on")
	local ok, err = pcall(function()
		w:settle("On")
		local seq, from, said = w:mark("off"), #w.actions, #w.proxy
		w:send("OFF")
		local text = w:outcome(from, "Off", OFF_WINDOW)
		w:run(function() return false end, SETTLE)
		-- the standby is followed by the OK of the projector's own power-off dialog (the settling contract of
		-- 2026-12-03, power_confirm.lua): one enter key on 4660, named in the record; the shutdown has no dialog
		local confirmed = config.OFF_CONFIRM_OK and config.POWER_OFF_PATH ~= "shutdown"
		local ok_word = confirmed and ", OK pressed" or ""
		local want_text = HHMM .. "Off: landed in %d+ s" .. ok_word .. "$"
		expect(text:find(want_text), "Last Action ", text)
		expect(((w:record_of(text) or {}).detail or {}).ok == (confirmed or nil), "the record's OK")
		local offs = w:count({ kind = "rx", server = "k01", frame = "power_off", since = seq })
			+ w:count({ kind = "rx", server = "pjlink", cmd = "POWR 0", since = seq })
		expect(offs == 1, offs, " off lines")
		local oks = w:count({ kind = "rx", server = "k01", frame = "key_enter", since = seq })
		expect(oks == (confirmed and 1 or 0), oks, " OK frames")
		expect(w:count({ kind = "rx", server = "pjlink", cmd = "RCNC 4", since = seq }) == 0, "the OK on PJLink")
		local want = config.POWER_OFF_PATH == "shutdown" and "off" or "standby"
		expect(w:state("power") == want, "power ", tostring(w:state("power")))
		expect(#w:notified(said, "OFF") == 1, "proxy OFF ", #w:notified(said, "OFF"))
	end)
	w:close()
	if not ok then error(err, 0) end
end)

check("from standby, one ON with one SET_INPUT boots the projector once and reads HDMI 1 back (AC2)", function()
	local w = world("on")   -- the MAC is learned only from an answer (EP A8): added while it was on
	local ok, err = pcall(function()
		w:settle("On")
		w.T:control("key", { key = "power" })
		w:settle("Off", 300000)
		local seq, from = w:mark("press"), #w.actions
		w:send("ON")
		w:send("SET_INPUT", { INPUT = "1000" })
		local text = w:outcome(from, "On", ON_WINDOW)
		w:run(function() return false end, SETTLE)
		w:on_landed(text, "HDMI 1")
		local boots = w:count({ kind = "exec", action = "power:resume", since = seq })
		expect(boots == 1, boots, " boots")
		expect(w:state("power") == "on", "power ", tostring(w:state("power")))
		local lines = w:count({ kind = "rx", server = "pjlink", cmd = "INPT 31", since = seq })
		expect(lines <= 1, lines, " input lines")
	end)
	w:close()
	if not ok then error(err, 0) end
end)

check("with PJLink held, an input goes through 4660 within 5 s, accepted, not confirmed (AC3)", function()
	local w = world("on")
	local ok, err = pcall(function()
		w:settle("On")
		w.T:control("fault", { kind = "holder", server = "pjlink", params = { hold_s = 30, gap_s = 0.1 } })
		w:run(function() return false end, 1000)
		local seq, from = w:mark("press"), #w.actions
		w:send("SET_INPUT", { INPUT = "1001" })
		local sent = w:run(function()
			return w:count({ kind = "rx", server = "k01", frame = "input_hdmi2", since = seq }) > 0
		end, 5000)
		expect(sent, "no 4660 input frame within 5 s")
		local text = w:outcome(from, "HDMI 2", INPUT_WINDOW)
		expect(text:find(HHMM .. "HDMI 2 sent: PJLink in use$"), "Last Action ", text)
		local rec = w:record_of(text) or {}
		expect(rec.result == "accepted" and rec.reason == "pjlink_held", "the record: ", tostring(rec.result), " ",
			tostring(rec.reason))
		expect((rec.detail or {}).not_confirmed == true, "the record does not say not confirmed")
		for _, e in ipairs(w.T:control_get("log", { kind = "rx", server = "k01", since = seq, n = 1000 }).entries) do
			expect(e.verdict ~= "unmatched", "an unmatched 4660 chunk (AC5): ", tostring(e.bytes))
		end
		w.T:control("clear", { kind = "holder" })
	end)
	w:close()
	if not ok then error(err, 0) end
end)


-- Amended 2026-12-03 (row P18) --------------------------------------------------------

check("a wake with a late TV app and lost sets lands by repeats, each after a disagreeing read (PTA4)", function()
	local w = world("on")
	local ok, err = pcall(function()
		w:settle("On")
		w.T:control("key", { key = "power" })
		w:settle("Off", 300000)
		-- the TV app is late: 25 s after the first port the driver sees, which is 4660's (the wake looks at 4660
		-- alone), accept_s 42 + k01_after_s 16 into the fake's wake
		w.T:control("set", { path = "timing.resume.picture_s", value = 58 + 25 })
		w.T:control("set", { path = "switches.input.from_android", value = "ignored" })   -- a set meets only Android
		local seq, from = w:mark("press"), #w.actions
		w:send("ON")
		w:send("SET_INPUT", { INPUT = "1001" })
		local text = w:outcome(from, "On", ON_WINDOW + 60000)
		w:run(function() return false end, SETTLE)
		w:on_landed(text, "HDMI 2")
		local sets = {}
		for _, e in ipairs(w.T:control_get("log", { kind = "rx", server = "pjlink", since = seq, n = 1000 }).entries) do
			if e.cmd == "INPT 32" then sets[#sets + 1] = e end
		end
		expect(#sets >= 2, #sets, " set(s): the lost one was never repeated")
		expect(#sets <= config.INPUT_TRIES_ON, #sets, " sets, over the cap")
		for i = 2, #sets do
			local gap = sets[i].t_ms - sets[i - 1].t_ms
			expect(gap >= config.INPUT_RETRY_GAP_MS - 50, "a repeat ", gap, " ms after the previous set")
		end
		expect(sets[#sets].t_ms - sets[1].t_ms <= config.INPUT_WINDOW_ON_MS, "a set after the window")
		local boots = w:count({ kind = "exec", action = "power:resume", since = seq })
		expect(boots == 1, boots, " boots")
		expect(w:state("source") == "hdmi2", "source ", tostring(w:state("source")))
		expect(w:fired(1) == 1, "Powered On ", w:fired(1), " times")
		expect(w:fired(5) == 0, "Power On Failed")
		expect(#w:notified(0, "ON") >= 1, "no proxy ON")
	end)
	w:close()
	if not ok then error(err, 0) end
end)

-- Beta 2, E1 (#47; docs/projector-driver-design.md §10): the house timeline of the beta 1 cutover against the Python
-- fake's settled wake (PJLink at 42 s, 4660 at 58 s). From an OFF until it lands Power State reads only Turning Off
-- and then Off: an OFF during a wake turns off the boot its Wake-on-LAN started once 4660 can take the standby,
-- with nothing "turned on outside Control4"; an OFF just after an ON landed waits for 4660 the same way.
local function off_lands_as_e1(w, seq, from, said, power_from, events_from)
	local text = w:outcome(from, "Off", ON_WINDOW)
	w:run(function() return false end, SETTLE)
	local confirmed = config.OFF_CONFIRM_OK and config.POWER_OFF_PATH ~= "shutdown"
	local ok_word = confirmed and ", OK pressed" or ""
	expect(text:find(HHMM .. "Off: landed in %d+ s" .. ok_word .. "$"), "Last Action ", text)
	local trail = w:power_trail(power_from)
	expect(trail == "Turning Off,Off", "Power State after the OFF: ", trail)
	local offs = w:count({ kind = "rx", server = "k01", frame = "power_off", since = seq })
		+ w:count({ kind = "rx", server = "pjlink", cmd = "POWR 0", since = seq })
	expect(offs == 1, offs, " off lines")
	local oks = w:count({ kind = "rx", server = "k01", frame = "key_enter", since = seq })
	expect(oks == (confirmed and 1 or 0), oks, " OK frames")
	local want = config.POWER_OFF_PATH == "shutdown" and "off" or "standby"
	expect(w:state("power") == want, "power ", tostring(w:state("power")))
	expect(#w:notified(said, "OFF") <= 1, "proxy OFF more than once")
	expect(w:fired(3, events_from) == 0, "Turned On Outside Control4 fired")
	for i = from + 1, #w.actions do   -- the set-up's remote power key is the one change outside Control4
		expect(not w.actions[i]:find("outside Control4", 1, true), "Last Action ", w.actions[i])
	end
	return text
end

check("an OFF during a wake: Turning Off and then Off, the boot turned off once 4660 opens, nothing outside Control4 "
	.. "(E1, #47)", function()
	local w = world("on")   -- the MAC is learned only from an answer (EP A8): added while it was on
	local ok, err = pcall(function()
		w:settle("On")
		w.T:control("key", { key = "power" })
		w:settle("Off", 300000)
		local seq = w:mark("press")
		w:send("ON")
		w:send("SET_INPUT", { INPUT = "1001" })
		w:run(function() return false end, 20000)   -- the Wake-on-LAN is out; the fake answers PJLink at 42 s
		expect(w:count({ kind = "wol", since = seq }) > 0, "no magic packet reached the fake")
		expect(w.env.Properties["Power State"] == "Waking", "Power State ", tostring(w.env.Properties["Power State"]))
		local said, events_from, power_from, from = #w.proxy, #w.events, #w.power, #w.actions
		w:send("OFF")
		off_lands_as_e1(w, seq, from, said, power_from, events_from)
		expect(w:count({ kind = "exec", action = "power:resume", since = seq }) == 1, "not one boot")
		expect(#w:notified(said, "ON") == 0, "the proxy was told ON")
		expect(w:fired(1, events_from) == 0 and w:fired(2, events_from) == 0, "Powered On or Off fired: it was never On")
		local timing = tostring(w.env.Properties["Power-On Timing"])
		expect(not timing:find("outside Control4", 1, true), "Power-On Timing ", timing)
	end)
	w:close()
	if not ok then error(err, 0) end
end)

check("an OFF 3 s after an ON landed: Turning Off and then Off while it waits for 4660, one standby (E1, #47)",
	function()
	local w = world("on")
	local ok, err = pcall(function()
		w:settle("On")
		w.T:control("key", { key = "power" })
		w:settle("Off", 300000)
		-- The OFF meets a 4660 that is not open yet, as in the house (on the unit 4660 opened later than 60 s in eight
		-- wakes of nine; the On lands at PJLink's answer). 4660 stays shut from the wake until the OFF has met it, then
		-- opens: a timed opening raced the runtime, which lags the fake's clock on a loaded VM (review of beta 2).
		w.T:control("set", { path = "switches.k01.enabled", value = false })
		local seq, from = w:mark("press"), #w.actions
		w:send("ON")
		w:send("SET_INPUT", { INPUT = "1001" })
		local text = w:outcome(from, "On", ON_WINDOW)
		w:on_landed(text, "HDMI 2")
		w:run(function() return false end, 3000)
		local said, events_from, power_from = #w.proxy, #w.events, #w.power
		from = #w.actions
		w:send("OFF")
		w:run(function() return false end, 6000)   -- three tries at the shut port, well inside OFF_K01_WAIT_MS
		expect(w.env.Properties["Power State"] == "Turning Off", "Power State while 4660 is shut: ",
			tostring(w.env.Properties["Power State"]))
		expect(w:count({ kind = "rx", server = "k01", since = seq }) == 0, "a frame reached the shut 4660")
		w.T:control("set", { path = "switches.k01.enabled", value = true })
		off_lands_as_e1(w, seq, from, said, power_from, events_from)
		expect(w:fired(2, events_from) == 1, "Powered Off ", w:fired(2, events_from), " times")
	end)
	w:close()
	if not ok then error(err, 0) end
end)

check("an adoption: a broadcast search, three reads and one write of the page, nothing to the projector (AFA1, AFA4)",
	function()
		local w = world("on", { armed = true, no_address = true })
		local ok, err = pcall(function()
			local seq = w:mark("added")
			local done = w:run(function() return #w.writes > 0 end, 180000)
			expect(done, "never adopted; Status ", tostring(w.env.Properties["Status"]))
			expect(#w.writes == 1 and w.writes[1].binding == NET and w.writes[1].address == HOST, "the write: ", #w.writes,
				" write(s), first ", tostring(w.writes[1] and w.writes[1].address))
			expect(w:run(function() return w.env.Properties["Power State"] == "On" end, 120000), "never On at the new address")
			w:run(function() return false end, 60000)
			expect(w.env.Properties["Projector Address"] == HOST, "row ", tostring(w.env.Properties["Projector Address"]))
			expect(tostring(w.env.Properties["Last Action"]):find("Found at " .. HOST, 1, true), "Last Action ",
				tostring(w.env.Properties["Last Action"]))
			expect(w:count({ kind = "datagram_in", bytes = "%2SRCH\\r", since = seq }) == 1, "searches: ",
				w:count({ kind = "datagram_in", bytes = "%2SRCH\\r", since = seq }))
			-- the first three lines of PJLink are the three reads of a candidate, one per connection, with no digest
			local lines = w.T:control_get("log", { kind = "rx", server = "pjlink", since = seq, n = 1000 }).entries
			local reads = { "CLSS ?", "SVER ?", "INF2 ?" }
			for i, want in ipairs(reads) do
				expect(lines[i] and lines[i].cmd == want, "read ", i, " is ", tostring(lines[i] and lines[i].cmd), ", not ", want)
				expect(not tostring(lines[i].bytes):find("<digest", 1, true), "a digest in a read at a candidate")
			end
			local changes = w:changes(seq)
			expect(#changes == 0, "an adoption changed the projector: ", table.concat(changes, ", "))
			expect(#w.c4.calls_to("NetConnect") == 0, "a NetConnect after the write (AF-D1)")
			expect(#w:notified(0, "ON") == 1, #w:notified(0, "ON"), " proxy ON")
		end)
		w:close()
		if not ok then error(err, 0) end
	end)

check("a follow after the fake's address event: its %2LKUP, three reads, the write and the ARP check (AFA2, AFA6)",
	function()
		local w = world("on", { armed = true })
		local ok, err = pcall(function()
			w:settle("On")
			w:run(function() return false end, 40000)
			local seq, said, fired = w:mark("move"), #w.proxy, #w.events
			w.T:move_projector(w.pj_id, MOVED, { down_s = 3 })
			fake.arp(HOST, nil)
			local lkup_at = w.c4.now_ms
			local done = w:run(function()
				return #w.writes > 0
					and tostring(w.env.Properties["Last Action"]):find("Followed to " .. MOVED, 1, true) ~= nil
			end, 120000)
			expect(done, "never followed; Status ", tostring(w.env.Properties["Status"]), ", Last Action ",
				tostring(w.env.Properties["Last Action"]))
			expect(#w.writes == 1 and w.writes[1].address == MOVED, "the write: ", #w.writes, " write(s)")
			expect(w.c4.now_ms - lkup_at <= 3000 + config.CONFIRM_MS + config.SETTLE_MAX_MS, "followed ", w.c4.now_ms - lkup_at,
				" ms after the move")
			expect(w.env.Properties["Projector Address"] == MOVED, "row ", tostring(w.env.Properties["Projector Address"]))
			-- beta 4's line names only the new address: the address record keeps the old one and the MAC
			local rec = w:address_record() or {}
			expect(rec.what == "followed" and rec.address == MOVED and rec.was == HOST, "the follow's record: ",
				tostring(rec.what), " ", tostring(rec.was), " to ", tostring(rec.address))
			expect(tostring(rec.mac):lower():gsub("[^%x]", ""):sub(-4) == tostring(w.mac):lower():gsub("[^%x]", ""):sub(-4),
				"the follow's record names the MAC: ", tostring(rec.mac))
			w:run(function() return false end, 30000)
			-- AFA6: no Attention, no power event, no told ON or OFF
			expect(w.env.Properties["Attention"] == "None", "Attention ", tostring(w.env.Properties["Attention"]))
			for _, id in ipairs({ 1, 2, 3, 4, 9 }) do expect(w:fired(id, fired) == 0, "event ", id, " fired") end
			expect(#w:notified(said, "ON") == 0 and #w:notified(said, "OFF") == 0, "a power notification")
			expect(w.env.Properties["Power State"] == "On", "Power State ", tostring(w.env.Properties["Power State"]))
			-- AFA4: the follow changed nothing on the projector, and a command lands at the new address
			expect(#w:changes(seq) == 0, "a follow changed the projector: ", table.concat(w:changes(seq), ", "))
			local key, keyfrom = w:mark("key"), #w.actions
			w:send("UP")
			local text = w:outcome(keyfrom, "Key Up", KEY_WINDOW)
			expect(text:find(HHMM .. "Key Up: sent$"), "Last Action ", text)
			expect(w:count({ kind = "exec", action = "key:up", since = key }) == 1, "the key was not injected once")
		end)
		w:close()
		if not ok then error(err, 0) end
	end)

-- #52 item 7 (beta 3), amended 2026-12-06 (#77, docs/follow-enable-design.md §2.4 G-1): FW2 over the real sockets.
-- Beta 5's follow came from the wake's second search, FOLLOW_WAKE_SEARCH_MS[2] (100 s on the runtime's clock), and
-- the On fails if the projector has not answered at the new address within WAKE_WINDOW_MS (120 s): measured
-- 2026-12-05, eight of these at once beside tools/check.sh, that search reached the fake 139 to 150 s after its
-- Wake-on-LAN and every run failed; alone, 99 s and a pass (#52). With G-1 the reads at the new address that the
-- boot's own %2LKUP (T1, 25.6 s into the fake's boot) or the wake's first search starts are retried at
-- VERIFY_RETRY_MS until PJLink answers (42 s), so the follow is written about 60 s after the press and the On
-- lands about 10 s later. This check fails if the follow waited for the second search: the run of reads that ended
-- in the write must have begun before that search was due. The fake's boot runs on the session's clock (real time
-- times the scale) and the runtime lags it under load (tests/helpers/real_net.lua, T:wait), so the world still
-- widens the wake window, on the runtime's clock only, by FW2_MARGIN_MS, now for that lag alone (measured
-- 2026-12-06 at scale 10 with G-1 built: the reads began at the %2LKUP 28 s after the press; alone they ended at
-- 59 s, the write 63 s, the On 74 s; beside a loop of the busted run on every core 63, 68 and 85 s): the check is
-- about the follow inside the sequence, not the window's length (tests/spec/power_spec.lua) or the 75 s bound
-- (tests/spec/complaint_spec.lua, in fake time, where the On lands at 66 s).
local FW2_MARGIN_MS = 60000

check("the wake of FW2: moved in standby, a Control4 ON wakes it at its new address and follows inside the sequence",
	function()
		local w = world("on", { armed = true })
		local frame = require("projector.config")   -- the table this world's driver loaded (the next world loads anew)
		frame.WAKE_WINDOW_MS = config.WAKE_WINDOW_MS + FW2_MARGIN_MS
		local ok, err = pcall(function()
			w:settle("On")
			w.T:control("key", { key = "power" })
			w:settle("Off", 300000)
			w:run(function() return false end, 20000)
			w.T:move_projector(w.pj_id, MOVED, {})   -- instant and silent: it moved in standby
			fake.arp(HOST, nil)
			local seq, from = w:mark("press"), #w.actions
			local pressed = w.c4.now_ms
			w:send("ON")
			w:send("SET_INPUT", { INPUT = "1001" })
			local text = w:outcome(from, "On", ON_WINDOW + FW2_MARGIN_MS)
			w:run(function() return false end, SETTLE)
			w:on_landed(text, "HDMI 2")
			expect(#w.writes == 1 and w.writes[1].address == MOVED, "the write: ", #w.writes, " write(s)")
			-- G-1: the reads that ended in the write began with the boot's %2LKUP or the wake's first search, before the
			-- second search was due, and were retried until PJLink answered
			local run
			for _, r in ipairs(w.reads) do
				if r.host == MOVED and r.status == "ok" and r.ended <= w.writes[1].at then run = r end
			end
			expect(run, "no run of reads at ", MOVED, " ended ok before the write")
			expect(run.at - pressed < config.FOLLOW_WAKE_SEARCH_MS[2], "the reads that ended in the write began ",
				run.at - pressed, " ms after the press, at or after the wake's second search")
			local boots = w:count({ kind = "exec", action = "power:resume", since = seq })
			expect(boots == 1, boots, " boots")
			expect(w:state("power") == "on" and w:state("source") == "hdmi2", "the projector is not on HDMI 2")
			expect(w:fired(5) == 0, "Power On Failed")
			expect(#w:notified(0, "ON") >= 1, "no proxy ON")
		end)
		w:close()
		if not ok then error(err, 0) end
	end)

-- 2.0 (docs/projector-driver-design.md L2, the cutover of its section 7) --------------------------------

-- C4 to C9 over the real sockets: a 1.0 device (build 40, no runtime here: fake.add_v1_device) holds UDP 4352 and
-- keeps it after its address is cleared, so the new device controls the projector by its reads alone and its
-- binds fail; once the 1.0 device is deleted, the new device holds the port within a minute (L2 (c)), and the
-- projector's own notification reaches it there: a source picked with the projector's remote shows long before
-- the next poll.
check("the cutover: a 1.0 device holds UDP 4352; deleted, the new device binds within 60 s and hears the projector",
	function()
		local old
		local w = world("on", { before = function() old = fake.add_v1_device({ address = "" }) end })
		local ok, err = pcall(function()
			-- beta 4 (H4): Control Ports ends "UDP <word>" (texts_address.udp_text); the time of the last datagram
			-- is the log's now, so the notification is shown heard by Current Input below, well inside one poll
			local function udp() return tostring(w.env.Properties["Control Ports"]):match("UDP (%a+)$") end
			local function binds()
				local n = 0
				for _, args in ipairs(w.c4.calls_to("CreateServer")) do
					if args[1] == 4352 then n = n + 1 end
				end
				return n
			end
			w:settle("On")
			expect(binds() >= 1, "the new device never tried UDP 4352")
			-- beta 2, E4 (#48.3): a failed bind is the family's while another device of it is in the project, whatever
			-- Director says of that device's address (texts_address.lua udp_text, hedged: "held (family?)")
			expect(udp() == "held", "UDP 4352 ", tostring(udp()))
			w:run(function() return false end, 3 * 60000)
			local tries = binds()
			expect(tries >= 5 and tries <= 7, tries, " binds in the first 3 min: 2 s, 10 s, 60 s, then every 60 s")
			local deleted = w.c4.now_ms
			fake.delete_device(old)                                    -- C9
			local bound = w:run(function() return udp() == "listen" end, 61000)
			expect(bound, "not listening 61 s after the 1.0 device's deletion: ", tostring(udp()))
			expect(w.c4.now_ms - deleted <= config.LISTEN_RETRY_MS, "bound ", w.c4.now_ms - deleted, " ms after")
			w:run(function() return false end, 2000)
			-- the projector's own remote picks HDMI 2: its %2INPT=32 reaches the new device, which reads at once
			local polls = w:count({ kind = "rx", server = "pjlink", cmd = "INPT ?" })
			w.T:control("key", { key = "pick_hdmi2" })
			local heard = w:run(function()
				return tostring(w.env.Properties["Current Input"]):find("^HDMI 2") ~= nil
			end, 10000)
			expect(heard, "the notification was not heard: Current Input ", tostring(w.env.Properties["Current Input"]))
			expect(w:count({ kind = "rx", server = "pjlink", cmd = "INPT ?" }) > polls, "no read after the notification")
			expect(udp() == "listen", "UDP 4352 ", tostring(udp()))
		end)
		w:close()
		if not ok then error(err, 0) end
	end)

-- Beta 3, G1 (#55; docs/projector-driver-design.md §11) -----------------------------------------------------------
-- The house's held PJLink session, over real sockets. With the controller's Close as fake_c4 has it (the SDK's,
-- API 14_lua_tcp_client/_2-Close.md) the driver frees the Python fake's one PJLink thread after a late greeting; the
-- session stays held only when the controller keeps a socket the driver closed from a deadline before it had read
-- anything (tests/spec/pjlink_leak_spec.lua's header). That Close is [assumed]: no K14 variant has timed it on the
-- controller, and under the Close the SDK describes, build 50 passes here too. This check runs the driver with the
-- assumed Close, so it fails on build 50 and passes once the driver no longer depends on such a Close to end a
-- connection: the connection it gives up at its greeting (GREETING_MS after OnConnect) carries the harmless read
-- `%1CLSS ?` (projector/transport.lua, G1), which the projector answers and closes once it greets it. It says nothing
-- of a leak by any other path.

-- The Close #55 suspects (tests/spec/pjlink_leak_spec.lua, hold_closes), with fake_c4's honest model of the client
-- (the second review of beta 3): the Close of an established TCP 4352 connection that has read nothing, made outside
-- that client's own callbacks, leaves its socket open (the bridge keeps it), Lua hears nothing more of the client and
-- nothing more is written on it; a Write waits for the end of its Lua turn, and a Close(false) drops what is still
-- queued (API 14_lua_tcp_client/_2-Close.md: flush; _1-Overview.md: a Write completes with OnWrite).
local function hold_closes(c4)
	c4.tcp_queue_writes = true
	c4.tcp_close_keeps = function(client)
		return client.port == 4352 and client.reads == 0 and not client.in_callback
	end
end

check("#55: a greeting later than GREETING_MS leaves no connection of the driver's holding PJLink (G1)", function()
	local w = world("on", { before = function(x) hold_closes(x.c4) end })
	local ok, err = pcall(function()
		w:settle("On")
		w:run(function() return false end, 5000)
		w.T:control("fault", { kind = "greeting_delay", server = "pjlink", count = 1,
			params = { ms = config.GREETING_MS + 500 } })
		local seq = w:mark("late greeting")
		-- the next poll meets the late greeting and gives up on it
		local met = w:run(function() return w:count({ kind = "greeting", server = "pjlink", since = seq }) > 0 end,
			config.POLL_ON_MS + 20000)
		expect(met, "no poll met the late greeting")
		local after = w:mark("greeted late")
		-- the lines the projector's PJLink thread read since `from`, the holder's apart
		local function lines_since(from)
			local out = {}
			for _, e in ipairs(w.T:control_get("log", { since = from, n = 20000 }).entries) do
				if e.kind == "rx" and e.server == "pjlink" and not e.holder then out[#out + 1] = tostring(e.bytes) end
			end
			return out
		end
		-- a line of an exchange of the driver's own, not the harmless read of the connection it gave up (G1)
		local function own_line(from)
			for _, b in ipairs(lines_since(from)) do
				if not b:find("CLSS", 1, true) then return true end
			end
			return false
		end
		-- PJLink serves the driver again: a line of its own is read within two polls
		local served = w:run(function() return own_line(after) end, 2 * config.POLL_ON_MS + 20000)
		expect(served, "no line of the driver's reached PJLink after the late greeting: the thread is held; Status ",
			tostring(w.env.Properties["Status"]))
		-- the connection given up at its greeting carried the harmless read, and nothing else (G1). Counted on that
		-- connection (the greeting the fault delayed): under load another poll's greeting may come late too and be
		-- given up the same way, and its own harmless read is not this one's second
		local late_conn
		for _, e in ipairs(w.T:control_get("log", { kind = "greeting", server = "pjlink", since = seq, n = 1000 }).entries) do
			if not e.holder and e.fault ~= nil then
				late_conn = e.conn
				break
			end
		end
		expect(late_conn ~= nil, "no greeting marked by the greeting_delay fault")
		local on_it = {}
		for _, e in ipairs(w.T:control_get("log", { server = "pjlink", since = seq, n = 20000 }).entries) do
			if e.kind == "rx" and not e.holder and e.conn == late_conn then on_it[#on_it + 1] = tostring(e.bytes) end
		end
		expect(#on_it == 1 and on_it[1]:find("CLSS", 1, true) ~= nil, "the connection given up read ", #on_it,
			" line(s), not the harmless read alone: ", table.concat(on_it, " | "))
		-- and the rows follow that answer: Status no longer blames a held thread
		local clear = w:run(function()
			return not tostring(w.env.Properties["Status"]):find("PJLink busy", 1, true)
		end, 10000)
		expect(clear, "Status ", tostring(w.env.Properties["Status"]))
		-- no Close dropped a line still queued, and no socket the controller kept was left with nothing on it (G2)
		for _, c in ipairs(fake.tcp_clients({ port = 4352 })) do
			expect(c.dropped == 0, tostring(c.id), ": ", tostring(c.dropped), " write(s) dropped by its Close")
			expect(not c.kept or c.sent > 0, tostring(c.id), ": kept by the controller with nothing on it")
		end
	end)
	w:close()
	if not ok then error(err, 0) end
end)

print(string.format("e2e: %d passed, %d failed, %d skipped", counts.pass, counts.fail, counts.skip))
os.exit(counts.fail == 0 and 0 or 1)

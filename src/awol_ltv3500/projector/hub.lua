-- The UDP 4352 hub and the messages between the devices of this driver (docs/v1-design.md §3.13, §4.24,
-- V49; docs/address-follow-design.md AF3, AF18, §8, §12.3, the cases MD3 to MD10).
--
-- One controller has one UDP 4352 (F5), so the first device of this driver to bind it is the hub: it
-- forwards every datagram it hears to the devices that subscribed, which apply their own acceptance rule
-- (listener:forwarded). Every message goes through C4:SendToDevice (API 32_serial_network_device/_19-SendToDevice.md)
-- and arrives in ExecuteCommand of the receiver (API 5_director_command/_1-ExecuteCommand.md), where
-- common/dispatch.lua routes it to hb:command. Whether a device's id from the project lookup reaches a
-- sibling's ExecuteCommand, whether an undeclared command name arrives, and whether a second bind on the taken
-- port fails are not known from the documents: Composer checks K8, K9a and AFK1 settle them, and SHARE_UDP stays
-- false until they have.
--
--   local hb = hub.new(ctx)
--   -- ctx: log, timer, now, config,
--   --      send = fn(id, command, params)   C4:SendToDevice(id, command, params, false, false); params is a
--   --                                       table of strings, `from` (this device's id) included
--   --      siblings = fn() -> { id, ... } | nil   the project's devices of this driver (since 2.0 of its family:
--   --                                       both packages, projector/family.lua), an ARRAY of ids that
--   --                                       holds this device's own id (a C4:GetDevices result keyed by id has to be
--   --                                       converted). address-follow AF3 is applied HERE, not by the wrapper: a
--   --                                       nil, an empty list, a list without a usable id or without this device's
--   --                                       own id, a keyed table and a lookup that raises are all "unknown", never
--   --                                       "no siblings"; only a list that holds this device and nobody else is
--   --                                       "none"
--   --      my_id = fn() -> id               this device's id
--   --      listener                         the listener object: status(), watch(), rebind(), release(), refresh()
--   --      mine = fn() -> { address, mac, verdict, state }   what this device holds, for AWOL_IAM
--   --      on_dgram = fn(item, ip, port)    a datagram item the hub forwarded: listener:forwarded
--   --      on_bye = fn(id)                  a sibling said BYE
--   hb:start()                    after listener:start(): hub, or ask for one (§8.2)
--   hb:role() -> "hub" | "subscriber" | "none", hub_id
--   hb:command(name, params)      from dispatch.commands, held until start() has run
--   hub.hold(name, params)        a message that arrives before this device's hub object exists (the receiver's late
--                                 init builds it): module-level, at most HELD_MAX, drained by hb:start() ahead of the
--                                 object's own held list. The driver registers every name of hub.COMMANDS at load as
--                                   if O.hub then O.hub:command(name, p) else hub.hold(name, p) end
--                                 and hub.clear() (also done by hb:stop()) at teardown, so a rebuild never replays
--                                 stale messages. Dormant devices drop the queue at start().
--   hb:forward(item, ip, port)    the hub: to every subscriber, capped
--   hb:who(done)                  the sibling round: done({ iam, ... }, complete), always from a timer;
--                                 iam = { from, address, mac, verdict, state }, the strings of AWOL_IAM
--   hb:bye()                      OnDriverDestroyed: tell every sibling, before the socket is destroyed
--   hb:stop()
--   -- beyond §12.3, for the driver's wiring and its rows:
--   hb:subscribed() -> bool       a hub confirmed this device's subscription lately (listener ctx.subscribed)
--   hb:retry_ms(attempt) -> ms    the bind retry schedule (listener ctx.retry_ms); also hub.retry_ms(config, attempt)
--   hb:info() -> { role, hub, subscribers, devices, subscribed, awaiting, confirmed_at, held (this object's and the
--                  early queue's), forwarded, received, dropped, dormant }
--
-- The seven messages (§8.3; every parameter a string, an empty value is dropped by Director, `from` is the
-- sender's id inside the parameters because ExecuteCommand carries no sender):
--   AWOL_HUB_ASK (from)           who listens on UDP 4352?                 answered by the hub with AWOL_HUB
--   AWOL_HUB (from[, sub])        I do: the answer to an ask, the announcement of a hub, and, with sub = "1",
--                                 the confirmation of an AWOL_SUB (the one parameter this adds to §8.3, so a
--                                 lost subscription is never taken for a confirmed one)
--   AWOL_SUB (from)               forward datagrams to me; refreshed every SUB_REFRESH_MS; the hub takes it only
--                                 from a device the sibling lookup lists (with the lookup unknown, at most SUBS_MAX
--                                 subscribers)
--   AWOL_DGRAM (from, cmd, value, mac, ip, port)   one accepted datagram item, from the real sender
--   AWOL_WHO (from)               whom do you control?                     answered with AWOL_IAM
--   AWOL_IAM (from, address, mac, verdict, state)   what this device holds
--   AWOL_BYE (from)               I am stopping
--
-- The rules:
-- * Dormant while SHARE_UDP is false (the shipped default): start() does nothing, role() is "none", forward()
--   refuses, who() answers an incomplete round and command() ignores every message. The device then behaves as v1
--   did, but for the bind retry schedule, which is HUB_RETRY_MS's steps and then LISTEN_RETRY_MS in either state
--   since 2.0 (retry_ms below).
-- * Election: a device that holds the socket is the hub and announces itself to every sibling; one that does
--   not asks the siblings and subscribes to the hub that answers. The listener retries the bind at HUB_RETRY_MS
--   (2 s, 10 s, 60 s), then LISTEN_RETRY_MS (60 s); every failed attempt asks again. A subscriber sends AWOL_SUB on
--   the answer and every SUB_REFRESH_MS; the hub confirms each with AWOL_HUB sub = "1" and forgets a subscriber
--   it has not heard from for three refreshes. A subscriber that is not confirmed after HUB_RETRY_MS's resends
--   takes the hub for lost and binds again.
-- * Two hubs (K9a, MD10): the hub that receives AWOL_HUB from a device with a LOWER id gives the socket up
--   (listener:release) and subscribes to it; the one with the lower id answers any announcement with its own,
--   so the other learns. A subscriber follows the lowest id it hears.
-- * BYE: a subscriber whose hub says BYE binds at once (listener:rebind); the retry schedule covers a socket
--   that is not free yet. The one that succeeds announces itself; the rest subscribe again (MD4).
-- * Forwarding: every item the hub's listener parsed goes to every live subscriber, at most FORWARD_PER_MIN
--   a minute; the ACKN items of a search are counted apart, at most LISTED_MAX in any SEARCH_WINDOW_MS (§8.4)
--   and, a departure of this module (stricter than §8.4, which sets no minute cap for them), FORWARD_PER_MIN a
--   minute: a rogue sender cannot turn a burst of ACKN every window into 96 messages a minute to every subscriber.
--   A subscriber takes an AWOL_DGRAM only from its hub, only for a command of the projector's four, a dotted
--   IPv4 sender and, for LKUP and ACKN, a MAC; its consequences still pass every gate of the address module
--   (address-follow §11). A rogue sender can also use up the hub's FORWARD_PER_MIN of the other commands, and
--   so starve a real INPT or POWR for the subscribers for the rest of that minute: that is the cap's cost (§8.4).
-- * who(): AWOL_WHO to every sibling, the AWOL_IAM replies collected for WHO_WAIT_MS, done early when every
--   sibling has answered; `complete` is false when one stayed silent or the lookup was unknown (the gate G7
--   is then skipped with a log line and the ARP check stands, MD5). done is always called from a timer.
-- * A message that arrives before start() has run (the receiver's late init) is held, at most HELD_MAX, and
--   handled in arrival order when it has (F8, AFK1c); one that arrives before the object exists goes through
--   hub.hold (above) and is handled first.
-- * SendToDevice is not documented as asynchronous or as synchronous: every handler works with a delivery that
--   happens inside the send (the subscription's timers are armed before AWOL_SUB goes out) and with one that
--   happens later; hub_spec runs the convergence cases in both modes.
-- * Never: a message to this device's own id; a send inside OnDriverInit (the driver calls start() later);
--   anything about the projector itself.
--
-- Persists nothing.

local pjlink = require("projector.pjlink")

local M = {}

M.COMMANDS = { "AWOL_HUB_ASK", "AWOL_HUB", "AWOL_SUB", "AWOL_DGRAM", "AWOL_WHO", "AWOL_IAM", "AWOL_BYE" }
M.HELD_MAX = 64
M.FORGET_REFRESHES = 3
M.SUBS_MAX = 32      -- subscribers kept while the sibling lookup is unknown

local CMDS = { LKUP = true, POWR = true, INPT = true, ACKN = true }
local MINUTE_MS = 60000

-- Messages that came before the device's hub object existed (see hub.hold).
local KNOWN = {}
for _, name in ipairs(M.COMMANDS) do KNOWN[name] = true end
local early = {}

function M.hold(name, params)
	if type(name) ~= "string" or not KNOWN[name] then return false, "not a hub message" end
	if #early >= M.HELD_MAX then return false, "full" end
	local copy = {}
	if type(params) == "table" then
		for k, v in pairs(params) do copy[k] = v end
	end
	early[#early + 1] = { name, copy }
	return true
end

function M.clear()
	early = {}
end

-- The bind retry schedule (address-follow §8.2): HUB_RETRY_MS, then LISTEN_RETRY_MS. Since 2.0 the same whether or
-- not the devices share the port (docs/projector-driver-design.md L2 (c): 2 s, 10 s, 60 s, then every 60 s, never
-- hourly), so a device whose bind failed while a 1.0 device held the port takes it within a minute of that device's
-- deletion. v1 waited LISTEN_RETRY_MS (an hour then) while SHARE_UDP was false.
function M.retry_ms(config, attempt)
	local steps = config.HUB_RETRY_MS
	if type(steps) == "table" and steps[attempt] then return steps[attempt] end
	return config.LISTEN_RETRY_MS or 60000
end

local function id_of(v)
	return tonumber(v) or v
end

local function key(id)
	return tostring(id_of(id))
end

-- Is device a's id lower than b's? Numbers as numbers, anything else as text.
local function lower(a, b)
	local x, y = tonumber(a), tonumber(b)
	if x and y then return x < y end
	return tostring(a) < tostring(b)
end

local function ipv4(text)
	if type(text) ~= "string" then return false end
	local a, b, c, d = text:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
	if not a then return false end
	for _, o in ipairs({ a, b, c, d }) do
		if #o > 3 or tonumber(o) > 255 then return false end
	end
	return true
end

-- A list of times kept to one span: the entries inside it.
local function prune(list, now, span)
	local keep = {}
	for _, t in ipairs(list) do
		if now - t < span then keep[#keep + 1] = t end
	end
	for i = #list, 1, -1 do list[i] = nil end
	for i, t in ipairs(keep) do list[i] = t end
	return list
end

local H = {}
H.__index = H

function M.new(ctx)
	assert(type(ctx) == "table" and ctx.config and type(ctx.timer) == "function" and type(ctx.now) == "function"
		and type(ctx.send) == "function", "hub.new: ctx needs config, timer, now and send")
	return setmetatable({
		ctx = ctx,
		log = ctx.log or require("common.log"),
		config = ctx.config,
		stopped = false,
		started = false,
		byed = false,
		role_ = "none",
		hub_id = nil,
		subs = {},          -- key -> { id, at }: the subscribers a hub forwards to
		confirmed = nil,    -- ms of the last word from the hub (a subscriber)
		awaiting = false,   -- an AWOL_SUB is out and not yet confirmed
		sub_attempt = 0,
		announce_attempt = 0,
		timers = {},
		held = {},
		rounds = {},
		windows = { all = {}, ackn = {}, ackn_min = {} },
		counts = { forwarded = 0, received = 0, dropped = 0 },
	}, H)
end

-- Plumbing --------------------------------------------------------------------------------

function H:dormant()
	return self.config.SHARE_UDP ~= true
end

function H:now()
	local ok, ms = pcall(self.ctx.now)
	return (ok and tonumber(ms)) or 0
end

function H:me()
	if type(self.ctx.my_id) ~= "function" then return nil end
	local ok, id = pcall(self.ctx.my_id)
	if ok and id ~= nil then return id_of(id) end
	return nil
end

function H:call(name, ...)
	local fn = self.ctx[name]
	if type(fn) ~= "function" then return nil end
	local ok, err = pcall(fn, ...)
	if not ok then self.log.warn("hub: %s failed: %s", name, tostring(err)) end
	return ok
end

function H:listener(method, ...)
	local l = self.ctx.listener
	if type(l) ~= "table" or type(l[method]) ~= "function" then return nil end
	local ok, a = pcall(l[method], l, ...)
	if not ok then
		self.log.warn("hub: listener:%s failed: %s", method, tostring(a))
		return nil
	end
	return a
end

-- The project's other devices of this driver: list, known. Known false is "unknown", never "no siblings"
-- (AF3): the lookup raised, was not an array, held no usable id, or lacked this device's own id (a partial
-- lookup, or a C4:GetDevices table keyed by id that was not converted).
function H:siblings()
	local fn = self.ctx.siblings
	if type(fn) ~= "function" then return {}, false end
	local ok, list = pcall(fn)
	if not ok or type(list) ~= "table" then return {}, false end
	local me = self:me()
	local out, seen, listed, mine = {}, {}, 0, false
	for _, id in ipairs(list) do
		if type(id) == "number" or (type(id) == "string" and id ~= "") then
			listed = listed + 1
			local k = key(id)
			if me ~= nil and k == key(me) then
				mine = true
			elseif not seen[k] then
				seen[k] = true
				out[#out + 1] = id_of(id)
			end
		end
	end
	if listed == 0 or me == nil or not mine then return {}, false end
	return out, true
end

-- One message. Every parameter a string, an empty one left out (Director drops it anyway), `from` added.
function H:send(id, name, extra)
	local params = {}
	local me = self:me()
	if me ~= nil then params.from = tostring(me) end
	for k, v in pairs(extra or {}) do
		if v ~= nil and tostring(v) ~= "" then params[k] = tostring(v) end
	end
	local ok, err = pcall(self.ctx.send, id, name, params)
	if not ok then
		self.log.warn("hub: %s to device %s failed: %s", name, tostring(id), tostring(err))
		return false
	end
	return true
end

function H:arm(name, ms, fn)
	self:disarm(name)
	self.timers[name] = self.ctx.timer(ms, function()
		self.timers[name] = nil
		if self.stopped or self.byed then return end
		fn()
	end)
end

function H:disarm(name)
	local t = self.timers[name]
	self.timers[name] = nil
	if t then pcall(function() t:cancel() end) end
end

-- The listener's status line follows the role: tell it.
function H:changed()
	self:listener("refresh")
end

-- Election ----------------------------------------------------------------------------------

function H:start()
	if self.stopped or self.started then return end
	if self:dormant() or self.config.LISTEN_UDP == false then
		-- Nothing is shared, or nothing is bound at all (the switch LISTEN_UDP): there is no election.
		self.started = true
		self.held = {}
		M.clear()
		return
	end
	local l = self.ctx.listener
	if type(l) == "table" and type(l.watch) == "function" then
		l:watch(function(event) self:on_listener(event) end)
	end
	self.started = true
	local st = self:listener("status")
	if type(st) == "table" and st.bound then self:become_hub() else self:ask() end
	self:drain()
end

-- What the listener did with the port: it bound (this device is the hub), or an attempt failed (ask again).
function H:on_listener(event)
	if self.stopped or self.byed or self:dormant() then return end
	if event == "bound" then
		if self.role_ ~= "hub" then self:become_hub() end
	elseif event == "failed" then
		if self.role_ == "none" then self:ask() end
	end
end

function H:become_hub()
	self:disarm("sub")
	self.role_, self.hub_id = "hub", self:me()
	self.confirmed, self.awaiting, self.sub_attempt = nil, false, 0
	self.subs = {}
	self.announce_attempt = 0
	self.log.info("hub: this device holds UDP 4352 and forwards it to the other devices")
	self:announce()
	self:changed()
end

-- AWOL_HUB to every sibling; with the lookup unknown, again at the next election step.
function H:announce()
	local list, known = self:siblings()
	if known then
		self:disarm("announce")
		for _, id in ipairs(list) do
			if self.role_ ~= "hub" then return end      -- a sibling's reply made this device yield (delivery inside the send)
			self:send(id, "AWOL_HUB")
		end
		return
	end
	self.announce_attempt = self.announce_attempt + 1
	self.log.info("hub: the sibling lookup is unknown: announcing again at the next step")
	self:arm("announce", M.retry_ms(self.config, self.announce_attempt), function()
		if self.role_ == "hub" then self:announce() end
	end)
end

function H:ask()
	local list, known = self:siblings()
	if not known then
		self.log.info("hub: the sibling lookup is unknown: asking again at the next step")
		return false
	end
	for _, id in ipairs(list) do
		if self.role_ ~= "none" then break end          -- an answer already came (delivery inside the send)
		self:send(id, "AWOL_HUB_ASK")
	end
	return #list > 0
end

-- Subscribing ------------------------------------------------------------------------------

-- The resend timer is armed BEFORE the message goes out: SendToDevice may deliver inside the send, and the hub's
-- confirmation then arrives in confirm(), which arms the refresh timer; arming the resend timer after the send
-- would replace the refresh timer with a resend that finds nothing to do, and the hub would forget this device.
function H:subscribe()
	local hub_id = self.hub_id
	self.awaiting = true
	self.sub_attempt = 0
	self:arm_resub()
	if self.role_ == "subscriber" and self.hub_id == hub_id then self:send(hub_id, "AWOL_SUB") end
end

-- The resends of an AWOL_SUB nobody confirmed: HUB_RETRY_MS's steps, then the hub is taken for lost.
function H:arm_resub()
	local steps = type(self.config.HUB_RETRY_MS) == "table" and self.config.HUB_RETRY_MS or {}
	local j = self.sub_attempt + 1
	local ms = steps[j]
	if not ms then return self:lost_hub("the hub did not confirm the subscription") end
	self:arm("sub", ms, function()
		if self.role_ ~= "subscriber" or not self.awaiting then return end
		self.sub_attempt = j
		if j >= #steps then return self:lost_hub("the hub did not confirm the subscription") end
		self:send(self.hub_id, "AWOL_SUB")
		self:arm_resub()
	end)
end

-- The hub confirmed the subscription: subscribed, until the next refresh.
function H:confirm()
	self.confirmed = self:now()
	self.awaiting = false
	self.sub_attempt = 0
	self:arm("sub", self.config.SUB_REFRESH_MS or 300000, function()
		if self.role_ == "subscriber" then self:subscribe() end
	end)
	self:changed()
end

-- The hub is gone (BYE, or silent): no role, and the socket is tried at once.
function H:lost_hub(why)
	self:disarm("sub")
	self.role_, self.hub_id, self.confirmed, self.awaiting, self.sub_attempt = "none", nil, nil, false, 0
	self.log.warn("hub: %s: binding UDP 4352 again", why)
	self:changed()
	self:listener("rebind")      -- bound: the "bound" event makes this device the hub; failed: it asks again
end

-- Two hubs (MD10): the lower id keeps the socket; this device gives it up and subscribes to that one.
function H:yield_to(from)
	self.log.info("hub: device %s holds UDP 4352 with a lower id: this device gives the socket up", key(from))
	self.subs = {}
	self:disarm("announce")
	self:listener("release")
	self.role_, self.hub_id, self.confirmed = "subscriber", from, nil
	self:subscribe()
	self:changed()
end

-- AWOL_HUB from `from`: an announcement or the answer to an ask (never a confirmation: that is `sub`).
function H:on_hub(from)
	local me = self:me()
	if self.role_ == "hub" then
		if me ~= nil and lower(from, me) then
			self:yield_to(from)
		else
			self:send(from, "AWOL_HUB")     -- this device holds the lower id: the other one yields
		end
		return
	end
	if self.hub_id ~= nil and key(from) ~= key(self.hub_id) and not lower(from, self.hub_id) then
		return      -- already subscribed to a hub with a lower id
	end
	local same = self.hub_id ~= nil and key(from) == key(self.hub_id)
	self.role_, self.hub_id = "subscriber", from
	if same and self.awaiting then return end      -- an AWOL_SUB is out: its confirmation is what counts
	-- a new hub, or an announcement nobody asked for: subscribe (again)
	self:subscribe()
	self:changed()
end

-- The hub's confirmation of an AWOL_SUB: AWOL_HUB with sub = "1".
function H:on_confirm(from)
	if self.role_ ~= "subscriber" or self.hub_id == nil or key(from) ~= key(self.hub_id) then return end
	self:confirm()
end

-- Forwarding ------------------------------------------------------------------------------------

-- The subscribers heard from within FORGET_REFRESHES refreshes.
function H:live_subs()
	local horizon = M.FORGET_REFRESHES * (self.config.SUB_REFRESH_MS or 300000)
	local now, out = self:now(), {}
	for k, s in pairs(self.subs) do
		if now - s.at > horizon then
			self.subs[k] = nil
			self.log.info("hub: device %s forgotten: no refresh for %d min", k, math.floor(horizon / MINUTE_MS))
		else
			out[#out + 1] = s.id
		end
	end
	table.sort(out, lower)
	return out
end

function H:forward(item, ip, port)
	if self.stopped or self.byed or self:dormant() or self.role_ ~= "hub" then return false, "not the hub" end
	if type(item) ~= "table" or not CMDS[item.cmd] then return false, "not an item" end
	local targets = self:live_subs()
	if #targets == 0 then return 0 end
	local now = self:now()
	local w, cap = self.windows, self.config.FORWARD_PER_MIN or 60
	if item.cmd == "ACKN" then
		-- The replies of a search come in a burst: at most LISTED_MAX in any search window, and the minute's cap.
		local room = #prune(w.ackn, now, self.config.SEARCH_WINDOW_MS or 5000) < (self.config.LISTED_MAX or 8)
			and #prune(w.ackn_min, now, MINUTE_MS) < cap
		if not room then
			self.counts.dropped = self.counts.dropped + 1
			return false, "cap"
		end
		w.ackn[#w.ackn + 1] = now
		w.ackn_min[#w.ackn_min + 1] = now
	else
		if #prune(w.all, now, MINUTE_MS) >= cap then
			self.counts.dropped = self.counts.dropped + 1
			self.log.debug("hub: %s not forwarded: %d a minute is the cap", item.cmd, cap)
			return false, "cap"
		end
		w.all[#w.all + 1] = now
	end
	for _, id in ipairs(targets) do
		self:send(id, "AWOL_DGRAM", { cmd = item.cmd, value = item.value, mac = item.mac, ip = ip, port = port })
	end
	self.counts.forwarded = self.counts.forwarded + #targets
	return #targets
end

-- The sibling round ------------------------------------------------------------------------------

function H:finish_round(round, complete)
	for i, r in ipairs(self.rounds) do
		if r == round then
			table.remove(self.rounds, i)
			break
		end
	end
	if round.timer then pcall(function() round.timer:cancel() end) end
	round.timer = nil
	self:later(round.done, round.iam, complete)
end

-- done is always called from a timer, never before who() returns; stop() drops it.
function H:later(done, list, complete)
	self.ctx.timer(1, function()
		if self.stopped then return end
		local ok, err = pcall(done, list, complete)
		if not ok then self.log.error("hub: a sibling round's callback failed: %s", tostring(err)) end
	end)
end

function H:who(done)
	if type(done) ~= "function" or self.stopped then return end
	if self:dormant() then return self:later(done, {}, false) end
	local list, known = self:siblings()
	if not known then
		self.log.info("hub: the sibling lookup is unknown: the sibling check is skipped")
		return self:later(done, {}, false)
	end
	if #list == 0 then return self:later(done, {}, true) end
	local round = { done = done, asked = {}, got = {}, left = #list, iam = {} }
	for _, id in ipairs(list) do round.asked[key(id)] = true end
	self.rounds[#self.rounds + 1] = round
	round.timer = self.ctx.timer(self.config.WHO_WAIT_MS or 3000, function()
		round.timer = nil
		if self.stopped then return end
		self.log.info("hub: %d sibling(s) did not answer AWOL_WHO", round.left)
		self:finish_round(round, false)
	end)
	for _, id in ipairs(list) do self:send(id, "AWOL_WHO") end
end

function H:feed_rounds(iam)
	local k = key(iam.from)
	local open = {}
	for i, r in ipairs(self.rounds) do open[i] = r end
	for _, r in ipairs(open) do
		if r.asked[k] and not r.got[k] then
			r.got[k] = true
			r.left = r.left - 1
			r.iam[#r.iam + 1] = iam
			if r.left == 0 then self:finish_round(r, true) end
		end
	end
end

-- The messages ------------------------------------------------------------------------------------

local HANDLERS = {}

function HANDLERS.AWOL_HUB_ASK(self, from)
	if self.role_ == "hub" then self:send(from, "AWOL_HUB") end
end

function HANDLERS.AWOL_HUB(self, from, p)
	if self.config.LISTEN_UDP == false then return end      -- this device listens to nothing
	if p.sub == "1" then return self:on_confirm(from) end
	self:on_hub(from)
end

-- The subscribers a hub keeps: devices of this driver (the sibling lookup), at most SUBS_MAX while it is unknown.
function H:may_subscribe(from)
	local list, known = self:siblings()
	if known then
		for _, id in ipairs(list) do
			if key(id) == key(from) then return true end
		end
		return false
	end
	if self.subs[key(from)] then return true end
	local n = 0
	for _ in pairs(self.subs) do n = n + 1 end
	return n < M.SUBS_MAX
end

function HANDLERS.AWOL_SUB(self, from)
	if self.role_ ~= "hub" then return end
	if not self:may_subscribe(from) then
		self.counts.dropped = self.counts.dropped + 1
		self.log.warn("hub: device %s asked for datagrams but is not a device of this driver: ignored", key(from))
		return
	end
	self.subs[key(from)] = { id = id_of(from), at = self:now() }
	self:send(from, "AWOL_HUB", { sub = "1" })        -- the confirmation
	self:changed()
end

function HANDLERS.AWOL_DGRAM(self, from, p)
	if self.role_ ~= "subscriber" or self.hub_id == nil or key(from) ~= key(self.hub_id) then
		self.counts.dropped = self.counts.dropped + 1
		return
	end
	local cmd = p.cmd
	local mac = p.mac and pjlink.mac(p.mac) or nil
	if not CMDS[cmd] or not ipv4(p.ip) or ((cmd == "LKUP" or cmd == "ACKN") and not mac) then
		self.counts.dropped = self.counts.dropped + 1
		self.log.debug("hub: a datagram from device %s is malformed: dropped", key(from))
		return
	end
	self.confirmed = self:now()        -- the hub still has this device on its list
	self.counts.received = self.counts.received + 1
	self:call("on_dgram", { cmd = cmd, value = p.value or "", mac = mac }, p.ip, tonumber(p.port))
end

function HANDLERS.AWOL_WHO(self, from)
	local m = {}
	if type(self.ctx.mine) == "function" then
		local ok, t = pcall(self.ctx.mine)
		if ok and type(t) == "table" then m = t end
	end
	self:send(from, "AWOL_IAM", { address = m.address, mac = m.mac, verdict = m.verdict, state = m.state })
end

function HANDLERS.AWOL_IAM(self, from, p)
	self:feed_rounds({ from = from, address = p.address, mac = p.mac and pjlink.mac(p.mac) or nil,
		verdict = p.verdict, state = p.state })
end

function HANDLERS.AWOL_BYE(self, from)
	local k = key(from)
	local was = self.subs[k] ~= nil
	self.subs[k] = nil
	self:call("on_bye", from)
	if self.role_ == "subscriber" and self.hub_id ~= nil and key(self.hub_id) == k then
		return self:lost_hub("the hub (device " .. k .. ") is stopping")
	end
	if was then self:changed() end
end

function H:handle(name, params)
	local fn = HANDLERS[name]
	if not fn then return end
	params = type(params) == "table" and params or {}
	local from = params.from
	if from == nil or tostring(from) == "" then
		self.log.debug("hub: %s without a sender: ignored", name)
		return
	end
	local me = self:me()
	if me ~= nil and key(from) == key(me) then return end
	local ok, err = pcall(fn, self, id_of(from), params)
	if not ok then self.log.error("hub: %s failed: %s", name, tostring(err)) end
end

-- From dispatch.commands. A message that comes before start() (the late init is not done) is held.
function H:command(name, params)
	if self.stopped or self.byed then return end
	if self:dormant() then
		self.log.debug("hub: %s ignored: devices do not share UDP 4352 (SHARE_UDP off)", tostring(name))
		return
	end
	if not HANDLERS[name] then return end
	if not self.started then
		if #self.held < M.HELD_MAX then self.held[#self.held + 1] = { name, params } end
		return
	end
	self:handle(name, params)
end

-- The early queue first (it is older than anything this object held), then this object's own list.
function H:drain()
	local list = {}
	for _, m in ipairs(early) do list[#list + 1] = m end
	early = {}
	for _, m in ipairs(self.held) do list[#list + 1] = m end
	self.held = {}
	for _, m in ipairs(list) do self:handle(m[1], m[2]) end
end

-- The rest ----------------------------------------------------------------------------------------

function H:role()
	if self:dormant() then return "none", nil end
	if self.role_ == "hub" then return "hub", self:me() end
	if self.role_ == "subscriber" then return "subscriber", self.hub_id end
	return "none", nil
end

-- A hub confirmed this device's subscription lately: the listener reads it as `receiving`.
function H:subscribed()
	if self:dormant() or self.role_ ~= "subscriber" or not self.confirmed then return false end
	return self:now() - self.confirmed <= M.FORGET_REFRESHES * (self.config.SUB_REFRESH_MS or 300000)
end

function H:retry_ms(attempt)
	return M.retry_ms(self.config, attempt)
end

function H:info()
	local role, hub = self:role()
	local n = (role == "hub") and #self:live_subs() or 0
	return {
		role = role, hub = hub, subscribers = n, devices = (role == "hub") and (n + 1) or nil,
		subscribed = self:subscribed(), awaiting = self.awaiting, confirmed_at = self.confirmed,
		held = #self.held + #early, forwarded = self.counts.forwarded, received = self.counts.received,
		dropped = self.counts.dropped, dormant = self:dormant(),
	}
end

-- OnDriverDestroyed and OnDriverRemovedFromProject: every sibling hears it before the socket is destroyed.
function H:bye()
	if self.stopped or self.byed then return end
	self.byed = true
	if not self:dormant() and self.started then
		local list, known = self:siblings()
		if known then
			for _, id in ipairs(list) do self:send(id, "AWOL_BYE") end
		end
	end
	for name in pairs(self.timers) do self:disarm(name) end
	self.subs, self.role_, self.hub_id, self.confirmed, self.awaiting = {}, "none", nil, nil, false
end

function H:stop()
	for name in pairs(self.timers) do self:disarm(name) end
	for _, r in ipairs(self.rounds) do
		if r.timer then pcall(function() r.timer:cancel() end) end
	end
	self.rounds, self.held, self.subs = {}, {}, {}
	M.clear()
	self.stopped = true
end

return M

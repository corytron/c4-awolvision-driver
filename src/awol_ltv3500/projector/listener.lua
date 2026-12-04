-- UDP 4352: the projector's datagrams, the search, the candidates and the hub's receiving side
-- (docs/v1-design.md §4.14, §5.6, V18, V46, V49; docs/address-follow-design.md AF6, AF11, AF18, §6.1, §8,
-- §12.3; docs/edge-cases-projector.md A1, A5, S4, N8, rule 12; docs/edge-cases-control4.md X3, X4).
--
--   local l = listener.new(ctx)
--   -- ctx: log, timer, now, config,
--   --      create = fn(port, delim, udp) -> ok, err    C4:CreateServer, returning its results
--   --                                                  (API 33_server_sockets/_2-CreateServer.md)
--   --      destroy = fn(port)                          C4:DestroyServer
--   --                                                  (API 33_server_sockets/_3-DestroyServer.md)
--   --      broadcast = fn(payload, port)               C4:SendBroadcast
--   --                                                  (API 32_serial_network_device/_18-SendBroadcast.md)
--   --      address = fn() -> host | nil                the address on Connections ▸ Network
--   --      mac = fn() -> mac | nil                     identity:mac()
--   --      on_hint = fn(dg)                            dg = { cmd, value, mac, ip, port, at }
--   --      on_ackn = fn(ip, mac, port, at)             every search reply (Find Projector, identity)
--   --    optional: epoch = fn(), on_status = fn(status) when bound, receiving, err, role or hub changes
--   --      armed = fn() -> bool                        the device may adopt: no address, never held one
--   --      on_candidate = fn(c)                        c = dg plus address (the sender) and source
--   --                                                  ("lkup" | "ackn"), for the address module's ad:candidate
--   --      forward = fn(item, ip, port)                the hub's hb:forward: every parsed item, while bound
--   --      subscribed = fn() -> bool                   hb:subscribed(): a hub confirmed this device's refresh
--   --      retry_ms = fn(attempt) -> ms                the hub's retry schedule (hub.retry_ms); default
--   --                                                  LISTEN_RETRY_MS
--   --      role = fn() -> "hub" | "subscriber" | "none", hub_id      hb:role()
--   --      yield = fn() -> id | nil                    2.0, docs/projector-driver-design.md L2 (a): the family
--   --                                                  device this one leaves the port to (this one has no address,
--   --                                                  that one has; family:yield_to), else nil
--   l:start()                        create(4352, "", true); on failure the retries of retry_ms
--   l:rebind() -> true | false, why  try to bind now and start the schedule over (the hub does after a BYE; the
--                                    driver when the device gets an address, L2 (b))
--   l:release() -> bool              give the socket up (a hub that yields, MD10); no retry until rebind()
--   l:data_in(handle, data, ip, port)   from the global OnServerDataIn
--                                    (API 33_server_sockets/_5-OnServerDataIn.md: for UDP, the sender's
--                                    address and port)
--   l:forwarded(item, ip, port)      a datagram item the hub heard: the same acceptance, never forwarded again
--   l:search(owner) -> true | false, why[, ready_at]
--                                    one "%2SRCH" CR broadcast to port 4352; the one place that enforces the gap
--                                    and the hourly cap of non-click searches (below). why is "gap", "hour" (the
--                                    limit whose end ready_at, in ms of ctx.now, is: the later one when both hold),
--                                    "not listening", "stopped" or "the broadcast failed"
--   l:status() -> { bound, receiving, role, hub, err, last = { at, cmd, ip, epoch } | nil, seen, retry_at,
--                   hints, limited, dropped, searched, candidates, forwarded, searches, search_next, refused,
--                   yielded (the id of the device the port is left to, or nil) }
--   l:watch(fn)                      fn(event, status) at every bind attempt's end ("bound", "failed"), at a
--                                    release ("released") and when the status changes ("changed")
--   l:refresh()                      the hub's role or subscription changed: tell on_status and the watchers
--   l:stop()
--
-- The rules:
-- * No delimiter: CreateServer then delivers each datagram as it arrives (_2-CreateServer.md), and
--   the projector's search reply has no terminator (08 R2.4). Each `%2…` item of a datagram is
--   parsed (pjlink.datagram); anything else is logged at debug and dropped, this controller's own
--   search echo included.
-- * A datagram is a hint that triggers a read, never a state (EP rule 12): an item from the bound
--   address, or an LKUP or ACKN carrying the MAC in use (the projector at another address, EP A1),
--   becomes on_hint, at most HINTS_PER_MIN a minute; every ACKN also goes to on_ackn. The ones
--   carrying the MAC in use from another address are also candidates (T1, on_candidate, the same
--   cap). An LKUP or ACKN from an unknown address with another MAC is a candidate only while the device
--   is armed, at most LKUP_ANY_PER_MIN a minute, and never a hint (address-follow §6.1).
-- * The hub (address-follow §8): the device that holds the socket gives every parsed item to ctx.forward
--   (while SHARE_UDP is true); a device that does not hold it hears the hub's items through forwarded().
--   `receiving` is "this device can hear UDP 4352": bound, or (SHARE_UDP true) subscribed with a refresh
--   the hub confirmed; with SHARE_UDP false it equals `bound`. Every consumer that means "can hear" reads
--   it, and a search works while receiving.
-- * Searches: l:search(owner) is the one place that enforces address-follow AF11 for every caller but a
--   click: at least FOLLOW_SEARCH_GAP_MS after the last non-click search (refused `gap`), at most
--   SEARCHES_PER_HOUR in any hour (refused `hour`). A click (owner "click", or a table { owner, click = true })
--   is never refused for either, and counts in the hour. A call without an owner is a non-click: the cap holds
--   unless a caller says it is a click. Without the listener receiving no reply can be heard (N8): nothing is sent.
-- * A failed bind (another driver holds the port: X3, or a second device of this driver: X4) is
--   reported in status() and the log and tried again at retry_ms(attempt) (default LISTEN_RETRY_MS). The
--   port is never fought over: nothing is destroyed but this object's own server. The first failure of a
--   schedule is a warning, the repeats (every minute since 2.0) are debug lines.
-- * Leaving the port (2.0, L2 (a)): at each bind attempt, a device that has no address while another device of
--   the family has one creates no server; it says so in status().yielded and looks again on the same schedule,
--   so it binds once that device is gone or has lost its address, or at once when it gets an address
--   (rebind). A server already held is kept when the address is cleared: releasing it could leave nobody
--   listening while a 1.0 device waits on its hourly retry.
-- * Switch LISTEN_UDP = false: nothing is bound; status says so.
--
-- Persists nothing.

local pjlink = require("projector.pjlink")

local M = {}

M.PORT = 4352
M.SEARCH = "%2SRCH\r"
M.MAX_DATAGRAM = 1024   -- bytes parsed from one datagram; the projector's are under 30
M.WINDOW_MS = 60000     -- HINTS_PER_MIN's and LKUP_ANY_PER_MIN's minute
M.HOUR_MS = 3600000     -- SEARCHES_PER_HOUR's hour

local CMDS = { LKUP = true, POWR = true, INPT = true, ACKN = true }

-- Owners a click goes by: "click", and the names an action's own search may carry.
local CLICKS = { click = true, action = true, find_projector = true }

-- A search owner: a name, or { owner = name, click = bool }. -> name, click
local function classify(owner)
	if type(owner) == "table" then
		local name = tostring(owner.owner or "unnamed")
		return name, owner.click == true or CLICKS[name] == true
	end
	if type(owner) == "string" and owner ~= "" then return owner, CLICKS[owner] == true end
	return "unnamed", false
end

local L = {}
L.__index = L

function M.new(ctx)
	assert(type(ctx) == "table" and ctx.config and type(ctx.timer) == "function" and type(ctx.now) == "function",
		"listener.new: ctx needs config, timer and now")
	return setmetatable({
		ctx = ctx,
		log = ctx.log or require("common.log"),
		config = ctx.config,
		stopped = false,
		bound = false,
		err = nil,
		retry = nil,
		retry_at = nil,
		attempt = 0,        -- failed binds in a row: retry_ms's argument
		last = nil,
		seen = {},          -- cmd -> ms of the last one accepted
		window = {},        -- ms of each hint given in the last minute
		any_window = {},    -- ms of each candidate of an unknown MAC given in the last minute
		counts = { hints = 0, limited = 0, dropped = 0, candidates = 0, forwarded = 0, refused = 0 },
		searched = nil,     -- ms of the last search sent, a click's included
		searches = {},      -- ms of each search sent in the last hour, a click's included
		last_auto = nil,    -- ms of the last non-click search sent
		watchers = {},
		reported = nil,     -- what on_status last told
	}, L)
end

function L:call(name, ...)
	local fn = self.ctx[name]
	if type(fn) ~= "function" then return false end
	local ok, a, b = pcall(fn, ...)
	if not ok then
		self.log.warn("listener: %s failed: %s", name, tostring(a))
		return false
	end
	return true, a, b
end

function L:now()
	local _, ms = self:call("now")
	return tonumber(ms) or 0
end

-- Receiving and the hub's side ----------------------------------------------------------

-- "This device can hear UDP 4352": it holds the socket, or a hub confirmed its subscription.
function L:receiving()
	if self.bound then return true end
	if self.config.SHARE_UDP ~= true then return false end
	local _, sub = self:call("subscribed")
	return sub == true
end

function L:armed()
	local _, a = self:call("armed")
	return a == true
end

function L:role()
	local called, role, hub = self:call("role")
	if called and type(role) == "string" then return role, hub end
	if self.config.SHARE_UDP ~= true then return "none", nil end
	if self.bound then return "hub", nil end
	if self:receiving() then return "subscriber", nil end
	return "none", nil
end

function L:signature()
	local role, hub = self:role()
	return table.concat({ tostring(self.bound), tostring(self:receiving()), tostring(self.err), role, tostring(hub),
		tostring(self.yielded) }, "|")
end

-- on_status when what the surface shows changed; the watchers at every event.
function L:changed(event)
	local key = self:signature()
	local differs = key ~= self.reported
	self.reported = key
	if differs and type(self.ctx.on_status) == "function" then self:call("on_status", self:status()) end
	if event == nil and not differs then return end
	local list = {}
	for i, fn in ipairs(self.watchers) do list[i] = fn end
	for _, fn in ipairs(list) do
		local ok, err = pcall(fn, event or "changed", self:status())
		if not ok then self.log.warn("listener: a watcher failed: %s", tostring(err)) end
	end
end

function L:watch(fn)
	if type(fn) == "function" and not self.stopped then self.watchers[#self.watchers + 1] = fn end
end

function L:refresh()
	if self.stopped then return end
	self:changed(nil)
end

-- Binding ---------------------------------------------------------------------------------

function L:start()
	if self.stopped or self.bound or self.retry then return end
	if self.config.LISTEN_UDP == false then
		self.err = "switched off"
		self.log.info("listener: UDP 4352 not used (LISTEN_UDP off): polling only")
		return self:changed("failed")
	end
	self:bind()
end

function L:cancel_retry()
	local t = self.retry
	self.retry, self.retry_at = nil, nil
	if t then pcall(function() t:cancel() end) end
end

-- The wait before the next bind attempt: the hub's schedule for this attempt, else LISTEN_RETRY_MS.
function L:next_retry_ms()
	self.attempt = self.attempt + 1
	local _, ms = self:call("retry_ms", self.attempt)
	ms = tonumber(ms)
	if not ms or ms < 1 then ms = self.config.LISTEN_RETRY_MS or 60000 end
	return math.floor(ms)
end

local function wait_text(ms)
	if ms >= 60000 then return string.format("%d min", math.floor(ms / 60000)) end
	return string.format("%d s", math.floor(ms / 1000))
end

-- The next attempt of the schedule, in `ms`.
function L:arm_retry(ms)
	self.retry_at = self:now() + ms
	self.retry = self.ctx.timer(ms, function()
		self.retry, self.retry_at = nil, nil
		if self.stopped or self.bound then return end
		self:bind()
	end)
end

function L:bind()
	self:cancel_retry()
	if self.bound then return true end
	local _, to = self:call("yield")
	if to ~= nil and to ~= false then
		-- L2 (a): no address here, an address there: the port is that device's; looked at again on the schedule
		local ms = self:next_retry_ms()
		local again = self.yielded ~= nil and tostring(self.yielded) == tostring(to)
		self.yielded, self.err = to, nil
		self.log[again and "debug" or "info"]("listener: UDP 4352 left to device %s, which has an address (this "
			.. "device has none); looking again in %s", tostring(to), wait_text(ms))
		self:arm_retry(ms)
		self:changed("failed")
		return false, "yielded"
	end
	self.yielded = nil
	local called, ok, err = self:call("create", M.PORT, "", true)
	if called and ok == true then
		self.bound, self.err, self.attempt = true, nil, 0
		self.log.info("listener: listening on UDP 4352")
		self:changed("bound")
		return true
	end
	local ms = self:next_retry_ms()
	self.bound = false
	self.err = tostring(err or "the bind failed")
	self.log[self.attempt <= 1 and "warn" or "debug"]("listener: UDP 4352 not bound (%s): polling only; trying again "
		.. "in %s", self.err, wait_text(ms))
	self:arm_retry(ms)
	self:changed("failed")
	return false, self.err
end

-- Try to bind now and start the schedule over (the hub after a BYE, address-follow §8.5).
function L:rebind()
	if self.stopped then return false, "stopped" end
	if self.config.LISTEN_UDP == false then return false, "switched off" end
	if self.bound then return true end
	self.attempt = 0
	return self:bind()
end

-- Give the socket up for a hub with a lower id (MD10). Nothing is retried: the device is a subscriber now,
-- and binds again only on rebind() (the hub said BYE or went quiet).
function L:release()
	if self.stopped or not self.bound then return false end
	self:cancel_retry()
	self:call("destroy", M.PORT)
	self.bound, self.err = false, nil
	self.log.info("listener: UDP 4352 given up for the hub")
	self:changed("released")
	return true
end

-- Datagrams -------------------------------------------------------------------------------

-- At most `max` entries in any `span`: false when the window is full, else the entry is recorded.
local function allow(list, now, span, max)
	local keep = {}
	for _, t in ipairs(list) do
		if now - t < span then keep[#keep + 1] = t end
	end
	for i = #list, 1, -1 do list[i] = nil end
	for i, t in ipairs(keep) do list[i] = t end
	if #list >= max then return false end
	list[#list + 1] = now
	return true
end

function L:data_in(handle, data, ip, port)
	if self.stopped or type(data) ~= "string" then return end
	ip = tostring(ip)
	if #data > M.MAX_DATAGRAM then data = data:sub(1, M.MAX_DATAGRAM) end
	local ok, items = pcall(pjlink.datagram, data)
	if not ok or type(items) ~= "table" or #items == 0 then
		self.counts.dropped = self.counts.dropped + 1
		self.log.debug("listener: datagram from %s:%s dropped (no projector item)", ip, tostring(port))
		return
	end
	local _, address = self:call("address")
	local _, mine = self:call("mac")
	mine = type(mine) == "string" and mine:lower() or nil
	local now = self:now()
	local share = self.bound and self.config.SHARE_UDP == true
	for _, item in ipairs(items) do
		self:item(item, ip, port, now, address, mine, handle)
		if share and CMDS[item.cmd] then
			self:call("forward", { cmd = item.cmd, value = item.value, mac = item.mac }, ip, port)
		end
	end
end

-- A datagram item the hub heard: the same acceptance as one heard here, and never forwarded again.
function L:forwarded(item, ip, port)
	if self.stopped or type(item) ~= "table" or not CMDS[item.cmd] or ip == nil then return false end
	local mac = item.mac ~= nil and pjlink.mac(item.mac) or nil
	if (item.cmd == "LKUP" or item.cmd == "ACKN") and not mac then return false end
	ip = tostring(ip)
	self.counts.forwarded = self.counts.forwarded + 1
	local _, address = self:call("address")
	local _, mine = self:call("mac")
	mine = type(mine) == "string" and mine:lower() or nil
	self:item({ cmd = item.cmd, value = tostring(item.value or ""), mac = mac }, ip, tonumber(port) or port,
		self:now(), address, mine, nil)
	return true
end

function L:item(item, ip, port, now, address, mine, handle)
	local cmd = item.cmd
	if not CMDS[cmd] then return end
	local mac = type(item.mac) == "string" and item.mac:lower() or nil
	if cmd == "ACKN" and mac then self:call("on_ackn", ip, mac, port, now) end
	local from_bound = address ~= nil and ip == address
	local carries = mine ~= nil and mac == mine and (cmd == "LKUP" or cmd == "ACKN")
	if from_bound or carries then
		local _, epoch = self:call("epoch")
		self.last = { at = now, cmd = cmd, ip = ip, epoch = epoch }
		self.seen[cmd] = now
		if not allow(self.window, now, M.WINDOW_MS, self.config.HINTS_PER_MIN or 10) then
			self.counts.limited = self.counts.limited + 1
			self.log.debug("listener: %s from %s over %d a minute: not a hint", cmd, ip,
				self.config.HINTS_PER_MIN or 10)
			return
		end
		self.counts.hints = self.counts.hints + 1
		self.log.debug("listener: %s from %s (handle %s): a hint", cmd, ip, tostring(handle))
		local dg = { cmd = cmd, value = item.value, mac = mac, ip = ip, port = port, at = now }
		self:call("on_hint", dg)
		-- The projector at another address (T1): the address module decides what to do with it.
		if carries and not from_bound then self:candidate(dg) end
		return
	end
	if (cmd == "LKUP" or cmd == "ACKN") and mac and self:armed() then
		if not allow(self.any_window, now, M.WINDOW_MS, self.config.LKUP_ANY_PER_MIN or 6) then
			self.counts.limited = self.counts.limited + 1
			self.log.debug("listener: %s from %s over %d a minute: not a candidate", cmd, ip,
				self.config.LKUP_ANY_PER_MIN or 6)
			return
		end
		self:candidate({ cmd = cmd, value = item.value, mac = mac, ip = ip, port = port, at = now })
		return
	end
	self.counts.dropped = self.counts.dropped + 1
	self.log.debug("listener: %s from %s:%s is not this projector's: dropped", cmd, ip, tostring(port))
end

-- A candidate for the address module: the datagram's fields, its sender as `address`, its kind as `source`.
function L:candidate(dg)
	local c = { cmd = dg.cmd, value = dg.value, mac = dg.mac, ip = dg.ip, port = dg.port, at = dg.at,
		address = dg.ip, source = dg.cmd == "ACKN" and "ackn" or "lkup" }
	self.counts.candidates = self.counts.candidates + 1
	self.log.debug("listener: %s from %s: a candidate", dg.cmd, dg.ip)
	self:call("on_candidate", c)
end

-- The search ---------------------------------------------------------------------------------

-- The searches of the last hour: a click's are in the list too, so they cost the automatic ones their turn.
function L:prune(now)
	local keep = {}
	for _, t in ipairs(self.searches) do
		if now - t < M.HOUR_MS then keep[#keep + 1] = t end
	end
	self.searches = keep
end

-- When a non-click search is next allowed (ms of the clock), or nil: now; and which limit that time is
-- the end of, "gap" or "hour" (the later of the two when both hold).
function L:search_next(now)
	local at, why = nil, nil
	local gap = self.config.FOLLOW_SEARCH_GAP_MS or 60000
	if self.last_auto and self.last_auto + gap > now then at, why = self.last_auto + gap, "gap" end
	local cap = self.config.SEARCHES_PER_HOUR or 12
	if #self.searches >= cap then
		local free = self.searches[#self.searches - cap + 1] + M.HOUR_MS
		if at == nil or free > at then at, why = free, "hour" end
	end
	return at, why
end

function L:search(owner)
	if self.stopped then return false, "stopped" end
	if not self:receiving() then return false, "not listening" end
	local name, click = classify(owner)
	local now = self:now()
	self:prune(now)
	if not click then
		local ready, why = self:search_next(now)
		if ready then
			self.counts.refused = self.counts.refused + 1
			self.log.debug("listener: a search for %s refused (%s): next at +%d s", name, why,
				math.ceil((ready - now) / 1000))
			return false, why, ready
		end
	end
	if not self:call("broadcast", M.SEARCH, M.PORT) then return false, "the broadcast failed" end
	self.searched = now
	self.searches[#self.searches + 1] = now
	if not click then self.last_auto = now end
	self.log.debug("listener: search for %s sent to UDP 4352", name)
	return true
end

-- Status ----------------------------------------------------------------------------------------

function L:status()
	local seen = {}
	for k, v in pairs(self.seen) do seen[k] = v end
	local last = self.last and { at = self.last.at, cmd = self.last.cmd, ip = self.last.ip, epoch = self.last.epoch }
	local role, hub = self:role()
	local now = self:now()
	self:prune(now)
	return {
		bound = self.bound, receiving = self:receiving(), role = role, hub = hub, err = self.err, last = last,
		seen = seen, retry_at = self.retry_at, hints = self.counts.hints, limited = self.counts.limited,
		dropped = self.counts.dropped, searched = self.searched, candidates = self.counts.candidates,
		forwarded = self.counts.forwarded, searches = #self.searches, search_next = self:search_next(now),
		refused = self.counts.refused, yielded = self.yielded,
	}
end

function L:stop()
	self:cancel_retry()
	if self.bound then self:call("destroy", M.PORT) end
	self.bound = false
	self.stopped = true
end

return M

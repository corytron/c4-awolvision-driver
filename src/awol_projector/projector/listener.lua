-- UDP 4352: the projector's datagrams and the search (docs/v1-design.md §4.14, §5.6, V18;
-- docs/edge-cases-projector.md A1, A5, S4, N8, rule 12; docs/edge-cases-control4.md X3, X4).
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
--   --      on_ackn = fn(ip, mac)                       every search reply (Find Projector, identity)
--   --    optional: epoch = fn(), on_status = fn(status) when bound or err changes
--   l:start()                        create(4352, "", true); on failure one more try per LISTEN_RETRY_MS
--   l:data_in(handle, data, ip, port)   from the global OnServerDataIn
--                                    (API 33_server_sockets/_5-OnServerDataIn.md: for UDP, the sender's
--                                    address and port)
--   l:search() -> true | false, why  one "%2SRCH" CR broadcast to port 4352
--   l:status() -> { bound, err, last = { at, cmd, ip, epoch } | nil, seen, retry_at, hints, limited,
--                   dropped, searched }
--   l:stop()
--
-- The rules:
-- * No delimiter: CreateServer then delivers each datagram as it arrives (_2-CreateServer.md), and
--   the projector's search reply has no terminator (08 R2.4). Each `%2…` item of a datagram is
--   parsed (pjlink.datagram); anything else is logged at debug and dropped, this controller's own
--   search echo included.
-- * A datagram is a hint that triggers a read, never a state (EP rule 12): an item from the bound
--   address, or an LKUP or ACKN carrying the MAC in use (the projector at another address, EP A1),
--   becomes on_hint, at most HINTS_PER_MIN a minute; every ACKN also goes to on_ackn.
-- * A failed bind (another driver holds the port: X3, or a second device of this driver: X4) is
--   reported in status() and the log and tried again every LISTEN_RETRY_MS. The port is never
--   fought over: nothing is destroyed but this object's own server.
-- * The search reply comes to port 4352 whatever the search's source port (08 R2.4), so OS 3.x's
--   ephemeral source port (the argument is 4.0+, _18-SendBroadcast.md) does not matter. Without the
--   listener bound no reply can be heard, so no search is sent (N8). The cap on the identity
--   check's searches (SRCH_MIN_GAP_MS) is identity.lua's; Find Projector's are a click each.
-- * Switch LISTEN_UDP = false: nothing is bound; status says so.
--
-- Persists nothing.

local pjlink = require("projector.pjlink")

local M = {}

M.PORT = 4352
M.SEARCH = "%2SRCH\r"
M.MAX_DATAGRAM = 1024   -- bytes parsed from one datagram; the projector's are under 30
M.WINDOW_MS = 60000     -- HINTS_PER_MIN's minute

local CMDS = { LKUP = true, POWR = true, INPT = true, ACKN = true }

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
		last = nil,
		seen = {},          -- cmd -> ms of the last one accepted
		window = {},        -- ms of each hint given in the last minute
		counts = { hints = 0, limited = 0, dropped = 0 },
		searched = nil,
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

function L:changed()
	local key = tostring(self.bound) .. "|" .. tostring(self.err)
	if key == self.reported then return end
	self.reported = key
	if type(self.ctx.on_status) == "function" then self:call("on_status", self:status()) end
end

function L:start()
	if self.stopped or self.bound or self.retry then return end
	if self.config.LISTEN_UDP == false then
		self.err = "switched off"
		self.log.info("listener: UDP 4352 not used (LISTEN_UDP off): polling only")
		return self:changed()
	end
	self:bind()
end

function L:bind()
	self.retry, self.retry_at = nil, nil
	local called, ok, err = self:call("create", M.PORT, "", true)
	if called and ok == true then
		self.bound, self.err = true, nil
		self.log.info("listener: listening on UDP 4352")
		return self:changed()
	end
	local ms = self.config.LISTEN_RETRY_MS or 3600000
	self.bound = false
	self.err = tostring(err or "the bind failed")
	self.log.warn("listener: UDP 4352 not bound (%s): polling only; trying again in %d min", self.err,
		math.floor(ms / 60000))
	self.retry_at = self:now() + ms
	self.retry = self.ctx.timer(ms, function()
		if self.stopped then return end
		self:bind()
	end)
	self:changed()
end

-- At most HINTS_PER_MIN hints in any minute.
function L:allow(now)
	local keep = {}
	for _, t in ipairs(self.window) do
		if now - t < M.WINDOW_MS then keep[#keep + 1] = t end
	end
	self.window = keep
	if #keep >= (self.config.HINTS_PER_MIN or 10) then return false end
	keep[#keep + 1] = now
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
	for _, item in ipairs(items) do
		self:item(item, ip, port, now, address, mine, handle)
	end
end

function L:item(item, ip, port, now, address, mine, handle)
	local cmd = item.cmd
	if not CMDS[cmd] then return end
	local mac = type(item.mac) == "string" and item.mac:lower() or nil
	if cmd == "ACKN" and mac then self:call("on_ackn", ip, mac) end
	local from_bound = address ~= nil and ip == address
	local carries = mine ~= nil and mac == mine and (cmd == "LKUP" or cmd == "ACKN")
	if not (from_bound or carries) then
		self.counts.dropped = self.counts.dropped + 1
		self.log.debug("listener: %s from %s:%s is not this projector's: dropped", cmd, ip, tostring(port))
		return
	end
	local _, epoch = self:call("epoch")
	self.last = { at = now, cmd = cmd, ip = ip, epoch = epoch }
	self.seen[cmd] = now
	if not self:allow(now) then
		self.counts.limited = self.counts.limited + 1
		self.log.debug("listener: %s from %s over %d a minute: not a hint", cmd, ip,
			self.config.HINTS_PER_MIN or 10)
		return
	end
	self.counts.hints = self.counts.hints + 1
	self.log.debug("listener: %s from %s (handle %s): a hint", cmd, ip, tostring(handle))
	self:call("on_hint", { cmd = cmd, value = item.value, mac = mac, ip = ip, port = port, at = now })
end

function L:search()
	if self.stopped then return false, "stopped" end
	if not self.bound then return false, "not listening" end
	if not self:call("broadcast", M.SEARCH, M.PORT) then return false, "the broadcast failed" end
	self.searched = self:now()
	self.log.debug("listener: search sent to UDP 4352")
	return true
end

function L:status()
	local seen = {}
	for k, v in pairs(self.seen) do seen[k] = v end
	local last = self.last and { at = self.last.at, cmd = self.last.cmd, ip = self.last.ip, epoch = self.last.epoch }
	return {
		bound = self.bound, err = self.err, last = last, seen = seen, retry_at = self.retry_at,
		hints = self.counts.hints, limited = self.counts.limited, dropped = self.counts.dropped,
		searched = self.searched,
	}
end

function L:stop()
	if self.retry then
		local t = self.retry
		self.retry = nil
		pcall(function() t:cancel() end)
	end
	if self.bound then self:call("destroy", M.PORT) end
	self.bound = false
	self.stopped = true
end

return M

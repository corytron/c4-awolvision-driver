-- common/tcp_tx.lua: the one place the driver touches a TCP socket
-- (docs/v1-design.md section 4.2, the steps of sections 5.1 and 5.3). It
-- knows no projector. Two shapes over the C4LuaTCPClient of
-- C4:CreateTCPClient(): a one-shot exchange (connect, an optional greeting,
-- one write, one reply line, close) and a kept link (connect once, then one
-- frame at a time). Every step has a deadline, and generation numbers keep
-- every callback of a closed or superseded connection, and every timer of a
-- step that is over, from acting.
--
--   local tx = tcp_tx.new({ client = fn() -> C4:CreateTCPClient(), timer = fn(ms, fn) -> { cancel },
--                           now = fn() -> ms, log = common.log, config = projector.config,
--                           collect = fn() -> collectgarbage("collect"), optional, #110 })
--   local run = tx:exchange(opts, done)   run:cancel(reason)
--   local link = tx:open(opts, on_open, on_closed)
--   link:send(bytes, { ms, max }, done)    link:is_open()    link:close(why)
--   tx:stop()           tcp_tx.invalidate()      tcp_tx.draining() -> n
--
-- A result (section 4.1's table, the fields this module knows): { outcome,
-- written, line, greeting, at, t = { connect, greeting, reply }, code, msg }.
-- `line` is the raw reply line with its terminator, for the codecs; `server`,
-- `op` and the parsed `reply` are the transport's to add. A `t` entry is the
-- time its step took, or had taken when the connection ended in it.
--
-- SDK (~/c4-tools/reference/docs-driverworks-api/source/includes/
-- 14_lua_tcp_client/): each client call names its page. None may be made
-- during OnDriverInit (_1-Overview.md): new() makes no C4 call, and the
-- driver starts no exchange or link before OnDriverLateInit. Persists
-- nothing; never connects twice in one connection, never writes after a
-- deadline, never logs a byte written or read (a line may carry a digest).

local M = {}

local generation = 0   -- bumped by M.invalidate(): every connection made before is dead
local live = {}        -- every connection whose client is not closed yet, of every tx
local draining = {}    -- every connection ended while its connect was pending, kept until that connect ends (#110)
local DRAIN_MS = 200000 -- default backstop of a drain: past Linux's 127 s of SYN retries (config CONNECT_DRAIN_MS)

local function nop() end
-- the callback a released client is left with: a wrapper of the client's callbacks passes it through as is
M.NOP = nop
local collecting = false   -- a collection is due (#110)
local NOLOG = { debug = nop, info = nop, warn = nop, error = nop }

-- A whole number from 1 to a day (a timer's ms, a line's max); `default` when not a number.
local function whole(v, default)
	v = tonumber(v) or default
	if v ~= v or v < 1 then return 1 end
	return math.floor(math.min(v, 86400000))
end

-- Blank: nothing left after stripping CR, LF, NUL and spaces (section 4.2).
local function blank(s)
	return (s:gsub("[\r\n%z ]", "")) == ""
end

-- The read rule over the receive buffer, as ReadUntil's function answers
-- (_13-ReadUntil.md): fulfilled, the bytes to remove from the front, the
-- value OnRead gets instead of the data; then whether a line is unfinished.
-- With `want`: the first line that is not blank, raw up to its first CR or
-- LF, or overflow past want.max bytes; blank lines are removed. Without (a
-- link at rest): any byte that is not blank.
local function scan(data, want)
	local pos = 1
	while true do
		local e = data:find("[\r\n]", pos)
		if not e then break end
		local piece = data:sub(pos, e)
		if not blank(piece) then
			if not want then return true, #data, { unexpected = true } end
			if e - pos > want.max then return true, e, { overflow = true } end
			return true, e, { line = piece }
		end
		pos = e + 1
	end
	local tail = data:sub(pos)
	if blank(tail) then return false, pos - 1, nil, false end
	if not want then return true, #data, { unexpected = true } end
	if #tail > want.max then return true, #data, { overflow = true } end
	return false, pos - 1, nil, true
end

local function where(conn)
	return tostring(conn.opts.host) .. ":" .. tostring(conn.opts.port)
end

local function alive(conn)
	return conn.state ~= "ended" and conn.epoch == generation and not conn.tx.stopped
end

-- #110: after its Close the driver keeps nothing of a client, and the client nothing of the driver: its callbacks
-- become no-ops (they held conn, which held the client), so the object can be destroyed once Director is done with
-- it (_1-Overview.md: a client cleans up its resources once it is no longer referenced).
local function release(conn)
	local client = conn.client
	draining[conn], conn.client, conn.reader = nil, nil, nil
	local h = conn.drain_timer
	conn.drain_timer = nil
	if h and type(h.cancel) == "function" then pcall(h.cancel, h) end
	if not client then return end
	for _, name in ipairs({ "OnConnect", "OnRead", "OnError", "OnDisconnect" }) do
		if type(client[name]) == "function" then pcall(client[name], client, nop) end
	end
	-- #110 (the house, build 116): Director frees a socket whose connect it never ended only when the client object is
	-- destroyed, so a client let go is collected soon, not whenever Lua's collector next runs (one second later, once
	-- for every client let go meanwhile; not inside the client's own callback, where it is still referenced).
	local collect = conn.tx.ctx.collect   -- the driver's: collectgarbage("collect")
	if collecting or type(collect) ~= "function" then return end
	collecting = true
	conn.tx.ctx.timer(1000, function()
		collecting = false
		pcall(collect)
	end)
end

-- _2-Close.md: closes the connection; flush false: queued writes are not sent.
local function close_client(conn, flush)
	local client = conn.client
	if not client then return end
	local ok, err = pcall(client.Close, client, flush == true)
	if not ok then conn.tx.log.warn("tcp_tx: Close failed: %s", tostring(err)) end
	release(conn)
end

-- #110: on the house's OS 3.4.3 a Close did not end a connect still pending: the socket stayed in SYN_SENT until the
-- kernel gave up (or connected later), and Director kept its descriptor for good, the driver having forgotten the
-- client and ignored its later callbacks. So a connection that ends while its connect is pending is closed as before
-- (_2-Close.md: that cancels it, and OnError follows), and also drains: the client stays referenced, its callbacks in
-- place, and the first of them to come (the cancel's OnError, the kernel's failure, or an OnConnect after all) closes
-- it again and lets it go; so does the backstop, should none come.
local function drain(conn)
	-- kept first: a cancel whose OnError ran inside Close would otherwise be released before it was kept
	draining[conn] = true
	local cfg = conn.tx.ctx.config
	local ms = whole(type(cfg) == "table" and cfg.CONNECT_DRAIN_MS or nil, DRAIN_MS)
	conn.drain_timer = conn.tx.ctx.timer(ms, function()
		conn.drain_timer = nil
		if not draining[conn] then return end
		conn.tx.log.debug("tcp_tx: %s: a connect still pending after %d ms: closed", where(conn), ms)
		close_client(conn, false)
	end)
	local client = conn.client
	local ok, err = pcall(client.Close, client, false)
	if not ok then conn.tx.log.warn("tcp_tx: Close failed: %s", tostring(err)) end
end

local function close_now(conn)
	if conn.closed then return end
	conn.closed, live[conn], conn.tx.conns[conn] = true, nil, nil
	if not conn.client then return end
	if conn.pending then return drain(conn) end
	close_client(conn, false)
end

-- A callback of a drained connection (the only kind whose callbacks are still in place once it is over): its connect
-- has ended, so it is closed again and let go. One that completed after all is closed at once: no connection of the
-- driver's is left open (the transport's own Close lines a PJLink one first). From the 1 ms timer under the switch
-- CLOSE_FROM_TIMER, as every other Close.
local later   -- below: the 1 ms timer's queue

local function stray(conn)
	if not conn.client then return end
	local cfg = conn.tx.ctx.config
	if type(cfg) == "table" and cfg.CLOSE_FROM_TIMER == true then return later(conn.tx, { stray = conn }) end
	-- flush: nothing of a caller's is queued on it; a line of the transport's may be
	close_client(conn, true)
end

-- Caller callbacks run from one 1 ms timer per tx, in order, each under
-- pcall, never inside a socket callback (section 4.2). A Close queued under
-- the switch CLOSE_FROM_TIMER runs whatever happened since.
local function flush(tx)
	local items = tx.queue
	tx.flush_timer, tx.queue = nil, {}
	for _, item in ipairs(items) do
		if item.close then
			close_now(item.close)
		elseif item.stray then
			if item.stray.client then close_client(item.stray, true) end
		elseif item.epoch == generation and not tx.stopped then
			local ok, err = pcall(item.fn, unpack(item.args, 1, item.n))
			if not ok then tx.log.error("tcp_tx: a callback failed: %s", tostring(err)) end
		end
	end
end

later = function(tx, item)
	tx.queue[#tx.queue + 1] = item
	if not tx.flush_timer then tx.flush_timer = tx.ctx.timer(1, function() flush(tx) end) end
end

local function call_later(conn, fn, ...)
	if type(fn) ~= "function" then return end
	later(conn.tx, { epoch = conn.epoch, fn = fn, args = { ... }, n = select("#", ...) })
end

local function close(conn)
	local config = conn.tx.ctx.config
	if conn.client and type(config) == "table" and config.CLOSE_FROM_TIMER == true then
		return later(conn.tx, { close = conn })
	end
	close_now(conn)
end

-- Each arm or disarm starts a new step: a timer of an earlier one that fires anyway does nothing.
local function disarm(conn)
	conn.step = conn.step + 1
	local h = conn.deadline
	conn.deadline = nil
	if h and type(h.cancel) == "function" then pcall(h.cancel, h) end
end

local function arm(conn, ms, on_fire)
	disarm(conn)
	local step = conn.step
	conn.deadline = conn.tx.ctx.timer(ms, function()
		if conn.step ~= step or not alive(conn) then return end
		conn.deadline = nil
		on_fire(conn)
	end)
end

-- Step times, for result.t: the step in progress ends, `next_name` begins.
local function lap(conn, next_name)
	local now = conn.tx.ctx.now()
	if conn.lap_name then conn.t[conn.lap_name] = now - conn.lap_at end
	conn.lap_name, conn.lap_at = next_name, now
end

local function result(tx, outcome, written, t, extra)
	extra = extra or {}
	return { outcome = outcome, written = written, at = tx.ctx.now(), t = t, line = extra.line,
		greeting = extra.greeting, code = extra.code, msg = extra.msg }
end

local function stop_conn(conn)
	conn.state = "ended"
	disarm(conn)
	close(conn)
end

-- The end of an exchange, or of a link that never opened: done or on_open.
local function finish(conn, outcome, extra)
	if conn.state == "ended" then return end
	lap(conn)
	stop_conn(conn)
	extra = extra or {}
	extra.greeting = conn.greeting
	local t = {}
	for k, v in pairs(conn.t) do t[k] = v end
	conn.tx.log.debug("tcp_tx: %s %s %s%s", conn.kind, where(conn), outcome, conn.written and " (written)" or "")
	call_later(conn, conn.kind == "exchange" and conn.done or conn.on_open,
		result(conn.tx, outcome, conn.written, t, extra))
end

-- The end of a link that opened: the waiting send (if any) gets
-- send_outcome, then on_closed(why, detail), once.
local function link_end(conn, why, send_outcome, extra)
	if conn.state == "ended" then return end
	local s = conn.send
	conn.send = nil
	stop_conn(conn)
	extra = extra or {}
	conn.tx.log.debug("tcp_tx: link %s closed: %s", where(conn), why)
	if s then
		call_later(conn, s.done, result(conn.tx, send_outcome, true, { reply = conn.tx.ctx.now() - s.at }, extra))
	end
	call_later(conn, conn.on_closed, why, extra.msg)
end

-- Any failure: an open link ends, anything else finishes.
local function fail(conn, outcome, extra)
	if conn.kind == "link" and conn.opened then return link_end(conn, outcome, outcome, extra) end
	finish(conn, outcome, extra)
end

-- One read request (_13-ReadUntil.md, with a function); _9-OnRead.md: the
-- next one is asked for from inside OnRead.
local function read(conn)
	local ok, err = pcall(conn.client.ReadUntil, conn.client, conn.reader)
	if not ok then fail(conn, "error", { msg = "ReadUntil: " .. tostring(err) }) end
end

-- Write has no page of its own: it appears in the example of _1-Overview.md.
-- One call, one line or frame. The bytes count as written even when it
-- raises: they may have gone.
local function write(conn, bytes)
	local ok, err = pcall(conn.client.Write, conn.client, bytes)
	return ok, not ok and "Write: " .. tostring(err) or nil
end

-- Exchange: write the line (if any), then await the reply (if asked for).
local function write_then_read(conn, bytes)
	if bytes ~= nil then
		conn.written = true
		local ok, err = write(conn, bytes)
		if not alive(conn) then return end
		if not ok then return finish(conn, "error", { msg = err }) end
	end
	local reply = conn.opts.reply
	if not reply then return finish(conn, "connected") end
	conn.state, conn.want, conn.partial = "reply", { max = whole(reply.max, 256) }, false
	lap(conn, "reply")
	arm(conn, whole(reply.ms, 5000), function(c) finish(c, "reply_timeout") end)
	read(conn)
end

local function on_connect(conn)
	if not alive(conn) or conn.state ~= "connecting" then return end
	disarm(conn)
	if conn.kind == "link" then
		lap(conn)
		conn.opened, conn.state, conn.want = true, "idle", nil
		call_later(conn, conn.on_open, result(conn.tx, "connected", false, { connect = conn.t.connect }))
		return read(conn)
	end
	local g = conn.opts.greeting
	if not g then
		lap(conn)
		return write_then_read(conn, conn.opts.write)
	end
	conn.state, conn.want = "greeting", { max = whole(g.max, 256) }
	lap(conn, "greeting")
	arm(conn, whole(g.ms, 3000), function(c) finish(c, "busy") end)
	read(conn)
end

local function link_read(conn, v)
	if conn.state == "waiting" and v.line then
		disarm(conn)
		local s = conn.send
		conn.send, conn.state, conn.want = nil, "idle", nil
		call_later(conn, s.done, result(conn.tx, "replied", true, { reply = conn.tx.ctx.now() - s.at },
			{ line = v.line }))
		return read(conn)
	end
	if conn.state == "waiting" and v.overflow then return link_end(conn, "overflow", "overflow") end
	-- Bytes while no send waits: a late reply is never taken for the next frame's.
	link_end(conn, "unexpected_data", "error")
end

local function on_read(conn, data)
	if not alive(conn) then return end
	-- The reader's verdict: OnRead's replacement data, or as the reader left
	-- it should Director pass the bytes instead.
	local v = (type(data) == "table" and data) or conn.verdict or { line = tostring(data) }
	conn.verdict = nil
	if conn.kind == "link" then return link_read(conn, v) end
	if conn.state ~= "greeting" and conn.state ~= "reply" then return end
	disarm(conn)
	lap(conn)
	if v.overflow then return finish(conn, "overflow") end
	if not v.line then return finish(conn, "error", { msg = "unexpected read" }) end
	if conn.state == "reply" then return finish(conn, "replied", { line = v.line }) end
	-- The greeting decides here, and its bytes are written in this callback:
	-- no connection ever waits on the driver (section 4.2).
	conn.greeting = v.line
	local ok, bytes, reason = pcall(conn.opts.greeting.on_line, v.line)
	if not alive(conn) then return end
	if not ok then return finish(conn, "error", { msg = "on_line: " .. tostring(bytes) }) end
	if type(bytes) ~= "string" or bytes == "" then
		return finish(conn, type(reason) == "string" and reason or "error")
	end
	write_then_read(conn, bytes)
end

-- OnError and OnDisconnect. Before OnConnect: 111 is refused (HOUSE, the Hue
-- project's bridge/sweep.lua on OS 3.4.2), anything else unreachable (no
-- other code is relied on). After it: an OnError is error; an OnDisconnect,
-- whatever its arguments, is a close: greeting_closed, no_reply (nothing
-- after the write) or reply_closed (part of a line), or a link's end.
local function on_failure(conn, closed, code, msg)
	if not alive(conn) then return end
	local n = tonumber(code)
	local extra = { code = (n and n ~= 0) and n or nil, msg = (msg ~= nil and msg ~= "") and tostring(msg) or nil }
	local state = conn.state
	if state == "connecting" then return finish(conn, n == 111 and "refused" or "unreachable", extra) end
	if not closed then return fail(conn, "error", extra) end
	if conn.kind == "link" then return link_end(conn, "disconnected", "reply_closed", extra) end
	if state == "greeting" then return finish(conn, "greeting_closed", extra) end
	if state == "reply" then return finish(conn, conn.partial and "reply_closed" or "no_reply", extra) end
	finish(conn, "error", extra)
end

local function check(o, kind)
	if type(o.host) ~= "string" or o.host == "" then return "no host" end
	local port = tonumber(o.port)
	if not port or port < 1 or port > 65535 or port % 1 ~= 0 then return "no port" end
	if kind == "link" then return nil end
	if o.greeting ~= nil and (type(o.greeting) ~= "table" or type(o.greeting.on_line) ~= "function") then
		return "greeting needs on_line"
	end
	if o.write ~= nil and (type(o.write) ~= "string" or o.write == "") then return "write is not bytes" end
	if o.reply ~= nil and type(o.reply) ~= "table" then return "reply is not a table" end
	return nil
end

-- Create the client, set its callbacks and option, arm the deadline, connect.
local function start(conn)
	local tx, o = conn.tx, conn.opts
	live[conn], tx.conns[conn] = true, true
	lap(conn, "connect")
	local bad = check(o, conn.kind)
	if bad then return finish(conn, "error", { msg = bad }) end
	local ok, client = pcall(tx.ctx.client)   -- C4:CreateTCPClient(), _1-Overview.md
	if not ok or client == nil then return finish(conn, "error", { msg = "no client: " .. tostring(client) }) end
	conn.client = client
	conn.reader = function(data)
		if type(data) ~= "string" or not alive(conn) then return false, 0 end
		local done, n, verdict, partial = scan(data, conn.want)
		if done then conn.verdict = verdict else conn.partial = partial end
		return done, n, verdict
	end
	local set_ok, err = pcall(function()
		-- A connection that is over closes its client at any callback still to come (#110: none is ignored).
		client:OnConnect(function()                                    -- _6-OnConnect.md
			conn.pending = false
			if conn.closed then return stray(conn) end
			on_connect(conn)
		end)
		client:OnRead(function(_, data) on_read(conn, data) end)       -- _9-OnRead.md
		client:OnError(function(_, code, msg)                          -- _8-OnError.md
			conn.pending = false
			if conn.closed then return stray(conn) end
			on_failure(conn, false, code, msg)
		end)
		client:OnDisconnect(function(_, code, msg)                     -- _7-OnDisconnect.md
			conn.pending = false
			if conn.closed then return stray(conn) end
			on_failure(conn, true, code, msg)
		end)
		-- _11-Option.md: nodelay before Connect, so a frame leaves in one segment.
		if o.nodelay and client:Option("nodelay", true) == nil then
			tx.log.warn("tcp_tx: %s: the nodelay option was refused", where(conn))
		end
	end)
	if not set_ok then return finish(conn, "error", { msg = tostring(err) }) end
	conn.state = "connecting"
	arm(conn, whole(o.connect_ms, 3000), function(c) finish(c, "connect_timeout") end)
	-- _3-Connect.md: the client, or nil (a connect already in progress, or an error).
	conn.pending = true
	local c_ok, ret = pcall(client.Connect, client, o.host, tonumber(o.port))
	if not c_ok or ret == nil then conn.pending = false end   -- no connect under way: a Close ends it
	if conn.state ~= "connecting" then return end
	if not c_ok then return finish(conn, "error", { msg = "Connect: " .. tostring(ret) }) end
	if ret == nil then finish(conn, "error", { msg = "Connect returned nil" }) end
end

local Run = {}
Run.__index = Run

-- Ends the exchange as cancelled (msg = reason); nothing once it has ended.
function Run:cancel(reason)
	if alive(self.conn) then finish(self.conn, "cancelled", { msg = reason and tostring(reason) or nil }) end
end

local Link = {}
Link.__index = Link

function Link:is_open()
	return alive(self.conn) and self.conn.opened == true
end

-- One frame; done(result) once. "error" (from the timer) when a send is
-- pending or the link is not open.
function Link:send(bytes, opts, done)
	local conn = self.conn
	local tx = conn.tx
	if tx.stopped or conn.epoch ~= generation then return end
	local refusal = (type(bytes) ~= "string" or bytes == "") and "nothing to send"
		or (conn.state == "waiting" and "a send is pending")
		or (conn.state == "ended" and "the link is closed")
		or (conn.state ~= "idle" and "the link is not open")
	if refusal then return call_later(conn, done, result(tx, "error", false, {}, { msg = refusal })) end
	opts = opts or {}
	local s = { done = done, at = tx.ctx.now() }
	conn.send, conn.state, conn.want, conn.partial = s, "waiting", { max = whole(opts.max, 256) }, false
	arm(conn, whole(opts.ms, 3000), function(c) link_end(c, "reply_timeout", "reply_timeout") end)
	local ok, err = write(conn, bytes)
	if not ok and conn.send == s and alive(conn) then link_end(conn, "error", "error", { msg = err }) end
end

-- Closes the link: a waiting send ends cancelled, then on_closed(why). A
-- link still connecting reports cancelled through on_open instead.
function Link:close(why)
	local conn = self.conn
	if not alive(conn) then return end
	why = why and tostring(why) or "closed"
	if conn.opened then return link_end(conn, why, "cancelled", { msg = why }) end
	finish(conn, "cancelled", { msg = why })
end

local Tx = {}
Tx.__index = Tx

function M.new(ctx)
	assert(type(ctx) == "table", "tcp_tx.new: a ctx table is needed")
	for _, name in ipairs({ "client", "timer", "now" }) do
		assert(type(ctx[name]) == "function", "tcp_tx.new: ctx." .. name .. " must be a function")
	end
	return setmetatable({ ctx = ctx, log = ctx.log or NOLOG, conns = {}, queue = {}, stopped = false }, Tx)
end

-- A new connection of `kind`, started unless the tx has stopped.
local function create(tx, kind, opts, class, fields)
	local conn = { tx = tx, kind = kind, opts = type(opts) == "table" and opts or {}, epoch = generation,
		state = "new", step = 0, t = {}, written = false }
	for k, v in pairs(fields) do conn[k] = v end
	if tx.stopped then conn.state = "ended" else start(conn) end
	return setmetatable({ conn = conn }, class)
end

-- One exchange (section 5.1): opts = { host, port, connect_ms, nodelay,
-- greeting = nil | { ms, max, on_line = fn(line) -> bytes | nil, reason },
-- write = nil | bytes (written in OnConnect when there is no greeting),
-- reply = nil | { ms, max } }. done(result) once, from a 1 ms timer.
function Tx:exchange(opts, done)
	return create(self, "exchange", opts, Run, { done = done })
end

-- A kept link (section 5.3): opts = { host, port, connect_ms, nodelay }.
-- on_open(result) once: "connected" or the connect's failure. on_closed(why,
-- detail) once, for a link that opened, when it ends: "reply_timeout",
-- "disconnected", "error", "unexpected_data", "overflow" or close's why.
function Tx:open(opts, on_open, on_closed)
	return create(self, "link", opts, Link, { on_open = on_open, on_closed = on_closed })
end

-- Ends every connection of a set at once, with no callback.
local function silence(set)
	local list = {}
	for conn in pairs(set) do list[#list + 1] = conn end
	for _, conn in ipairs(list) do
		conn.state = "ended"
		disarm(conn)
		close_now(conn)
	end
end

-- Ends this tx: every connection closed (a connect still pending drains, #110), no callback of it ever runs again.
function Tx:stop()
	if self.stopped then return end
	self.stopped = true
	silence(self.conns)
	local h = self.flush_timer
	self.flush_timer, self.queue = nil, {}
	if h and type(h.cancel) == "function" then pcall(h.cancel, h) end
end

-- OnDriverDestroyed: every run and link of every tx closed, their callbacks
-- no-ops (a connect still pending drains, #110). Connections made afterwards work as usual.
function M.invalidate()
	generation = generation + 1
	silence(live)
end

-- How many connections drain: ended while their connect was pending, closed when it ends (#110).
function M.draining()
	local n = 0
	for _ in pairs(draining) do n = n + 1 end
	return n
end

return M

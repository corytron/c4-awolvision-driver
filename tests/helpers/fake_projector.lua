-- The fake AWOL Vision LTV-3500 Pro of the busted specs: the Lua twin of the
-- Python fake (tools/fakepj/model.py, its servers in tools/fakepj/), built to
-- docs/fake-projector-design.md §7.5 and held to the same rules (PW, AV, ST,
-- ID, PJ, PU, K, WL and the faults of §5, cited below by id) by the same
-- profiles and 4660 table (tests/fixtures/fake_projector.json) and the same
-- scenarios (tests/fixtures/projector_scenarios.json, which
-- tests/spec/projector_scenarios_spec.lua runs against this fake). Where the
-- firmware re-read (docs/research/08-firmware-reread.md, cited "08") differs
-- from the design, 08 wins, through the profile's switches: the `fixed`
-- profile keeps the design's values. Test tooling: it ships in no package,
-- opens no socket, sends no packet. Time is fake: the fake runtime's clock
-- once attached, else its own.
--
--   local fake_projector = require("helpers.fake_projector")
--   local pj = fake_projector.new(opts)
--     opts.profile     "ltv3500pro" (default), "fixed", "round_timing" (ltv3500pro on the first design's
--                      round timeline, no dialog), "k01_late" (ltv3500pro whose 4660 comes up 132 s after
--                      the wake, PJLink alone before: after every window a driver waits in), "other_model",
--                      "other_line", "other_brand" (a standard Class 2 projector of another brand), "imitator"
--                      (a host that passes for an LTV, address-follow DS21)
--     opts.set         dotted overrides on top of the profile (§1.8), e.g.
--                      { ["settings.notify_ip"] = "10.0.2.10", ["switches.wol.from_off"] = true };
--                      fake_projector.NULL stands for JSON null
--     opts.start       "on", "standby" or "off" (PW1; default the profile's start.power)
--     opts.host        the projector's address, 10.0.2.160
--     opts.controller  the controller's address, 10.0.2.10: where a search reply goes, and where a
--                      notification is delivered when settings.notify_ip names it
--     opts.id          the log's `pj`, "pj1"
--     opts.fixture     the fixture's path, or its decoded table (specs of the loader)
--     opts.wol_ports   the Wake-on-LAN ports, { 9, 7, 8096 } (the bridge's routes, §7.6)
--     opts.also_at     a dual-homed projector (address-follow DS18, FW13, FW25, FM6): { [host] = { arp_mac =
--                      "..." } }, further addresses the one unit answers at; arp_mac is the MAC the
--                      controller's ARP table learns there (default the wired MAC, identity.mac), and the
--                      search reply still reports the wired MAC
--     opts.arp_mac     the primary address's ARP MAC (default identity.mac)
--     opts.arp_standby true: the NIC answers ARP in standby and off too (default false, ASSUMED: H7)
--     opts.seed        the seed of the search delay's range (udp.srch_delay_ms = [lo, hi]), a number
--
--   pj:attach(fake [, c4])   fake.set_net_transport(pj); the fake then runs on the clock of c4, by
--                      default the runtime current then (_G.C4). Without it, pj runs on its own
--                      clock, from 0, moved by pj:advance(ms) (a runner that drives the transport)
--   pj:rebind(new_c4, old_c4)   the transport's optional method fake.restart calls: the unit attached to
--                      the old runtime goes on, on the clock of the new one (net:rebind does it for every
--                      unit); a spec need not call it
--   pj:key(name [, repeat])  the remote (§1.6): power, up, down, left, right, ok, back, menu, settings,
--                      home, input, vol_up, vol_down, mute, pick_hdmi1, pick_hdmi2, pick_hdmi3, pick_av
--   pj:event(name [, args])  §1.6's events, args by name: mains_off, mains_on, firmware_update {sver,
--                      reset}, factory_reset, connectivity_change {down_s}, signal {source, timing},
--                      foreground {app}, replace_unit {mac, settings, <identity fields>}, address
--                      {host, down_s, notify} (PW13: with only a host the move is instant and silent; with
--                      down_s or notify the link is down for down_s, default 0, and comes back at the new
--                      host as a network-up whose notifications udp.lkup_on_address_change and notify
--                      (default true) allow), advance {s}
--   pj:set(path, value); pj:get(path)   §6.2's set (settings, AV fields, power as PW12, identity,
--                      signal, switches.*, timing.*, k01_queries.*) and a dotted path of state()
--   pj:profile(name [, set])   another profile in force (POST /profile), state kept
--   pj:fault(kind [, opts])    §5; opts.server, opts.count, opts.match and the kind's parameters,
--                      flat or under opts.params; returns the record { id, kind, server, count, used,
--                      match, params }. pj:clear([kind]) -> how many cleared; pj:faults() the live ones
--   pj:state()         §1.1 (settings.password as password_set), profile, switches, clock_s
--   pj:log(filter); pj:count(filter); pj:actions([since]); pj:mark(label) -> seq
--                      a filter names log fields (§6.4) that must be equal, plus since (a seq) and n
--                      (the last n); actions are { seq, t_ms, channel, conn, action }
--   pj:notifications([since]) -> the notification payloads sent (with their CR), oldest first
--   pj:advance(ms); pj:now_ms(); pj:reset()
--   pj:wol_in(data) -> verdict, reason (WL2, WL3: what one datagram to a Wake-on-LAN port does)
--   pj:inject_datagram(from_host, data [, from_port])   a datagram from any host to the controller's UDP
--                      4352, as a forged %2LKUP or %2ACKN arrives (PU8); the fake does not take part
--   pj:answers_at(host) -> bool; pj:arp(host) -> the MAC the controller's ARP table would learn for that
--                      address, nil when this unit does not answer there (off, standby, mains off, link
--                      down); the optional transport method the fake runtime's ARP model asks (tests/
--                      helpers/fake_c4.lua, fake.arp)
--   fake_projector.network({ pj1, pj2, ... }) -> a transport over several projectors (ID4): connects and
--                      datagrams go to the unit that answers at the host named, a broadcast reaches every
--                      unit, a host no unit answers at stays silent; the same methods as one projector
--                      (attach, advance, now_ms, next_due, take_due, tcp_*, udp_*, arp) and net:unit(i)
--   fake_projector.md5_hex(text), fake_projector.magic_packet(mac), fake_projector.resolve(...)
--
-- The transport (§7.5), what the fake runtime's hook calls:
--   tcp_connect({id, host, port}), tcp_send(id, data), tcp_close(id), udp_send(host, port, data,
--   opts), udp_listen(port), udp_unlisten(port), next_due(), take_due(now_ms); events
--   { at_ms, kind = "connected" | "refused" | "data" | "closed" | "reset" | "datagram", id, data,
--   port, from_host, from_port }.
--
-- Where Linux decides in Python, this fake decides by rule (§7.5):
--   * A port in `silent` mode gives no event at all (the runtime's own connect timeout decides).
--   * A write is one segment. A server reads what has arrived at the end of the millisecond in which
--     it arrived (after every call made at that millisecond, before the next event is taken), so two
--     tcp_send calls at the same fake millisecond with no event between them are one segment (the
--     K3 trap) and one read.
--   * PJ5: bytes that arrived before the server read the first line are dropped with it (logged rx
--     verdict=discarded, then a FIN); bytes that arrive after it are unread at the close: an RST.
--   * The holder (§5) is a client inside the fake on the same FIFO as everyone else.
-- The settling PR of 2026-12-03 (the hardware session, issue #30; PW14, PW15, PW6, §8.5), the same names and
-- behaviour as the Python model's: the power key (the remote's, 4660's Power_Off) first raises a dialog
-- (power_off.dialog: foreground `dialog`, INPT ? reads ERR3, every port still serves, a countdown of
-- timing.to_standby.dialog_s) and an OK during it (Android's enter, 4660's U004; also dpad_center with
-- power_off.ok_keys = enter_center) ends the countdown early; it is modal (other keys, source sets and the
-- foreground changes do nothing under it, volume and mute keys act); POWR 0 raises none. A boot has the offsets
-- network_s (the card answers: ARP), notify_s (the PJLink service's notifications), listen_s and accept_s
-- (PJLink), k01_after_s (4660 later) and picture_s; a resume sends %2POWR=1 as well as %2LKUP= while
-- notify.powr_at_resume; the unit answers ARP until its shutdown is done. The profile `round_timing` is the
-- first design's round timeline with no dialog, for specs of rules that only need a short power change.
-- Effects happen when a line or chunk is read, as the Python model applies them in pjlink_line and
-- k01_chunk; the reply follows after its delay (or first, for "reply_first", then the delay).
--
-- Deviations from the Python servers, by construction: the backlog of 50 is a count, not a kernel
-- queue; a connection the port drops while `silent` never connects later (no SYN retries); peers are
-- the controller's address with invented ports.

local json = require("dkjson")

local M = {}

M.FIXTURE = "tests/fixtures/fake_projector.json"
M.HOST = "10.0.2.160"
M.CONTROLLER = "10.0.2.10"
M.WOL_PORTS = { 9, 7, 8096 }
M.PJLINK_PORT = 4352
M.K01_PORT = 4660
M.UDP_PORT = 4352
M.BACKLOG = 50       -- PJ2
M.LEAK_MAX = 256     -- PJ4 housekeeping
M.CHUNK = 100        -- K3
M.LINE_READ = 8192   -- PJ5
M.LOG_MAX = 20000    -- §6.4

local NULL = setmetatable({}, { __tostring = function() return "null" end })
M.NULL = NULL

-- §1.7, completed by 08's table: every switch, its default first, then its other values; "number"
-- and "string" stand for any value of that type, NULL for null. A fixture switch not listed here is
-- refused, so the two fakes cannot drift apart silently.
local SWITCHES = {
	["standby.ports"] = { "silent", "refused" },
	["off.ports"] = { "silent", "refused" },
	["wol.from_standby"] = { true, false },
	["wol.from_off"] = { true, false },
	["wol.rearm_at_network_up"] = { true, false },
	["mains.after"] = { "off", "boot" },
	["pjlink.sessions"] = { "one_line", "kept" },
	["pjlink.session_idle_s"] = { NULL, "number" },
	["pjlink.errors"] = { "silent", "spec" },
	["pjlink.powr_query"] = { "always_1", "state" },
	["pjlink.reply_class"] = { "research", "echo", "firmware" },
	["pjlink.command_case"] = { "exact", "insensitive" },
	["pjlink.header"] = { "strict", "loose" },
	["pjlink.undescribed_param"] = { "close", "err2" },
	["pjlink.avmt_initial"] = { "30", "string" },
	["pjlink.close_on_eof"] = { false, true },
	["pjlink.seed_case"] = { "lower", "upper" },
	["pjlink.auth_timeout_s"] = { 30, "number", NULL },
	["pjlink.ires_unavailable"] = { "null", "string" },
	["pjlink.restart_on_connectivity"] = { "noop", "restart" },
	["pjlink.rcnc_terminator"] = { "\r", "\r\r" },
	["pjlink.svol_reply"] = { "ok", "none" },
	["pjlink.malformed_with_password"] = { "erra", "server_dies" },
	["input.from_android"] = { "switches", "ignored" },
	["input.boot_stale_source"] = { false, true },
	["udp.srch_reply_to"] = { "source", "4352" },
	["udp.srch_delay_ms"] = { 0, "number", "range" },
	["udp.lkup_on_address_change"] = { true, false },
	["udp.srch_filtered"] = { false, true },
	["udp.mac_case"] = { "lower", "upper" },
	["udp.ackn_terminator"] = { "\r", "" },
	["udp.notify_from"] = { "ephemeral", "4352" },
	["notify.at_resume"] = { true, false },
	["notify.powr_at_resume"] = { true, false },
	["notify.inpt_on_return"] = { true, false },
	["notify.inpt_same_source"] = { false, true },
	["notify.lkup_each_network_up"] = { true, false },
	["notify.powr_once_per_process"] = { false, true },
	["notify.inpt_needs_boot_after_enable"] = { false, true },
	["k01.enabled"] = { true, false },
	["k01.wildcard"] = { "strict", "prefix" },
	["k01.out_of_range"] = { "nak", "clamp", "ignore" },
	["k01.query_ack"] = { "none", "before" },
	["k01.key202"] = { "none", "standby", "toggle" },
	["k01.idle_timeout_s"] = { NULL, "number" },
	["k01.accept_pause_ms"] = { 0, "number" },
	["k01.ack_before_effect"] = { false, true },
	["k01.ack_volume"] = { true, false },
	["power_off.dialog"] = { true, false },
	["power_off.ok_keys"] = { "enter_center", "enter" },
	["mute.shared"] = { true, false },
	["avmt10.unmutes"] = { false, true },
	["volume.reachable_while_muted"] = { true, false },
	["av.laser_after_source_change"] = { "keep", "on" },
	["av.laser_after_resume"] = { "on", "keep" },
	["volume.max"] = { 100, "number" },
	["volume.step"] = { 1, "number" },
}
M.SWITCHES = SWITCHES

-- Switches whose value is a port number or a code in text: a number given for them is its text.
local TEXT_SWITCHES = { ["udp.srch_reply_to"] = true, ["udp.notify_from"] = true, ["pjlink.avmt_initial"] = true }

local SECTIONS = { "identity", "settings", "factory", "start", "timing", "switches", "k01_queries" }

local SOURCE_CODE = { hdmi1 = "31", hdmi2 = "32", hdmi3 = "33", av = "34" }        -- AV1
local CODE_SOURCE = { ["31"] = "hdmi1", ["32"] = "hdmi2", ["33"] = "hdmi3", ["34"] = "av" }
local RCNC_KEYS = { [0] = "up", "down", "left", "right", "dpad_center", "back", "menu", "settings", "home" }
local REMOTE_KEYS = {
	power = "power", up = "up", down = "down", left = "left", right = "right", ok = "dpad_center",
	back = "back", menu = "menu", settings = "settings", home = "home", input = "input",
	vol_up = "vol_up", vol_down = "vol_down", mute = "mute",
}
local PICKS = { pick_hdmi1 = "hdmi1", pick_hdmi2 = "hdmi2", pick_hdmi3 = "hdmi3", pick_av = "av" }
-- PW15: the keys an Android dialog does not take (the window manager acts on them whatever is in front), and
-- the keys that confirm the power-off dialog per power_off.ok_keys (enter UNIT, 4660 U004; dpad_center ASSUMED).
local GLOBAL_KEYS = { power = true, key202 = true, mute = true, vol_up = true, vol_down = true }
local DIALOG_OK_KEYS = { enter = { enter = true }, enter_center = { enter = true, dpad_center = true } }
local AVMT_CODES = { ["10"] = true, ["11"] = true, ["20"] = true, ["21"] = true, ["30"] = true, ["31"] = true }
local FW_CLASS1 = { AVMT = true, NAME = true, INF1 = true, INF2 = true, INFO = true, CLSS = true }   -- 08 R2.2
local FW_CLASS2 = { SVER = true, IRES = true, RRES = true, RCNC = true, SVOL = true }
local JUMP_POWERS = { on = true, standby = true, off = true, mains_off = true }   -- PW12
local AV_FIELDS = {
	source = "string", foreground = "string", laser = "boolean", avmt_stored = "string", volume = "number",
	muted = "boolean", picture_mode = "number", sdr_mode = "number", hdr_mode = "number", wol_armed = "boolean",
}
local SERVER_OF = { pjlink = "pjlink", k01 = "k01", wol = "wol", remote = "control", control = "control",
	model = "model", udp = "udp" }
local ACK, NAK = "k01y\r", "k01n\r"                                   -- K6
local GREETING_OPEN, ERRA = "PJLINK 0 \r", "PJLINK ERRA\r"          -- PJ9, PJ10
local TEMPERATURE = 40   -- what a stand-in query template's {temperature} reads (the Python model's)
local UNDESCRIBED = {}   -- a handler's answer for a parameter it does not take (PJ15)
local NO_REPLY = {}      -- a handler's answer that acts and sends nothing (08 R2.2: SVOL)

-- §5, as tools/fakepj/faults.py has it: the servers a kind acts on, its parameters and their
-- defaults, and what one use of its count is.
local FAULTS = {
	holder = { servers = { "pjlink" }, unit = "connection",
		params = { hold_s = 30, gap_s = 0.1, ["repeat"] = NULL, ends_with = "close" } },
	wedged = { servers = { "pjlink" }, unit = "connection", params = {} },
	greeting_delay = { servers = { "pjlink" }, unit = "connection", params = { ms = 3000 } },
	reply_delay = { servers = { "pjlink", "k01" }, unit = "command", params = { ms = 8000, phase = "after_action" } },
	lose_reply = { servers = { "pjlink", "k01" }, unit = "command", params = { ["then"] = NULL, hold_s = 30 } },
	reset_mid_reply = { servers = { "pjlink", "k01" }, unit = "command", params = { bytes = NULL } },
	boot_silent = { servers = { "pjlink", "k01" }, unit = "boot", params = { s = 10, ["then"] = "serve" } },
	boot_hang = { servers = { "model" }, unit = "model", params = {} },
	slow_boot = { servers = { "model" }, unit = "model", params = { factor = 3 } },
	hung = { servers = { "pjlink", "k01" }, unit = "port", params = {} },
	refuse = { servers = { "pjlink", "k01" }, unit = "port", params = {} },
	blackhole = { servers = { "pjlink", "k01" }, unit = "port", params = {} },
	ui_busy = { servers = { "model" }, unit = "model", params = { ms = 2000 } },
	k01_close = { servers = { "k01" }, unit = "instant", params = {} },
	udp_drop = { servers = { "udp" }, unit = "datagram", params = { what = "notify" } },
	wol_ignore = { servers = { "wol" }, unit = "packet", params = {} },
}
local FAULT_CHOICES = {
	reply_delay = { phase = { after_action = true, before_action = true } },
	boot_silent = { ["then"] = { serve = true, reset = true } },
	udp_drop = { what = { notify = true, ackn = true, all = true } },
}
local LOSE_THEN = { pjlink = { fin = true, rst = true, hold = true }, k01 = { keep = true, fin = true, rst = true } }
M.FAULTS = FAULTS

-- Helpers ------------------------------------------------------------------

local function copy(v)
	if type(v) ~= "table" or v == NULL then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = copy(x) end
	return out
end

-- A copy with NULL turned into nil, for what the fake hands out (state(), records).
local function plain(v)
	if v == NULL then return nil end
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = plain(x) end
	return out
end

local function val(v)
	if v == NULL then return nil end
	return v
end

local function type_of(v)
	if v == NULL then return "null" end
	return type(v)
end

local function sorted_keys(t)
	local out = {}
	for k in pairs(t) do out[#out + 1] = k end
	table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
	return out
end

-- §6.4's escaping, as tools/fakepj/log.py's escape(): printable ASCII as is, CR \r, LF \n, a
-- backslash \\, anything else \xNN.
local function escape(s)
	if s == nil then return nil end
	return (s:gsub(".", function(c)
		local b = c:byte()
		if c == "\r" then return "\\r" end
		if c == "\n" then return "\\n" end
		if c == "\\" then return "\\\\" end
		if b >= 32 and b <= 126 then return c end
		return string.format("\\x%02x", b)
	end))
end
M.escape = escape

local function split_path(path)
	local parts = {}
	for part in tostring(path):gmatch("[^%.]+") do parts[#parts + 1] = part end
	return parts
end

local function sorted_insert(list, item, key)
	local i = #list
	while i >= 1 and (list[i][key] > item[key] or (list[i][key] == item[key] and list[i].seq > item.seq)) do
		i = i - 1
	end
	table.insert(list, i + 1, item)
end

-- "00:00:5e:00:53:01", "00-00-5E-00-53-01" or "00005e005301" -> 6 bytes, or nil.
local function mac_bytes(mac)
	local hex = tostring(mac or ""):lower()
	if hex:match("^%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x$") then
		hex = hex:gsub("[:%-]", "")
	end
	if not hex:match("^" .. string.rep("%x", 12) .. "$") then return nil end
	return (hex:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end))
end
M.mac_bytes = mac_bytes

local function mac_text(mac, case)
	local raw = assert(mac_bytes(mac), "fake_projector: not a MAC address: " .. tostring(mac))
	local text = raw:gsub(".", function(c) return string.format("%02x:", c:byte()) end):sub(1, -2)
	return case == "upper" and text:upper() or text
end

-- WL2: six FF bytes, then the MAC sixteen times.
function M.magic_packet(mac)
	return string.rep("\255", 6) .. string.rep(assert(mac_bytes(mac), "fake_projector: not a MAC address"), 16)
end

-- WL2: the MACs (6 bytes each) of every magic sequence in a datagram, anywhere in it.
local function magic_macs(data)
	local found, seen = {}, {}
	local sync = string.rep("\255", 6)
	local i = data:find(sync, 1, true)
	while i do
		local body = data:sub(i + 6, i + 101)
		local mac = body:sub(1, 6)
		if #body == 96 and body == string.rep(mac, 16) and not seen[mac] then
			seen[mac] = true
			found[#found + 1] = mac
		end
		i = data:find(sync, i + 1, true)
	end
	return found
end

-- MD5 (RFC 1321) in Lua 5.1 arithmetic, for PJ10's digest: 32-bit words as numbers.
local TWO32 = 4294967296
local AND4 = {}
for a = 0, 15 do
	for b = 0, 15 do
		local r, bit, x, y = 0, 1, a, b
		for _ = 1, 4 do
			if x % 2 == 1 and y % 2 == 1 then r = r + bit end
			x, y, bit = (x - x % 2) / 2, (y - y % 2) / 2, bit * 2
		end
		AND4[a * 16 + b] = r
	end
end

local function band(x, y)
	local r, m = 0, 1
	for _ = 1, 8 do
		local a, b = x % 16, y % 16
		r = r + AND4[a * 16 + b] * m
		x, y, m = (x - a) / 16, (y - b) / 16, m * 16
	end
	return r
end
local function bxor(x, y) return x + y - 2 * band(x, y) end
local function bor(x, y) return x + y - band(x, y) end
local function bnot(x) return TWO32 - 1 - x end
local function lrot(x, n)
	local hi = x * 2 ^ n
	return hi % TWO32 + math.floor(hi / TWO32)
end

local MD5_S = { 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 5, 9, 14, 20, 5, 9, 14, 20,
	5, 9, 14, 20, 5, 9, 14, 20, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
	6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21 }
local MD5_K = {}
for i = 0, 63 do MD5_K[i] = math.floor(math.abs(math.sin(i + 1)) * TWO32) end

local function le_bytes(w)
	local out = {}
	for i = 1, 4 do
		local b = w % 256
		out[i] = string.char(b)
		w = (w - b) / 256
	end
	return table.concat(out)
end

local function md5_block(H, msg, at)
	local X = {}
	for j = 0, 15 do
		local b1, b2, b3, b4 = msg:byte(at + j * 4, at + j * 4 + 3)
		X[j] = b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
	end
	local a, b, c, d = H[1], H[2], H[3], H[4]
	for i = 0, 63 do
		local f, g
		if i < 16 then
			f, g = bor(band(b, c), band(bnot(b), d)), i
		elseif i < 32 then
			f, g = bor(band(d, b), band(bnot(d), c)), (5 * i + 1) % 16
		elseif i < 48 then
			f, g = bxor(bxor(b, c), d), (3 * i + 5) % 16
		else
			f, g = bxor(c, bor(b, bnot(d))), (7 * i) % 16
		end
		a, d, c, b = d, c, b, (b + lrot((a + f + MD5_K[i] + X[g]) % TWO32, MD5_S[i + 1])) % TWO32
	end
	H[1], H[2], H[3], H[4] = (H[1] + a) % TWO32, (H[2] + b) % TWO32, (H[3] + c) % TWO32, (H[4] + d) % TWO32
end

function M.md5_hex(text)
	local bits = #text * 8
	local msg = text .. "\128" .. string.rep("\0", (55 - #text) % 64)
		.. le_bytes(bits % TWO32) .. le_bytes(math.floor(bits / TWO32))
	local H = { 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476 }
	for at = 1, #msg, 64 do md5_block(H, msg, at) end
	local out = {}
	for i = 1, 4 do
		out[i] = le_bytes(H[i]):gsub(".", function(c) return string.format("%02x", c:byte()) end)
	end
	return table.concat(out)
end

-- Profiles (§1.8) ------------------------------------------------------------

local fixture_cache = {}

-- The decoded fixture (JSON null as NULL); a table is taken as it is.
function M.load_fixture(src)
	if type(src) == "table" then return src end
	local path = src or M.FIXTURE
	if fixture_cache[path] then return fixture_cache[path] end
	local file = assert(io.open(path, "rb"), "fake_projector: cannot read " .. path)
	local text = file:read("*a")
	file:close()
	local doc, _, err = json.decode(text, 1, NULL)
	assert(type(doc) == "table" and not err, "fake_projector: " .. path .. ": " .. tostring(err))
	assert(doc.version == 1, "fake_projector: " .. path .. " is not version 1")
	assert(type(doc.profiles) == "table" and type(doc.k01_table) == "table",
		"fake_projector: " .. path .. " has no profiles or no k01_table")
	fixture_cache[path] = doc
	return doc
end

-- "range": a pair { lo, hi } of numbers, 0 <= lo <= hi (a seeded random value between, per use).
local function is_range(value)
	return type(value) == "table" and value ~= NULL and #value == 2 and type(value[1]) == "number"
		and type(value[2]) == "number" and value[1] >= 0 and value[1] <= value[2]
end

local function switch_ok(key, value)
	for _, allowed in ipairs(SWITCHES[key]) do
		if allowed == value then return true end
		if (allowed == "number" or allowed == "string") and type(value) == allowed then return true end
		if allowed == "range" and is_range(value) then return true end
	end
	return false
end

local function check_switch(who, key, value)
	if not SWITCHES[key] then
		error(who .. ": unknown switch " .. tostring(key) .. " (not in the Lua fake's list)", 0)
	end
	if not switch_ok(key, value) then
		error(who .. ": switch " .. key .. " cannot be " .. tostring(value), 0)
	end
end

local function norm_switch(key, value)
	if TEXT_SWITCHES[key] and type(value) == "number" then return string.format("%d", value) end
	return value
end

-- One dotted path of a `set` (§1.8): `switches.` takes the rest as one key; every other section nests.
local function set_path(prof, path, value, who)
	if value == nil then value = NULL end
	if path:sub(1, 9) == "switches." then
		local key = path:sub(10)
		value = norm_switch(key, value)
		check_switch(who, key, value)
		prof.switches[key] = value
		return
	end
	local parts = split_path(path)
	local node = prof
	for i = 1, #parts - 1 do
		local nxt = node[parts[i]]
		if type(nxt) ~= "table" or nxt == NULL then error(who .. ": unknown key " .. path, 0) end
		node = nxt
	end
	local key = parts[#parts]
	local old = node[key]
	local query = parts[1] == "k01_queries"
	if old == nil then
		if not (query and key == "source") then error(who .. ": unknown key " .. path, 0) end
	elseif type_of(old) ~= type_of(value) and not (query and (old == NULL or value == NULL)) then
		error(who .. ": " .. path .. " is a " .. type_of(old) .. ", not a " .. type_of(value), 0)
	end
	node[key] = value
end

local function apply_set(prof, set, who)
	for _, path in ipairs(sorted_keys(set or {})) do
		set_path(prof, path, set[path], who)
	end
end

-- §3.4: a query frame in the fixture file needs its source.
local function check_queries(prof, who)
	for _, name in ipairs(sorted_keys(prof.k01_queries)) do
		local q = prof.k01_queries[name]
		if type(q) == "table" and val(q.frame) ~= nil and q.source ~= "R1" and q.source ~= "H1" then
			error(who .. ": k01_queries." .. name .. ".frame without its source (R1 or H1, §3.4)", 0)
		end
	end
end

local function check_root(prof, who)
	for _, section in ipairs(SECTIONS) do
		if type(prof[section]) ~= "table" then error(who .. ": no section " .. section, 0) end
	end
	for _, key in ipairs(sorted_keys(prof.switches)) do
		local value = norm_switch(key, prof.switches[key])
		check_switch(who, key, value)
		prof.switches[key] = value
	end
	-- A switch the fixture does not name takes the design's default (08's new ones included).
	for key, domain in pairs(SWITCHES) do
		if prof.switches[key] == nil then prof.switches[key] = domain[1] end
	end
end

-- The resolved profile `name` of a fixture, with a run's `set` on top (§1.8).
function M.resolve(fixture, name, set)
	fixture = M.load_fixture(fixture)
	local seen = {}
	local function build(n)
		if seen[n] then error("fake_projector: a cycle of profile bases at " .. tostring(n), 0) end
		seen[n] = true
		local p = fixture.profiles[n]
		if type(p) ~= "table" then error("fake_projector: no profile " .. tostring(n), 0) end
		local out
		if p.base ~= nil then
			out = build(p.base)
			apply_set(out, p.set, "profile " .. n)
		else
			out = copy(p)
			check_root(out, "profile " .. n)
		end
		check_queries(out, "profile " .. n)
		return out
	end
	local prof = build(name or "ltv3500pro")
	apply_set(prof, set, "set")
	prof.name = name or "ltv3500pro"
	return prof
end

-- §3.2: the 4660 table, with each row's fixed bytes for the wildcard steps.
local function parse_rows(rows)
	local out = {}
	for i, row in ipairs(rows) do
		assert(type(row) == "table" and type(row.id) == "string" and type(row.frame) == "string",
			"fake_projector: k01_table row " .. i .. " needs an id and a frame")
		local rec = { id = row.id, frame = row.frame, match = row.match, ack = val(row.ack) or "after",
			action = val(row.action) }
		if row.match == "digits3" then
			rec.fixed = row.frame:sub(1, 5)
		elseif row.match == "any2" then
			rec.fixed = row.frame:sub(1, 6)
		elseif row.match ~= "exact" then
			error("fake_projector: k01_table row " .. row.id .. ": match " .. tostring(row.match), 0)
		end
		out[#out + 1] = rec
	end
	return out
end

-- The projector -------------------------------------------------------------

local P = {}
P.__index = P
M.Projector = P

function M.new(opts)
	opts = opts or {}
	local self = setmetatable({}, P)
	self.fixture = M.load_fixture(opts.fixture)
	self.rows = parse_rows(self.fixture.k01_table)
	self.run_set = copy(opts.set or {})
	self.prof = M.resolve(self.fixture, opts.profile or "ltv3500pro", self.run_set)
	self.pj_id = opts.id or "pj1"
	self.host = opts.host or M.HOST
	self.hosts = { [self.host] = { arp_mac = opts.arp_mac } }   -- every address the unit answers at (ID4)
	for host, info in pairs(opts.also_at or {}) do
		assert(type(host) == "string" and host ~= self.host, "fake_projector: also_at names other addresses")
		self.hosts[host] = { arp_mac = type(info) == "table" and info.arp_mac or nil }
	end
	self.arp_standby = opts.arp_standby and true or false
	self.srng = opts.seed or 0x9E3779B1   -- the search delay's range (udp.srch_delay_ms), deterministic
	self.controller = opts.controller or M.CONTROLLER
	self.wol_ports = {}
	for _, port in ipairs(opts.wol_ports or M.WOL_PORTS) do self.wol_ports[port] = true end
	self.start_power = opts.start or self.prof.start.power
	assert(self.start_power == "on" or self.start_power == "standby" or self.start_power == "off",
		"fake_projector: start is on, standby or off")
	self.own_ms, self.t0, self.cur = 0, 0, 0
	self.seq = 0
	self.logs, self.log_seq = {}, 0
	self.sent = {}           -- notifications sent: { seq, payload }
	self.counters = { p = 0, k = 0, u = 0, w = 0, h = 0, port = 40000, peer = 50000 }
	self.rng = 0x2545F491    -- PJ10's seeds, deterministic
	self.fault_id = 0
	self.listeners = {}      -- UDP ports the runtime listens on (udp_listen)
	self:begin()
	return self
end

-- PW1: the run's start state; the log and the runtime's listeners are kept.
function P:begin()
	self.agenda, self.outbox = {}, {}
	self.conns = {}          -- the runtime's connections by id
	self.pj_queue = {}       -- PJ2: connections waiting for the one thread
	self.pjt = { conn = nil, state = "idle", gen = 0 }
	self.k01_open, self.k01_queue = {}, {}
	self.k01_next_accept = nil
	self.abandoned, self.leaked = {}, {}
	self.fault_list = {}
	self.holder = nil
	self.boot_silent = {}
	self.link_down = false
	self.link_gen = 0
	self.gen = (self.gen or 0) + 1
	local prof, sw = self.prof, self.prof.switches
	local s = prof.start
	self.st = {
		power = self.start_power, phase = nil, source = s.source, foreground = s.foreground, laser = s.laser,
		avmt_stored = sw["pjlink.avmt_initial"], volume = s.volume, muted = s.muted,
		muted_key = s.muted, muted_avmt = s.muted, picture_mode = s.picture_mode, sdr_mode = s.sdr_mode,
		hdr_mode = s.hdr_mode, signal = copy(s.signal), settings = copy(prof.settings),
		identity = copy(prof.identity), keys = {},
	}
	self.st.wol_armed = self:armed_at_start()
	self:process_as_booted()
	self.modes = nil
	self:apply_modes()
	self:log_entry({ server = "control", kind = "control",
		note = "start " .. self.start_power .. ", profile " .. prof.name .. " (PW1)" })
end

function P:reset()
	self:sync_now()
	for _, conn in pairs(self.conns) do
		if not conn.gone and not conn.client_closed then self:emit(conn, "reset") end
	end
	self:begin()
	return true
end

-- 08 R2.4: the PJLink service's process. One that started before the run has sent its notifications
-- and registered its input listener when PJLink was on; a new one (a cold boot, or the service
-- created again after its server died, 08 R2.1) has sent nothing.
function P:process_as_booted()
	local sent = self.st.settings.pjlink and self.st.power ~= "off" and true or false
	self.pj_dead = false
	self.proc = { powr_sent = sent, lkup_sent = sent, inpt_listener = self.st.settings.pjlink and true or false }
end

function P:new_process()
	self.pj_dead = false
	self.proc = { powr_sent = false, lkup_sent = false, inpt_listener = self.st.settings.pjlink and true or false }
end

-- ST3: the 4660 app re-arms Wake-on-LAN at network-up (no 4660 app, no re-arm).
function P:rearms()
	local sw = self.prof.switches
	return sw["wol.rearm_at_network_up"] and sw["k01.enabled"]
end

function P:armed_at_start()
	return (self.st.settings.wol or self:rearms()) and true or false
end

-- Clock and agenda ----------------------------------------------------------

function P:clock()
	if self.c4 then return self.c4.now_ms end
	return self.own_ms
end

function P:now_ms()
	return self:clock()
end

function P:next_seq()
	self.seq = self.seq + 1
	return self.seq
end

-- Run fn(self) `delay` ms after `at` (default now), in time order with everything else.
function P:after(delay, fn, at)
	local item = { at = (at or self.cur) + (delay or 0), seq = self:next_seq(), fn = fn }
	sorted_insert(self.agenda, item, "at")
	return item
end

-- Apply every agenda item due by t, each at its own time; with `inclusive` false, the items of t
-- itself wait (a call made at t comes before what the servers do at t).
function P:sync(t, inclusive)
	for _ = 1, 1000000 do
		local item = self.agenda[1]
		if not item or item.at > t or (not inclusive and item.at >= t) then
			if t > self.cur then self.cur = t end
			return
		end
		table.remove(self.agenda, 1)
		if not item.dead then
			if item.at > self.cur then self.cur = item.at end
			item.fn(self, item)
		end
	end
	error("fake_projector: more than a million steps in one sync")
end

function P:sync_now()
	self:sync(self:clock(), false)
end

function P:advance(ms)
	assert(type(ms) == "number" and ms >= 0, "fake_projector: advance takes milliseconds, 0 or more")
	if self.c4 then return self.c4.advance(ms) end
	local target = self.own_ms + ms
	self:sync(target, true)
	self.own_ms = target
end

-- Move every stored time by delta (attach, onto the runtime's clock).
function P:shift(delta)
	self.t0, self.cur, self.own_ms = self.t0 + delta, self.cur + delta, self.own_ms + delta
	for _, item in ipairs(self.agenda) do item.at = item.at + delta end
	for _, ev in ipairs(self.outbox) do ev.at_ms = ev.at_ms + delta end
	if self.st.phase then self.st.phase.since = self.st.phase.since + delta end
	if self.k01_next_accept then self.k01_next_accept = self.k01_next_accept + delta end
end

function P:attach(fake, c4)
	c4 = c4 or rawget(_G, "C4")
	assert(type(c4) == "table" and type(c4.now_ms) == "number",
		"fake_projector: attach needs a fake runtime (fake.install_c4 or fake.load_driver first)")
	self:shift(c4.now_ms - self:clock())
	self.c4 = c4
	if fake ~= nil then fake.set_net_transport(self) end
	return self
end

-- Director ended the runtime this unit is attached to and started the same device again (fake.restart,
-- tests/helpers/fake_c4.lua): the unit goes on, on the clock of the new runtime, which starts where the
-- old one's stopped (the gap having run through the old one's clock, which the transport followed). The
-- optional transport method t:rebind(new_c4, old_c4); a unit attached to another runtime is left alone.
-- The agenda runs through any time the new clock has gained, so a boot or a shutdown in progress goes on
-- exactly as it would have and nothing reads a clock that no longer moves.
function P:rebind(new_c4, old_c4)
	assert(type(new_c4) == "table" and type(new_c4.now_ms) == "number", "fake_projector: rebind takes a fake runtime")
	if self.c4 ~= old_c4 then return end
	self.c4 = new_c4
	self:sync(new_c4.now_ms, false)
end

-- Log and actions (§6.4, §6.5) -----------------------------------------------

function P:t_ms()
	return self.cur - self.t0
end

-- Every entry is logged at the time of what it records. While a server runs the model for one line
-- or chunk, the model's entries (its actions, transitions, notifications) wait in self.capture until
-- the server has logged the `rx` they follow, then join the log at once (flush), whatever then
-- happens to the reply: the log says what the projector did, and separately what it sent.
function P:log_entry(e)
	e.t_ms, e.pj = self:t_ms(), self.pj_id
	if self.capture then
		self.capture[#self.capture + 1] = e
		return e
	end
	return self:append_log(e)
end

function P:append_log(e)
	self.log_seq = self.log_seq + 1
	e.seq = self.log_seq
	self.logs[#self.logs + 1] = e
	if #self.logs > M.LOG_MAX then table.remove(self.logs, 1) end
	return e
end

function P:conn_entry(conn, kind, fields)
	local e = fields or {}
	e.server, e.conn, e.kind = conn.server, conn.log_id, kind
	e.peer = e.peer or (kind == "accept" and conn.peer or nil)
	if conn.holder then e.holder = true end
	return self:log_entry(e)
end

-- An action of the model (§6.5): an `exec` entry, logged when it runs.
function P:act(action, channel, conn)
	self:log_entry({ server = SERVER_OF[channel] or channel, conn = conn and conn.log_id, kind = "exec",
		action = action, channel = channel })
end

-- The entries the model wrote while a server ran it, into the log in their order.
function P:flush(entries)
	for _, e in ipairs(entries or {}) do self:append_log(e) end
end

local function matches(e, filter)
	for k, v in pairs(filter) do
		if k == "since" then
			if e.seq <= v then return false end
		elseif k ~= "n" and e[k] ~= v then
			return false
		end
	end
	return true
end

function P:log(filter)
	filter = filter or {}
	local out = {}
	for _, e in ipairs(self.logs) do
		if matches(e, filter) then out[#out + 1] = copy(e) end
	end
	if filter.n then
		local first = math.max(1, #out - filter.n + 1)
		local last = {}
		for i = first, #out do last[#last + 1] = out[i] end
		out = last
	end
	return out
end

function P:count(filter)
	local n = 0
	for _, e in ipairs(self.logs) do
		if matches(e, filter or {}) then n = n + 1 end
	end
	return n
end

function P:actions(since)
	local out = {}
	for _, e in ipairs(self.logs) do
		if e.kind == "exec" and e.action and (since == nil or e.seq > since) then
			out[#out + 1] = { seq = e.seq, t_ms = e.t_ms, channel = e.channel, conn = e.conn, action = e.action }
		end
	end
	return out
end

function P:mark(label)
	return self:log_entry({ server = "control", kind = "mark", note = tostring(label) }).seq
end

function P:notifications(since)
	local out = {}
	for _, n in ipairs(self.sent) do
		if since == nil or (n.entry.seq or math.huge) > since then out[#out + 1] = n.payload end
	end
	return out
end

-- Events to the runtime (§7.5) ---------------------------------------------------

function P:push(ev)
	ev.seq = self:next_seq()
	sorted_insert(self.outbox, ev, "at_ms")
end

-- A TCP event for one connection: the holder's go to the holder; none after the client closed or
-- after the connection's end.
function P:emit(conn, kind, data)
	if conn.holder then return self:holder_event(conn, kind) end
	if conn.gone or conn.client_closed then return end
	if kind == "closed" or kind == "reset" or kind == "refused" then conn.gone = true end
	self:push({ at_ms = self.cur, kind = kind, id = conn.id, data = data })
end

function P:emit_datagram(port, data, from_port, from_host)
	self:push({ at_ms = self.cur, kind = "datagram", port = port, data = data, from_host = from_host or self.host,
		from_port = from_port })
end

-- PU8: a datagram from any host to the controller's UDP 4352, as a forged %2LKUP or %2ACKN arrives
-- (address-follow FW14, DS21). The fake takes no part in it: nothing is logged but a control entry, no
-- notification is counted, and the runtime hears it if (and only if) it holds the port.
function P:inject_datagram(from_host, data, from_port)
	self:sync_now()
	assert(type(from_host) == "string" and from_host ~= "", "fake_projector: inject_datagram(from_host, data)")
	data = tostring(data)
	self:log_entry({ server = "control", kind = "control", note = "inject from " .. from_host .. ": " .. escape(data) })
	self:push({ at_ms = self.cur, kind = "datagram", port = M.UDP_PORT, data = data, from_host = from_host,
		from_port = from_port or self:ephemeral("port") })
	return true
end

-- ID4: every address the unit answers at, in order of the text.
function P:host_list()
	local out = {}
	for host in pairs(self.hosts) do out[#out + 1] = host end
	table.sort(out)
	return out
end

function P:answers_at(host)
	return self.hosts[host] ~= nil
end

-- What the controller's ARP table learns for an address of this unit (the fake runtime asks a transport
-- that has this method, tests/helpers/fake_c4.lua): the wired MAC, or the address's own arp_mac, in lower
-- case; nil when the unit does not answer ARP: switched off at the mains, in standby or off (UNIT, C8 to
-- C10: nothing answers there; opts.arp_standby makes the card answer anyway, for the specs of what ARP
-- would show), updating, the link down, a boot before network_s, or not this unit's address. It answers
-- through a shutdown until `done`, the ports refused for its last 5 s (UNIT).
function P:arp(host)
	local h = self.hosts[host]
	if not h or self.link_down then return nil end
	local st = self.st
	local ph = st.phase
	local up = st.power == "on" or (st.power == "booting" and ph ~= nil and ph.reached.network)
		or st.power == "shutting_down"   -- the card answers until `done`, the ports refused meanwhile (UNIT, C8)
	if not up and not (self.arp_standby and (st.power == "standby" or st.power == "off")) then return nil end
	return mac_text(h.arp_mac or st.identity.mac, "lower")
end

function P:next_due()
	while self.agenda[1] and self.agenda[1].dead do table.remove(self.agenda, 1) end
	local a = self.agenda[1] and self.agenda[1].at
	local o = self.outbox[1] and self.outbox[1].at_ms
	if a and o then return math.min(a, o) end
	return a or o
end

function P:take_due(now_ms)
	self:sync(now_ms, true)
	local out = {}
	while self.outbox[1] and self.outbox[1].at_ms <= now_ms do
		local ev = table.remove(self.outbox, 1)
		out[#out + 1] = { at_ms = ev.at_ms, kind = ev.kind, id = ev.id, data = ev.data, port = ev.port,
			from_host = ev.from_host, from_port = ev.from_port }
	end
	return out
end

function P:ephemeral(which)
	self.counters[which] = self.counters[which] + 1
	return self.counters[which]
end

-- Port modes (§1.2, §5) ------------------------------------------------------------

function P:enabled(server)
	if server == "pjlink" then return (self.st.settings.pjlink and not self.pj_dead) and true or false end
	return self.prof.switches["k01.enabled"] and true or false
end

-- What a TCP server's port is by the timeline alone.
function P:base_mode(server)
	local st, sw = self.st, self.prof.switches
	local p, ph = st.power, st.phase
	if p == "standby" or p == "off" then return sw[p .. ".ports"] end
	if p == "booting" then   -- PW6: each server on its own offsets, the 4660 app's later than PJLink's
		local listen, accept = "listen", "accept"
		if server == "k01" then listen, accept = "k01_listen", "k01_accept" end
		if not ph.reached.network then return "silent" end
		if not ph.reached[listen] then return "refused" end
		if not ph.reached[accept] then return self:enabled(server) and "backlog" or "refused" end
	elseif p == "shutting_down" then
		if ph.reached.ports_close then return "refused" end
	elseif p ~= "on" then
		return "silent"   -- updating, mains_off
	end
	return self:enabled(server) and "serve" or "refused"
end

function P:compute_modes()
	local m = {}
	for _, server in ipairs({ "pjlink", "k01" }) do
		local mode = self:base_mode(server)
		if mode == "serve" or mode == "backlog" then
			local bs = self.boot_silent[server]
			if bs and bs.active then mode = "backlog" end   -- §5 boot_silent
		end
		if mode == "serve" then
			if self:port_fault("refuse", server) then
				mode = "refused"
			elseif self:port_fault("blackhole", server) then
				mode = "silent"
			elseif self:port_fault("hung", server) then
				mode = "backlog"
			end
		end
		if self.link_down then mode = "silent" end   -- PW11
		m[server] = mode
	end
	m.udp = (self:enabled("pjlink") and m.pjlink == "serve") and "serve" or "silent"   -- PU1
	return m
end

function P:apply_modes()
	local new = self:compute_modes()
	local old = self.modes or {}
	self.modes = new
	for _, server in ipairs({ "pjlink", "k01", "udp" }) do
		if old[server] ~= new[server] then
			self:log_entry({ server = server, kind = "mode",
				note = tostring(old[server] or "start") .. " -> " .. new[server] })
			if server ~= "udp" then self:mode_changed(server, old[server], new[server]) end
		end
	end
	if self.holder and self.holder.waiting then self:holder_connect() end
end

-- The connections of a server that are open from its side.
function P:open_conns(server)
	local out = {}
	if server == "pjlink" then
		if self.pjt.conn then out[1] = self.pjt.conn end
		for _, c in ipairs(self.pj_queue) do out[#out + 1] = c end
	else
		for _, c in ipairs(self.k01_open) do out[#out + 1] = c end
		for _, c in ipairs(self.k01_queue) do out[#out + 1] = c end
	end
	return out
end

-- PJ8: the listener closes (an RST to every connection) or goes silent (they are abandoned and get an
-- RST at the next wake).
function P:drop_all(server, how, note)
	local list = self:open_conns(server)
	if server == "pjlink" then
		self.pj_queue = {}
		self:pj_release()
	else
		self.k01_open, self.k01_queue = {}, {}
	end
	for _, c in ipairs(list) do
		c.closed = true
		c.gen = (c.gen or 0) + 1
		if how == "rst" then
			self:conn_entry(c, "end", { how = "rst", note = note })
			self:emit(c, "reset")
		else
			c.abandoned = true
			self:conn_entry(c, "end", { how = "abandon", note = note })
			self.abandoned[#self.abandoned + 1] = c
		end
	end
end

function P:wake_abandoned(server)
	local keep = {}
	for _, c in ipairs(self.abandoned) do
		if c.server == server then
			self:conn_entry(c, "end", { how = "rst", note = "abandoned before the wake (PJ8)" })
			self:emit(c, "reset")
		else
			keep[#keep + 1] = c
		end
	end
	self.abandoned = keep
end

function P:mode_changed(server, from, to)
	if from == "silent" then self:wake_abandoned(server) end
	local was_open = from == "serve" or from == "backlog"
	if to == "refused" and was_open then
		self:drop_all(server, "rst", "port closed")
	elseif to == "silent" and was_open and not self.link_down then
		self:drop_all(server, "abandon", "port silent")
	end
	if to == "serve" then
		if server == "pjlink" then
			self:after(0, P.pj_kick)
		else
			self:k01_kick()
		end
	end
end

-- Faults (§5) ----------------------------------------------------------------------

local function fault_mark(rec)
	return rec and (rec.kind .. "#" .. rec.id) or nil
end

local function acts_on(rec, server)
	if rec.server ~= nil then return rec.server == server end
	for _, s in ipairs(FAULTS[rec.kind].servers) do
		if s == server then return true end
	end
	return false
end

-- faults.py's cmd_matches: "POWR" matches every POWR line, "POWR 0" only that one, a row id its row.
local function cmd_matches(match, cmd)
	if match == nil then return true end
	if cmd == nil then return false end
	match = tostring(match)
	return cmd == match or cmd:match("^(%S+)") == match
end

local function live(rec)
	return rec.count == nil or rec.used < rec.count
end

function P:fault_find(kind, server, cmd)
	for _, rec in ipairs(self.fault_list) do
		if rec.kind == kind and live(rec) and acts_on(rec, server) and cmd_matches(rec.match, cmd) then
			return rec
		end
	end
	return nil
end

function P:port_fault(kind, server)
	return self:fault_find(kind, server) ~= nil
end

function P:fault_drop(rec)
	for i, r in ipairs(self.fault_list) do
		if r == rec then
			table.remove(self.fault_list, i)
			return
		end
	end
end

-- Spend one use; true when that was its last (the record leaves).
function P:fault_use(rec)
	rec.used = rec.used + 1
	if rec.count ~= nil and rec.used >= rec.count then
		self:fault_drop(rec)
		return true
	end
	return false
end

local function whole(n)
	return type(n) == "number" and n >= 1 and n == math.floor(n)
end

local function check_fault(kind, spec, server, count, match, params)
	if server ~= nil then
		local ok = false
		for _, s in ipairs(spec.servers) do ok = ok or s == server end
		if not ok then error("fake_projector: fault " .. kind .. " does not act on " .. tostring(server), 0) end
	end
	if count ~= nil and (not whole(count) or spec.unit == "port") then
		error("fake_projector: fault " .. kind .. " takes " .. (spec.unit == "port" and "no count" or "a whole count"), 0)
	end
	if match ~= nil and spec.unit ~= "command" then
		error("fake_projector: fault " .. kind .. " takes no match", 0)
	end
	for name, allowed in pairs(FAULT_CHOICES[kind] or {}) do
		if not allowed[params[name]] then
			error("fake_projector: fault " .. kind .. "'s " .. name .. " cannot be " .. tostring(params[name]), 0)
		end
	end
	local th = val(params["then"])
	if kind == "lose_reply" and th ~= nil then
		local ok = false
		for _, s in ipairs(server and { server } or spec.servers) do ok = ok or LOSE_THEN[s][th] or false end
		if not ok then error("fake_projector: lose_reply's then cannot be " .. tostring(th), 0) end
	end
	if kind == "holder" then
		local rep = val(params["repeat"])
		if rep ~= nil and not whole(rep) then error("fake_projector: holder's repeat is a whole number", 0) end
		if type(params.ends_with) ~= "string" or params.ends_with == "" then
			error("fake_projector: holder's ends_with is close or a line", 0)
		end
	end
end

function P:fault(kind, opts)
	self:sync_now()
	opts = opts or {}
	local spec = FAULTS[kind]
	if not spec then error("fake_projector: no fault " .. tostring(kind), 0) end
	local given = {}
	for k, v in pairs(opts.params or {}) do given[k] = v end
	for k, v in pairs(opts) do
		if k ~= "server" and k ~= "count" and k ~= "match" and k ~= "params" then given[k] = v end
	end
	local params = copy(spec.params)
	for k, v in pairs(given) do
		if spec.params[k] == nil then error("fake_projector: fault " .. kind .. " takes no parameter " .. k, 0) end
		params[k] = v
	end
	local count = opts.count
	if count == nil and (kind == "wol_ignore" or kind == "boot_hang" or kind == "slow_boot") then
		count = 1   -- a packet; the next boot (the Python model's default)
	end
	check_fault(kind, spec, opts.server, count, opts.match, params)
	self.fault_id = self.fault_id + 1
	local rec = { id = self.fault_id, kind = kind, server = opts.server, count = count, used = 0,
		match = opts.match, params = params }
	self.fault_list[#self.fault_list + 1] = rec
	self:log_entry({ server = opts.server or spec.servers[1], kind = "fault", fault = fault_mark(rec), note = "added" })
	if kind == "holder" or kind == "wedged" then
		self:holder_start()
	elseif kind == "k01_close" then
		self:fault_drop(rec)
		self:k01_close_all(rec)
	elseif spec.unit == "port" then
		self:apply_modes()
	end
	return plain(rec)
end

function P:clear(kind)
	self:sync_now()
	local keep, n = {}, 0
	for _, rec in ipairs(self.fault_list) do
		if kind == nil or rec.kind == kind then
			n = n + 1
			self:log_entry({ server = rec.server or FAULTS[rec.kind].servers[1], kind = "fault",
				fault = fault_mark(rec), note = "cleared" })
		else
			keep[#keep + 1] = rec
		end
	end
	self.fault_list = keep
	if self.holder and not self:holder_fault() then self:holder_stop() end
	self:apply_modes()
	return n
end

function P:faults()
	local out = {}
	for _, rec in ipairs(self.fault_list) do out[#out + 1] = plain(rec) end
	return out
end

-- The model's faults for the next boot: each live one is used once per boot.
function P:boot_fault(kind)
	local rec = self:fault_find(kind, "model")
	if rec then self:fault_use(rec) end
	return rec
end

-- PJ17, K6: what one key injection takes (ui_busy's ms while that fault lives).
function P:inject_cost()
	local busy = self:fault_find("ui_busy", "model")
	if busy then
		self:fault_use(busy)
		return busy.params.ms
	end
	return self.prof.timing.key_inject_ms
end

-- Notifications (PU4, PU5, 08 R2.4) ------------------------------------------------

function P:notify(payload, channel)
	local st = self.st
	if not self:enabled("pjlink") or st.settings.notify_ip == "" then return end
	if self.link_down then
		self:log_entry({ server = "udp", kind = "datagram_out", bytes = escape(payload .. "\r"),
			note = "dropped: the link is down" })
		return
	end
	self:act("notify:" .. payload, channel)
	local data = payload .. "\r"
	local ip, port = st.settings.notify_ip, st.settings.notify_port
	local id = "u" .. self:ephemeral("u")
	local drop = self:udp_drop("notify")
	local sent_entry = self:log_entry({ server = "udp", conn = id, peer = ip .. ":" .. port, kind = "datagram_out",
		bytes = escape(data), fault = fault_mark(drop), note = drop and "notify dropped" or "notify" })
	if drop then return end
	self.sent[#self.sent + 1] = { entry = sent_entry, payload = data }
	local from = self.prof.switches["udp.notify_from"] == "4352" and M.UDP_PORT or self:ephemeral("port")
	if ip == self.controller and self.listeners[port] then self:emit_datagram(port, data, from) end
end

function P:udp_drop(what)
	local rec = self:fault_find("udp_drop", "udp")
	if rec and (rec.params.what == what or rec.params.what == "all") then
		self:fault_use(rec)
		return rec
	end
	return nil
end

function P:mac_text()
	return mac_text(self.st.identity.mac, self.prof.switches["udp.mac_case"])
end

-- The model: shared rules ----------------------------------------------------------

function P:step_volume(direction, channel, conn)   -- AV5
	local sw = self.prof.switches
	if self.st.muted and not sw["volume.reachable_while_muted"] then   -- AV9: the step does nothing while muted
		self:log_entry({ server = SERVER_OF[channel] or channel, kind = "control",
			note = "ignored: a volume step while muted (volume.reachable_while_muted)" })
		return
	end
	self.st.volume = math.max(0, math.min(sw["volume.max"], self.st.volume + direction * sw["volume.step"]))
	self:act("volume:" .. string.format("%d", self.st.volume), channel, conn)
end

-- AV9: with mute.shared the key and AVMT are one state; without it each has its own and the sound is
-- muted while either is. `via` is "key" (the remote, 4660) or "avmt" (PJLink AVMT 2x and 3x).
function P:set_muted(muted, channel, conn, via)
	local st = self.st
	if self.prof.switches["mute.shared"] then
		st.muted_key, st.muted_avmt = muted, muted
	elseif via == "avmt" then
		st.muted_avmt = muted
	else
		st.muted_key = muted
	end
	st.muted = st.muted_key or st.muted_avmt
	self:act(muted and "mute:on" or "mute:off", channel, conn)
end

-- The mute key toggles its own state (the shared one with mute.shared).
function P:toggle_mute(channel, conn)
	local st = self.st
	self:set_muted(not (self.prof.switches["mute.shared"] and st.muted or st.muted_key), channel, conn, "key")
end

function P:set_foreground(value, channel, conn)
	if self.st.foreground == "dialog" then   -- PW15: the power-off dialog is modal
		self:log_entry({ server = SERVER_OF[channel] or channel, kind = "control",
			note = "ignored: foreground " .. value .. " with the power-off dialog up (PW15)" })
		return
	end
	self.st.foreground = value
	self:act("foreground:" .. value, channel, conn)
end

-- AV8, PU5: an input notification, while the PJLink service listens for them (08 R2.4).
function P:notify_input(source, channel)
	if not SOURCE_CODE[source] then return end
	if self.prof.switches["notify.inpt_needs_boot_after_enable"] and not self.proc.inpt_listener then
		self:log_entry({ server = "udp", kind = "control", note = "input notification dropped: no listener since"
			.. " PJLink was switched on (08 R2.4)" })
		return
	end
	self:notify("%2INPT=" .. SOURCE_CODE[source], channel)
end

function P:return_to_livetv(channel, conn)   -- AV2's back
	self:set_foreground("livetv", channel, conn)
	if self.prof.switches["notify.inpt_on_return"] then self:notify_input(self.st.source, channel) end
end

-- AV1, AV2, AV3, AV8, PU5: select one of the four sources.
function P:select_source(source, channel, conn, network)
	local st, sw = self.st, self.prof.switches
	local before_source, before_front = st.source, st.foreground
	if before_front == "dialog" then   -- PW15: a source set or pick meets the modal dialog, whichever the channel
		self:log_entry({ server = SERVER_OF[channel], kind = "control",
			note = "ignored: source " .. source .. " with the power-off dialog up (PW15)" })
		return
	end
	if before_front ~= "livetv" and network and sw["input.from_android"] == "ignored" then
		self:log_entry({ server = SERVER_OF[channel], kind = "control",
			note = "ignored: source " .. source .. " with " .. before_front .. " in front (input.from_android)" })
		return
	end
	self:act("source:" .. source, channel, conn)
	st.source = source
	if before_front ~= "livetv" and before_front ~= "boot" then self:set_foreground("livetv", channel, conn) end
	local changed = source ~= before_source
	if changed and sw["av.laser_after_source_change"] == "on" then
		st.laser = true
		self:act("laser:on", channel, conn)
	end
	local send
	if changed then
		send = true
	elseif before_front == "livetv" then
		send = sw["notify.inpt_same_source"]
	elseif before_front == "boot" then
		send = false
	else
		send = sw["notify.inpt_on_return"]
	end
	if send then self:notify_input(source, channel) end
end

-- An Android key (§1.6): recorded in `keys`, then its effect.
function P:inject(key, channel, conn)
	local st, sw = self.st, self.prof.switches
	st.keys[#st.keys + 1] = { key = key, channel = channel }
	if key ~= "power" then self:act("key:" .. key, channel, conn) end
	if self:dialog_up() and not GLOBAL_KEYS[key] then   -- PW15: the dialog takes the keys, OK confirms it
		if DIALOG_OK_KEYS[sw["power_off.ok_keys"]][key] then self:dialog_ok(channel, conn) end
		return
	end
	if key == "power" or (key == "key202" and sw["k01.key202"] ~= "none") then
		if st.power == "on" then   -- PW2 (K8: key 202 as the power key when k01.key202 says so)
			self:act("power:standby_key", channel, conn)
			self:start_shutdown("to_standby", nil, sw["power_off.dialog"])   -- PW14
		end
	elseif key == "back" then
		if st.foreground == "home" or st.foreground == "settings" or st.foreground == "app" then
			self:return_to_livetv(channel, conn)
		end
	elseif key == "home" or key == "settings" then
		self:set_foreground(key, channel, conn)
	elseif key == "mute" then
		self:toggle_mute(channel, conn)
	elseif key == "vol_up" or key == "vol_down" then
		self:step_volume(key == "vol_up" and 1 or -1, channel, conn)
	end
end

-- Power and the timeline (§1.2) ------------------------------------------------------

function P:transition(note)
	self:log_entry({ server = "model", kind = "transition", note = note })
end

-- Schedule the steps of a phase; each marks its step reached, then runs.
function P:phase_steps(ph, steps)
	local gen = self.gen
	ph.points = ph.points or {}
	ph.pending = ph.pending or {}
	for _, step in ipairs(steps) do
		ph.points[#ph.points + 1] = { step[1], ph.since + step[2] }
		ph.pending[#ph.pending + 1] = self:after(step[2], function(s)
			if s.gen ~= gen then return end
			ph.reached[step[1]] = true
			ph.step = step[1]
			step[3](s)
			s:apply_modes()
		end, ph.since)
	end
end

local function by_offset(steps)
	for i, step in ipairs(steps) do step[4] = i end
	table.sort(steps, function(a, b)
		if a[2] ~= b[2] then return a[2] < b[2] end
		return a[4] < b[4]
	end)
	return steps
end

-- The step of a shutdown that ends it: standby or off, or `then_fn`.
local function shutdown_done(kind, then_fn)
	return function(s)
		s.st.phase = nil
		if then_fn then return then_fn(s) end
		s.st.power = kind == "to_standby" and "standby" or "off"
		if kind == "to_standby" and s.st.foreground == "dialog" then s.st.foreground = "livetv" end
		s:transition(s.st.power)
	end
end

-- PW2, PW3, and the shutdowns of PW9 and PW10: `then_fn` runs at done instead of the plain end. With
-- `dialog` (PW14: the power key with power_off.dialog on) the confirmation dialog comes first: its
-- countdown lasts dialog_s, and the ports close ports_close_s after it ends (or ok_ports_close_s after an
-- OK, PW15).
function P:start_shutdown(kind, then_fn, dialog)
	local tm = self.prof.timing[kind]
	self.gen = self.gen + 1
	local st = self.st
	st.power = "shutting_down"
	st.phase = { kind = kind, step = "start", since = self.cur, reached = {} }
	local lead = dialog and tm.dialog_s * 1000 or 0
	local steps = {
		{ "ports_close", lead + tm.ports_close_s * 1000, function() end },
		{ "done", lead + tm.done_s * 1000, shutdown_done(kind, then_fn) },
	}
	if dialog then
		st.phase.dialog = true
		st.foreground = "dialog"
		table.insert(steps, 1, { "dialog_end", lead, function(s)   -- PW14: the countdown ran out
			s.st.phase.dialog = false
			s:transition("power-off dialog: the countdown ended")
			s:act("power:dialog_timeout", "model")
		end })
	end
	self:transition(kind .. (dialog and " (power-off dialog)" or ""))
	self:phase_steps(st.phase, by_offset(steps))
	self:apply_modes()
end

-- PW14: the power-off dialog is on screen (its countdown has not ended and no OK has come).
function P:dialog_up()
	local ph = self.st.phase
	return self.st.power == "shutting_down" and ph ~= nil and ph.kind == "to_standby" and ph.dialog == true
end

-- PW15: an OK during the dialog ends the countdown: the ports close ok_ports_close_s from now.
function P:dialog_ok(channel, conn)
	local ph, tm = self.st.phase, self.prof.timing.to_standby
	ph.dialog = false
	local kept = {}
	for _, point in ipairs(ph.points) do
		if ph.reached[point[1]] then kept[#kept + 1] = point end
	end
	for _, item in ipairs(ph.pending) do item.dead = true end   -- the steps the countdown still held
	ph.points, ph.pending = kept, {}
	ph.step = "dialog_ok"
	self:transition("OK on the power-off dialog")
	self:act("power:dialog_ok", channel, conn)
	local gen = self.gen
	local function step(name, offset, fn)
		ph.points[#ph.points + 1] = { name, self.cur + offset }
		ph.pending[#ph.pending + 1] = self:after(offset, function(s)
			if s.gen ~= gen then return end
			ph.reached[name] = true
			ph.step = name
			fn(s)
			s:apply_modes()
		end)
	end
	step("ports_close", tm.ok_ports_close_s * 1000, function() end)
	step("done", tm.ok_done_s * 1000, shutdown_done("to_standby", nil))
end

-- PW4, PW5, PW6: a resume or a cold boot, from now.
function P:start_boot(kind, channel, conn, sver, reset)
	local tm = self.prof.timing[kind]
	local slow = self:boot_fault("slow_boot")
	local hang = self:boot_fault("boot_hang")
	local factor = slow and slow.params.factor or 1
	local st = self.st
	self:act(kind == "resume" and "power:resume" or "power:cold_boot", channel, conn)
	self.gen = self.gen + 1
	st.power = "booting"
	st.foreground = "boot"
	if sver ~= nil then st.identity.sver = sver end   -- PW9
	if reset then self:apply_factory() end   -- PW9 with reset: as the boot starts
	if kind == "cold" then self:new_process() end   -- the PJLink database (AVMT ?) is kept (08 R2.3)
	st.phase = { kind = kind, step = "start", since = self.cur, reached = {}, hung = hang and true or nil }
	self.boot_silent = {}
	for _, server in ipairs({ "pjlink", "k01" }) do
		local rec = self:fault_find("boot_silent", server)
		if rec then self.boot_silent[server] = { rec = rec } end
	end
	local used = {}
	for _, bs in pairs(self.boot_silent) do
		if not used[bs.rec] then
			used[bs.rec] = true
			self:fault_use(bs.rec)
		end
	end
	local network, notify = tm.network_s * 1000 * factor, tm.notify_s * 1000 * factor
	local listen, accept = tm.listen_s * 1000 * factor, tm.accept_s * 1000 * factor
	local picture = tm.picture_s * 1000 * factor
	-- PW6: the 4660 app starts k01_after_s after PJLink (no 4660 app, no wait for it)
	local k01_after = self.prof.switches["k01.enabled"] and tm.k01_after_s * 1000 * factor or 0
	local steps = {
		{ "network", network, function(s) s:network_up(kind, true) end },
		{ "notify", notify, function(s)   -- the PJLink service's network-up notifications, later than the network
			s:transition("PJLink service notifies")
			s:network_notify(kind)
		end },
		{ "listen", listen, function(s) s:boot_silent_start("pjlink") end },
		{ "accept", accept, function() end },
		{ "k01_listen", listen + k01_after, function(s) s:boot_silent_start("k01") end },
		{ "k01_accept", accept + k01_after, function() end },
		{ "picture", picture, function(s) s:picture(kind) end },
		{ "done", math.max(accept + k01_after, picture), function(s)
			s.st.phase = nil
			s.st.power = "on"
			s:transition(kind .. " boot done")
		end },
	}
	if hang then   -- §5 boot_hang: network_s and notify_s are reached, listen_s never
		local kept = {}
		for _, step in ipairs(steps) do
			if step[1] == "network" or step[1] == "notify" or (step[1] == "picture" and step[2] <= network) then
				kept[#kept + 1] = step
			end
		end
		steps = kept
	end
	self:transition(kind .. " boot" .. (slow and (" (slow_boot x" .. factor .. ")") or "")
		.. (hang and " (boot_hang)" or ""))
	self:phase_steps(st.phase, by_offset(steps))
	self:apply_modes()
end

-- §5 boot_silent: from a server's listen_s its port waits `s` before it serves; then serve (or reset the
-- waiting).
function P:boot_silent_start(only)
	for _, server in ipairs({ "pjlink", "k01" }) do
		local bs = server == only and self.boot_silent[server] or nil
		if bs then
			bs.active = true
			local gen = self.gen
			self:after(bs.rec.params.s * 1000, function(s)
				if s.gen ~= gen or s.boot_silent[server] ~= bs then return end
				bs.active = false
				if bs.rec.params["then"] == "reset" then
					local waiting = server == "pjlink" and s.pj_queue or s.k01_queue
					if server == "pjlink" then s.pj_queue = {} else s.k01_queue = {} end
					for _, c in ipairs(waiting) do
						c.closed = true
						s:conn_entry(c, "end", { how = "rst", fault = fault_mark(bs.rec), note = "boot_silent reset" })
						s:emit(c, "reset")
					end
				end
				s:apply_modes()
			end)
		end
	end
end

-- PW6, PW11: network up. ST3: the 4660 app re-arms Wake-on-LAN. PU5 and 08 R2.4: the PJLink service
-- sends %2POWR=1 (once per process, or every time) then %2LKUP= (at every network-up, or once per
-- process); a resume counts when notify.at_resume.
-- A boot's network-up notifies at its own, later point (`notify_s`): `later` says so.
function P:network_up(kind, later)
	local st = self.st
	if self:rearms() and not st.wol_armed then
		st.wol_armed = true
		self:log_entry({ server = "model", kind = "transition", note = "Wake-on-LAN re-armed (ST3)" })
	end
	if self.pj_dead then
		self:new_process()   -- 08 R2.1, R3.4: the service is created again at a connectivity change
		self:log_entry({ server = "model", kind = "transition", note = "PJLink service re-created" })
	end
	if not later then self:network_notify(kind) end
end

-- PU5: the network-up notifications. `%2POWR=1` once per process, but at every resume while
-- notify.powr_at_resume (UNIT, C12: a wake from standby sends both), then `%2LKUP=<mac>`.
function P:network_notify(kind)
	local st, sw = self.st, self.prof.switches
	if not st.settings.pjlink or (kind == "resume" and not sw["notify.at_resume"]) then return end
	if kind == "address" and self.addr_quiet then return end   -- PW13: the event asked for no notification
	local proc = self.proc
	local send_powr = not (sw["notify.powr_once_per_process"] and proc.powr_sent)
		or (kind == "resume" and sw["notify.powr_at_resume"])
	local send_lkup = sw["notify.lkup_each_network_up"] or not proc.lkup_sent
	proc.lkup_sent, proc.powr_sent = true, true
	if send_powr then self:notify("%2POWR=1", "model") end
	if send_lkup then self:notify("%2LKUP=" .. self:mac_text(), "model") end
end

-- PW6 at picture_s: LiveTV (or home) in front per settings.default_source; the laser (AV3).
function P:picture(kind)
	local st = self.st
	local default, before = st.settings.default_source, st.source
	if default == "home" then
		st.foreground = "home"
	else
		st.foreground = "livetv"
		if SOURCE_CODE[default] then st.source = default end
	end
	if kind == "cold" or self.prof.switches["av.laser_after_resume"] == "on" then st.laser = true end
	self:log_entry({ server = "model", kind = "transition",
		note = "picture: " .. st.foreground .. " on " .. tostring(st.source) .. ", laser " .. tostring(st.laser) })
	if st.source ~= before and st.phase and st.phase.reached.notify then   -- AV8
		self:notify_input(st.source, "model")
	end
end

-- PW11: the link is back; a network-up when Android is up.
function P:link_up(kind)
	self.link_down = false
	local st = self.st
	local ph = st.phase
	local android = st.power == "on" or (st.power == "booting" and ph.reached.network)
		or (st.power == "shutting_down" and not ph.reached.ports_close)
	self:transition("link up")
	-- PW13: with udp.lkup_on_address_change off an address change is no connectivity change at all, so
	-- the projector does nothing at its new address (no network-up, no restart of the service)
	if android and (kind ~= "address" or self.prof.switches["udp.lkup_on_address_change"]) then
		self:network_up(kind == "address" and "address" or "link")
		if self.prof.switches["pjlink.restart_on_connectivity"] == "restart" then
			self:drop_all("pjlink", "rst", "PJLink restarted at a connectivity change")
			self:after(0, P.pj_kick)
		end
	end
	self.addr_quiet = nil
	self:apply_modes()
end

-- ST7: the factory settings, volume and picture mode; ST3: wol_armed follows the menu.
function P:apply_factory()
	local st, factory = self.st, self.prof.factory
	for key in pairs(self.prof.settings) do
		if factory[key] ~= nil then st.settings[key] = factory[key] end
	end
	st.volume = math.min(factory.volume, self.prof.switches["volume.max"])
	st.picture_mode = factory.picture_mode
	st.wol_armed = st.settings.wol and true or false
	st.avmt_stored = self.prof.switches["pjlink.avmt_initial"]   -- AV4 [assumed: a reset clears it]
	self:log_entry({ server = "model", kind = "control", note = "factory settings (ST7)" })
end

function P:require_on(what)
	if self.st.power ~= "on" then
		error("fake_projector: " .. what .. " needs the projector on, not " .. self.st.power, 0)
	end
end

-- The remote and the house (§1.6) --------------------------------------------------

function P:key(name, rep)
	self:sync_now()
	if not REMOTE_KEYS[name] and not PICKS[name] then error("fake_projector: no remote key " .. tostring(name), 0) end
	for _ = 1, rep or 1 do
		local st = self.st
		self:log_entry({ server = "control", kind = "control", note = "key " .. name })
		if st.power == "on" or (self:dialog_up() and name ~= "power") then
			if PICKS[name] then
				self:select_source(PICKS[name], "remote", nil, false)
			else
				self:inject(REMOTE_KEYS[name], "remote")
			end
		elseif name == "power" and (st.power == "standby" or st.power == "off") then   -- PW4, PW5
			st.keys[#st.keys + 1] = { key = "power", channel = "remote" }
			self:start_boot(st.power == "standby" and "resume" or "cold", "remote")
		else
			self:log_entry({ server = "control", kind = "control",
				note = "ignored: remote key " .. name .. " in " .. st.power .. " (PW7)" })
		end
	end
	return true
end

local EVENTS = {}

function EVENTS.mains_off(self)   -- PW8
	self.gen = self.gen + 1
	self.link_gen = self.link_gen + 1
	self.link_down = false
	self.st.power, self.st.phase = "mains_off", nil
	self:transition("mains off")
	self:apply_modes()
end

function EVENTS.mains_on(self)
	if self.st.power ~= "mains_off" then
		self:log_entry({ server = "control", kind = "control", note = "ignored: mains on: the mains are on" })
		return
	end
	self.st.power = "off"
	self:transition("mains on")
	if self.prof.switches["mains.after"] == "boot" then
		self:start_boot("cold", "control")
	else
		self:apply_modes()
	end
end

function EVENTS.firmware_update(self, args)   -- PW9
	self:require_on("firmware_update")
	local reset = args.reset
	if reset == nil then reset = true end
	local sver = args.sver
	self:start_shutdown("to_off", function(s)
		s.st.power = "updating"
		s:transition("updating")
		local gen = s.gen
		s.st.phase = { kind = "update", step = "start", since = s.cur, reached = {} }
		s:after(s.prof.timing.update_s * 1000, function(s2)
			if s2.gen ~= gen then return end
			s2.st.phase = nil
			s2.st.power = "off"
			s2:start_boot("cold", "model", nil, sver, reset)
		end)
	end)
end

function EVENTS.factory_reset(self)   -- PW10
	self:require_on("factory_reset")
	self:apply_factory()
	self:apply_modes()
	self:start_shutdown("to_off", function(s)
		s.st.power = "off"
		s:start_boot("cold", "model")
	end)
end

-- PW11, PW13: every port silent for down_s, then the link is back (a network-up when Android is up).
function P:bounce_link(down_s, kind)
	self.link_gen = self.link_gen + 1
	local gen = self.link_gen
	self.link_down = true
	self:log_entry({ server = "model", kind = "transition", note = "link down for " .. down_s .. " s" })
	self:apply_modes()
	self:after(down_s * 1000, function(s)
		if s.link_gen == gen then s:link_up(kind) end
	end)
end

function EVENTS.connectivity_change(self, args)   -- PW11
	self:bounce_link(args.down_s or 2, "link")
end

function EVENTS.signal(self, args)   -- AV7
	assert(SOURCE_CODE[args.source], "fake_projector: signal needs a source")
	self.st.signal[args.source] = args.timing or ""
end

function EVENTS.foreground(self, args)   -- AV2
	self:require_on("foreground")
	self:log_entry({ server = "control", kind = "control", note = "app " .. tostring(args.app) .. " in front" })
	self:set_foreground("app", "control")
end

function EVENTS.replace_unit(self, args)   -- ID3
	local st = self.st
	local identity = copy(self.prof.identity)
	identity.mac = args.mac or "00:00:5e:00:53:02"
	assert(mac_bytes(identity.mac), "fake_projector: replace_unit needs a MAC")
	for key, value in pairs(args) do
		if key ~= "mac" and key ~= "settings" then
			if identity[key] == nil then error("fake_projector: replace_unit: unknown argument " .. key, 0) end
			identity[key] = value
		end
	end
	st.identity = identity
	if (args.settings or "factory") == "factory" then self:apply_factory() end
	st.wol_armed = self:armed_at_start()
	self:process_as_booted()
	self:apply_modes()
end

-- PW13. The address changes: the unit answers at args.host from now on and not at the old address. With
-- only a host the move is instant and silent (a test shortcut, as v1's). With down_s or notify the link
-- is down for down_s (default 0), connections open to the old address are abandoned, and at the new
-- address the unit comes back as a network-up: %2POWR=1 only the first time of a process
-- (notify.powr_once_per_process) and %2LKUP=<mac> (notify.lkup_each_network_up), from the new host, unless
-- udp.lkup_on_address_change is off (an IP change is then no connectivity change) or args.notify is false.
function EVENTS.address(self, args)
	local host = args.host
	if host == nil then return end
	local old = self.host
	local full = args.down_s ~= nil or args.notify ~= nil
	if host ~= old then
		self.hosts[old] = nil
		self.host = host
		self.hosts[host] = self.hosts[host] or {}
		if full then
			self:drop_all("pjlink", "abandon", "address moved")
			self:drop_all("k01", "abandon", "address moved")
		end
		self:log_entry({ server = "model", kind = "transition", note = "address " .. old .. " -> " .. host })
	end
	if full then
		self.addr_quiet = args.notify == false
		self:bounce_link(args.down_s or 0, "address")
	end
end

function EVENTS.advance(self, args)
	self:advance((args.s or 0) * 1000)
end

function P:event(name, args)
	self:sync_now()
	local fn = EVENTS[name]
	if not fn then error("fake_projector: no event " .. tostring(name), 0) end
	self:log_entry({ server = "control", kind = "control", note = "event " .. name })
	fn(self, args or {})
	return true
end

-- PW12, §6.2's set.
function P:set(path, value)
	self:sync_now()
	local st = self.st
	local parts = split_path(path)
	local head, key = parts[1], parts[2]
	if head == "switches" or head == "timing" or head == "k01_queries" then
		set_path(self.prof, path, value, "set")
	elseif path == "power" then
		if not JUMP_POWERS[value] then error("fake_projector: power cannot be set to " .. tostring(value), 0) end
		self.gen = self.gen + 1
		st.power, st.phase = value, nil
		if value == "mains_off" then self.link_down = false end
		if st.foreground == "boot" or st.foreground == "dialog" then st.foreground = "livetv" end
	elseif head == "settings" and #parts == 2 and self.prof.settings[key] ~= nil then
		if type(value) ~= type(self.prof.settings[key]) then
			error("fake_projector: " .. path .. " takes a " .. type(self.prof.settings[key]), 0)
		end
		st.settings[key] = value
		if key == "wol" then st.wol_armed = value end   -- ST3
	elseif (head == "identity" or head == "signal") and #parts == 2 and st[head][key] ~= nil then
		st[head][key] = value
	elseif AV_FIELDS[path] then
		if type(value) ~= AV_FIELDS[path] then error("fake_projector: " .. path .. " takes a " .. AV_FIELDS[path], 0) end
		st[path] = value
		if path == "muted" then st.muted_key, st.muted_avmt = value, value end
	else
		error("fake_projector: cannot set " .. tostring(path), 0)
	end
	self:log_entry({ server = "control", kind = "control", note = "set " .. tostring(path) .. " = " .. tostring(value) })
	self:apply_modes()
	return true
end

function P:profile(name, set)
	self:sync_now()
	local prof = M.resolve(self.fixture, name or self.prof.name, set)
	self.prof = prof
	self.st.identity = copy(prof.identity)
	self.st.volume = math.min(self.st.volume, prof.switches["volume.max"])
	self:log_entry({ server = "control", kind = "control", note = "profile " .. prof.name })
	self:apply_modes()
	return { ok = true, profile = prof.name, switches = plain(prof.switches) }
end

function P:state()
	local st = self.st
	local settings = copy(st.settings)
	settings.password_set = settings.password ~= ""
	settings.password = nil
	local phase
	if st.phase then
		local nxt
		for _, point in ipairs(st.phase.points or {}) do
			if not st.phase.reached[point[1]] and (nxt == nil or point[2] < nxt) then nxt = point[2] end
		end
		phase = { kind = st.phase.kind, step = st.phase.step, since_s = (st.phase.since - self.t0) / 1000,
			next_s = nxt and (nxt - self.t0) / 1000 or nil }
	end
	return {
		power = st.power, phase = phase, ports = copy(self.modes), source = st.source, foreground = st.foreground,
		laser = st.laser, avmt_stored = st.avmt_stored, volume = st.volume, muted = st.muted,
		muted_key = st.muted_key, muted_avmt = st.muted_avmt, host = self.host, hosts = self:host_list(),
		picture_mode = st.picture_mode, sdr_mode = st.sdr_mode, hdr_mode = st.hdr_mode, signal = copy(st.signal),
		settings = settings, wol_armed = st.wol_armed, identity = copy(st.identity), keys = copy(st.keys),
		profile = self.prof.name, switches = plain(self.prof.switches), clock_s = (self:clock() - self.t0) / 1000,
	}
end

function P:get(path)
	local node = self:state()
	local parts
	if tostring(path):sub(1, 9) == "switches." then
		parts = { "switches", path:sub(10) }
	else
		parts = split_path(path)
	end
	for _, part in ipairs(parts) do
		if type(node) ~= "table" then return nil end
		local n = tonumber(part)
		if node[part] ~= nil then
			node = node[part]
		elseif n then
			node = node[n + 1]   -- "keys.0.key": a list counted from 0, as the Python model's
		else
			return nil
		end
	end
	return node
end

-- The transport (§7.5) --------------------------------------------------------------

-- The runtime opens a TCP connection. Only the projector's address answers; any other host is
-- unrouted and stays silent, as the socket bridge's are (§7.6).
function P:tcp_connect(h)
	self:sync_now()
	assert(type(h) == "table" and h.id ~= nil and h.host and h.port, "fake_projector: tcp_connect({id, host, port})")
	if not self.hosts[h.host] then return true end
	local server = (tonumber(h.port) == M.PJLINK_PORT and "pjlink") or (tonumber(h.port) == M.K01_PORT and "k01") or nil
	local conn = { id = h.id, server = server, inbuf = "", rbuf = "", gen = 0,
		peer = self.controller .. ":" .. self:ephemeral("peer") }
	if not server then
		-- A port nothing listens on: refused while the network answers.
		if self.modes.k01 ~= "silent" then self:emit(conn, "refused") end
		return true
	end
	self.conns[h.id] = conn
	self:connect(conn)
	return true
end

-- A connection (the runtime's or the holder's) reaches a server's port.
function P:connect(conn)
	local mode = self.modes[conn.server]
	if mode == "refused" then
		self:emit(conn, "refused")
		return false
	elseif mode == "silent" then
		conn.dropped = true   -- no SYN-ACK: no event, ever
		return false
	end
	if conn.server == "pjlink" then
		if #self.pj_queue >= M.BACKLOG then
			conn.dropped = true   -- PJ2: the accept queue is full, the SYN is dropped
			return false
		end
		conn.log_id = "p" .. self:ephemeral("p")
		self.pj_queue[#self.pj_queue + 1] = conn
		self:emit(conn, "connected")
		self:after(0, P.pj_kick)
	else
		conn.log_id = "k" .. self:ephemeral("k")
		self:emit(conn, "connected")
		self.k01_queue[#self.k01_queue + 1] = conn
		self:k01_kick()
	end
	return true
end

function P:tcp_send(id, data)
	self:sync_now()
	local conn = self.conns[id]
	if not conn or conn.gone or conn.client_closed then return nil, "not connected" end
	self:deliver_in(conn, tostring(data))
	return true
end

-- Bytes reach the server's side of a connection (nothing reaches one the port abandoned or dropped).
function P:deliver_in(conn, data)
	if conn.abandoned or conn.dropped or conn.closed or conn.leaked then return end
	conn.inbuf = conn.inbuf .. data
	self:wake(conn)
end

function P:wake(conn)
	if conn.server == "pjlink" then self:pj_wake(conn) else self:k01_wake(conn) end
end

function P:tcp_close(id)
	self:sync_now()
	local conn = self.conns[id]
	if not conn then return true end
	self.conns[id] = nil
	self:client_close(conn)
	return true
end

function P:client_close(conn)
	if conn.client_closed then return end
	conn.client_closed = true
	if not (conn.abandoned or conn.dropped or conn.closed or conn.leaked) then self:wake(conn) end
end

-- A datagram from the controller: to UDP 4352, or to a Wake-on-LAN port. The return value's second
-- part is the Wake-on-LAN verdict (an extra the hook ignores).
function P:udp_send(host, port, data, opts)
	self:sync_now()
	opts = opts or {}
	port = tonumber(port)
	data = tostring(data)
	local prefix = tostring(host):match("^(%d+%.%d+%.%d+)%.255$")
	local broadcast = opts.broadcast or host == "255.255.255.255" or prefix ~= nil
	local reached = {}   -- the unit's addresses the datagram arrives at (a dual-homed unit hears a broadcast twice)
	for _, h in ipairs(self:host_list()) do
		if host == h or host == "255.255.255.255" or opts.broadcast
			or (prefix and prefix == h:match("^(%d+%.%d+%.%d+)%.")) then
			reached[#reached + 1] = h
		end
	end
	if #reached == 0 then return true end
	if self.wol_ports[port] then return true, self:wol_in(data) end
	if port == M.UDP_PORT then
		-- PU7: a network that filters broadcasts: a broadcast to 4352 never arrives, a unicast one does
		if broadcast and self.prof.switches["udp.srch_filtered"] then return true end
		for _, h in ipairs(reached) do self:udp_in(data, opts, h) end
	end
	return true
end

function P:udp_listen(port)
	self:sync_now()
	if self.listeners[port] then return nil, "port " .. tostring(port) .. " is in use" end
	self.listeners[port] = true
	return true
end

function P:udp_unlisten(port)
	self:sync_now()
	self.listeners[port] = nil
	return true
end

-- UDP 4352 (PU1 to PU3, 08 R2.4) ----------------------------------------------------

-- PU2, PU7: the search reply's delay: udp.srch_delay_ms, a number or a [lo, hi] pair (a seeded random
-- value between, a standard projector's 0 to 10 s).
function P:search_delay()
	local d = self.prof.switches["udp.srch_delay_ms"]
	if type(d) ~= "table" then return d end
	self.srng = (self.srng * 1103515245 + 12345) % TWO32
	return d[1] + math.floor(self.srng / TWO32 * (d[2] - d[1] + 1))
end

function P:udp_in(data, opts, via)
	local sw = self.prof.switches
	local id = "u" .. self:ephemeral("u")
	local src_port = opts.source_port or M.UDP_PORT
	local answering = self.modes.udp == "serve"
	local search = data:find("%2SRCH", 1, true) ~= nil   -- 08 R2.4: any datagram containing it
	self:log_entry({ server = "udp", conn = id, peer = self.controller .. ":" .. src_port, kind = "datagram_in",
		bytes = escape(data), note = not answering and "not answering" or (search and "search" or "ignored") })
	if not answering or not search then return end
	local reply = "%2ACKN=" .. self:mac_text() .. sw["udp.ackn_terminator"]
	local to = sw["udp.srch_reply_to"] == "4352" and M.UDP_PORT or src_port
	self:after(self:search_delay(), function(s)
		local drop = s:udp_drop("ackn")
		s:log_entry({ server = "udp", conn = id, peer = s.controller .. ":" .. to, kind = "datagram_out",
			bytes = escape(reply), fault = fault_mark(drop), note = drop and "ackn dropped" or "ackn" })
		if not drop then s:emit_datagram(to, reply, M.UDP_PORT, via) end
	end)
end

-- Wake-on-LAN (§4) ------------------------------------------------------------------

function P:wol_in(data)
	self:sync_now()
	local st, sw = self.st, self.prof.switches
	local id = "w" .. self:ephemeral("w")
	local found = magic_macs(data)
	local mine = mac_bytes(st.identity.mac)
	local has = false
	for _, mac in ipairs(found) do has = has or mac == mine end
	local verdict, reason, boot, fault
	if #found == 0 then
		verdict = "not_magic"
	elseif not has then
		verdict = "other_mac"
	elseif st.power == "mains_off" then
		verdict, reason = "ignored", "mains off"   -- WL1: no network card
	else
		fault = self:fault_find("wol_ignore", "wol")
		if fault then
			self:fault_use(fault)
			verdict, reason = "ignored", "lost (wol_ignore)"
		elseif not st.wol_armed then
			verdict, reason = "ignored", "not armed"
		elseif st.power == "on" then
			verdict, reason = "ignored", "already on"
		elseif st.power ~= "standby" and st.power ~= "off" then
			verdict, reason = "ignored", "in a transition"
		elseif not sw[st.power == "standby" and "wol.from_standby" or "wol.from_off"] then
			verdict, reason = "ignored", "not from " .. st.power
		else
			verdict, boot = "woke", st.power == "standby" and "resume" or "cold"
		end
	end
	self:log_entry({ server = "wol", conn = id, kind = "wol", verdict = verdict, note = reason,
		fault = fault_mark(fault) })
	if boot then self:start_boot(boot, "wol") end
	return verdict, reason
end

-- The PJLink server: one thread (§2) -----------------------------------------------

-- An item of the thread's, dropped when the thread lets its connection go.
function P:pj_later(delay, fn)
	local gen = self.pjt.gen
	return self:after(delay, function(s)
		if s.pjt.gen == gen then fn(s) end
	end)
end

function P:pj_release()
	local t = self.pjt
	t.conn, t.state, t.gen = nil, "idle", t.gen + 1
end

function P:pj_free(conn)
	if self.pjt.conn == conn then
		self:pj_release()
		self:after(0, P.pj_kick)
	end
end

-- Tracking for the specs (#55; docs/projector-driver-design.md G1, G2). It changes nothing the projector does and
-- runs nothing that is due: the connection the PJLink thread serves now, or nil while it waits in accept():
-- { id (the runtime's connection id; nil for a holder's), log_id, state ("greeting", "reading" or "busy"),
-- since (the runtime's clock, ms, when the thread took it), client_closed, holder (a holder fault's own) }.
function P:pjlink_thread()
	local t = self.pjt
	local conn = t.conn
	if not conn then return nil end
	return { id = (not conn.holder) and conn.id or nil, log_id = conn.log_id, state = t.state, since = conn.taken_at,
		client_closed = conn.client_closed and true or false, holder = conn.holder and true or false }
end

-- PJ1: the thread takes the next connection when it is free and the port serves.
function P:pj_kick()
	local t = self.pjt
	if t.conn or self.modes.pjlink ~= "serve" then return end
	local conn = table.remove(self.pj_queue, 1)
	if not conn then return end
	t.conn, t.state, t.gen = conn, "greeting", t.gen + 1
	conn.accepted, conn.taken_at = true, self.cur   -- taken_at: tracking (P:pjlink_thread)
	self:conn_entry(conn, "accept")
	local delay = self:fault_find("greeting_delay", "pjlink")
	if delay then self:fault_use(delay) end
	self:pj_later(delay and delay.params.ms or 0, function(s) s:pj_greet(conn, delay) end)
end

-- PJ9, PJ10: the greeting; with a password a new seed, and the authentication timer when the
-- profile has one (08 R2.1: it never runs).
function P:pj_greet(conn, delay)
	local sw = self.prof.switches
	local data
	if self.st.settings.password ~= "" then
		self.rng = (self.rng * 1103515245 + 12345) % TWO32
		conn.seed = string.format("%08x", self.rng)
		if sw["pjlink.seed_case"] == "upper" then conn.seed = conn.seed:upper() end
		conn.password = self.st.settings.password
		data = "PJLINK 1 " .. conn.seed .. "\r"
		local timeout = val(sw["pjlink.auth_timeout_s"])
		if timeout then
			self:pj_later(timeout * 1000, function(s)
				if conn.authed or conn.lines then return end
				s:conn_entry(conn, "rx", { verdict = "auth_timeout", note = "no line in " .. timeout .. " s" })
				s:pj_send(conn, ERRA)
				s:pj_close(conn)
			end)
		end
	else
		data = GREETING_OPEN
	end
	self:conn_entry(conn, "greeting", { bytes = escape(data), fault = fault_mark(delay) })
	self:emit(conn, "data", data)
	self.pjt.state = "reading"
	conn.first = true
	self:pj_wake(conn)
end

function P:pj_wake(conn)
	local t = self.pjt
	if t.conn ~= conn or conn.read_pending then return end
	if t.state ~= "reading" then return end
	if conn.inbuf == "" and conn.rbuf == "" and not conn.client_closed then return end
	conn.read_pending = true
	self:pj_later(0, function(s)
		conn.read_pending = false
		s:pj_read(conn)
	end)
end

-- PJ5: the line reader. A line ends at CR, LF or CR LF; a CR at the end of the buffer makes a
-- later LF skipped. Returns line, ending or nil.
local function take_line(conn)
	if conn.skip_lf and conn.rbuf ~= "" then
		if conn.rbuf:sub(1, 1) == "\n" then conn.rbuf = conn.rbuf:sub(2) end
		conn.skip_lf = false
	end
	local i = conn.rbuf:find("[\r\n]")
	if not i then return nil end
	local line, ending = conn.rbuf:sub(1, i - 1), conn.rbuf:sub(i, i)
	if ending == "\r" and conn.rbuf:sub(i + 1, i + 1) == "\n" then
		ending = "\r\n"
	elseif ending == "\r" and i == #conn.rbuf then
		conn.skip_lf = true
	end
	conn.rbuf = conn.rbuf:sub(i + #ending)
	return line, ending
end

function P:pj_read(conn)
	local t = self.pjt
	if t.conn ~= conn or t.state ~= "reading" then return end
	local line, ending = take_line(conn)
	while not line and conn.inbuf ~= "" do
		conn.rbuf = conn.rbuf .. conn.inbuf:sub(1, M.LINE_READ)
		conn.inbuf = conn.inbuf:sub(M.LINE_READ + 1)
		line, ending = take_line(conn)
	end
	if line then return self:pj_line(conn, line, ending) end
	if not conn.client_closed then return end
	-- An end of file.
	local partial = conn.rbuf
	conn.rbuf = ""
	if partial ~= "" then return self:pj_line(conn, partial, "", true) end
	if conn.first and not self.prof.switches["pjlink.close_on_eof"] then   -- PJ4
		conn.leaked = true
		self:conn_entry(conn, "end", { how = "leak" })
		self.leaked[#self.leaked + 1] = conn
		if #self.leaked > M.LEAK_MAX then
			local old = table.remove(self.leaked, 1)
			self:conn_entry(old, "end", { how = "fin", note = "leaked socket closed (housekeeping)" })
		end
		return self:pj_free(conn)
	end
	conn.closed = true
	self:conn_entry(conn, "end", { how = "peer_fin" })
	self:pj_free(conn)
end

-- The digest (PJ10, 08 R2.1): with pjlink.header loose the text before the first `%` (nil when there
-- is none), else the first 32 characters (nil for a shorter line); and the rest of the line.
function P:pj_split_digest(line)
	if self.prof.switches["pjlink.header"] == "loose" then
		local pct = line:find("%", 1, true)
		if not pct then return nil, "" end
		return line:sub(1, pct - 1), line:sub(pct)
	end
	if #line < 32 then return nil, "" end
	return line:sub(1, 32), line:sub(33)
end

-- One line on the thread's connection (the Python server's _line).
function P:pj_line(conn, line, ending, at_eof)
	conn.lines = (conn.lines or 0) + 1
	conn.first = false
	local digest, body = nil, line
	local auth = conn.seed and not conn.authed and not conn.auth_failed
	if auth then digest, body = self:pj_split_digest(line) end
	local shown = escape(line .. ending)
	if auth and digest then
		local ok = digest:lower() == M.md5_hex(conn.seed .. conn.password)
		shown = (ok and "<digest ok>" or "<digest wrong>") .. escape(body .. ending)
	elseif auth then
		shown = "<digest wrong>"   -- the whole line may be a digest
	end
	local guess = self:pj_parse(body)
	local before = self:fault_find("reply_delay", "pjlink", guess and guess.cmd)
	if before and before.params.phase ~= "before_action" then before = nil end
	self.pjt.state = "busy"
	if before then
		self:fault_use(before)
		self:conn_entry(conn, "rx", { bytes = shown, cmd = guess and guess.cmd, class = guess and guess.class,
			fault = fault_mark(before) })
		self:pj_discarded(conn)
		return self:pj_later(before.params.ms, function(s) s:pj_execute(conn, line, shown, guess, before, at_eof) end)
	end
	return self:pj_execute(conn, line, shown, guess, nil, at_eof)
end

function P:pj_discarded(conn)
	if self.prof.switches["pjlink.sessions"] ~= "kept" and conn.rbuf ~= "" then
		local rest = conn.rbuf
		conn.rbuf = ""
		self:conn_entry(conn, "rx", { bytes = escape(rest), verdict = "discarded" })
	end
end

function P:pj_execute(conn, line, shown, guess, before, at_eof)
	self.capture = {}
	local r = self:pj_model_line(conn, line)
	local acts = self.capture
	self.capture = nil
	local cmd = r.cmd or (guess and guess.cmd)
	local after, lose, cut
	if not before then
		after = self:fault_find("reply_delay", "pjlink", cmd)
		if after and after.params.phase ~= "after_action" then after = nil end
		lose = self:fault_find("lose_reply", "pjlink", cmd)
		cut = not lose and self:fault_find("reset_mid_reply", "pjlink", cmd) or nil
		for _, f in ipairs({ after or false, lose or false, cut or false }) do
			if f then self:fault_use(f) end
		end
		self:conn_entry(conn, "rx", { bytes = shown, cmd = cmd, class = r.class or (guess and guess.class),
			verdict = r.verdict, fault = fault_mark(after or lose or cut) })
		if r.close ~= "keep" then self:pj_discarded(conn) end
	end
	self:flush(acts)   -- what the line did, logged now, whatever happens to the reply
	local reply_first = r.order == "reply_first"
	local extra = after and after.params.ms or 0
	if lose then
		return self:pj_later(reply_first and 0 or r.delay, function(s) s:pj_lost(conn, lose) end)
	end
	local function finish(s)
		if r.reply == nil or r.close ~= "keep" or at_eof then
			s:pj_close(conn, nil, nil, r.reply == nil and "no reply" or nil)
			if r.verdict == "server_died" then s:apply_modes() end
			return
		end
		s.pjt.state = "reading"   -- PJ6, kept: the next line
		s:pj_idle(conn)
		s:pj_wake(conn)
	end
	self:pj_later(reply_first and extra or (r.delay + extra), function(s)
		if r.reply ~= nil then
			if cut then
				local n = val(cut.params.bytes) or math.floor(#r.reply / 2)
				s:pj_send(conn, r.reply:sub(1, math.min(n, #r.reply)), cut)
				return s:pj_close(conn, "rst", cut)
			end
			s:pj_send(conn, r.reply, after)
		end
		if reply_first then return s:pj_later(r.delay, finish) end
		finish(s)
	end)
end

-- §5 lose_reply on PJLink: then fin (default), rst or hold.
function P:pj_lost(conn, rec)
	local th = val(rec.params["then"]) or "fin"
	if th == "rst" then return self:pj_close(conn, "rst", rec, "reply lost") end
	if th == "hold" then
		return self:pj_later(rec.params.hold_s * 1000, function(s) s:pj_close(conn, nil, rec, "held, no reply") end)
	end
	self:pj_close(conn, nil, rec, "reply lost")
end

-- PJ6 with kept sessions: closed after session_idle_s without a line.
function P:pj_idle(conn)
	local idle = val(self.prof.switches["pjlink.session_idle_s"])
	if not idle then return end
	local lines = conn.lines
	self:pj_later(idle * 1000, function(s)
		if conn.lines == lines and s.pjt.state == "reading" then s:pj_close(conn, nil, nil, "session idle") end
	end)
end

function P:pj_send(conn, data, fault)
	self:conn_entry(conn, "tx", { bytes = escape(data), fault = fault_mark(fault) })
	self:emit(conn, "data", data)
end

-- The server ends a connection: an RST when bytes it never read are waiting (PJ5), else a FIN.
function P:pj_close(conn, how, fault, note)
	if conn.closed then return end
	conn.closed = true
	if how == nil then how = (conn.inbuf ~= "") and "rst" or "fin" end
	self:conn_entry(conn, "end", { how = how, fault = fault_mark(fault), note = note })
	self:emit(conn, how == "rst" and "reset" or "closed")
	self:pj_free(conn)
end

-- PJLink lines: the model (PJ10 to PJ17, §2.4, 08 R2) --------------------------------

-- Whether the firmware's own handling of lines applies (08 R2): its reply classes, parameters and
-- minimum length; the `fixed` profile keeps the design's.
function P:fw()
	return self.prof.switches["pjlink.reply_class"] == "firmware"
end

-- PJ12, 08 R2.1: the command, class and parameter of a line (without any digest), or nil.
function P:pj_parse(text)
	local sw = self.prof.switches
	if sw["pjlink.header"] == "loose" then
		local pct = text:find("%", 1, true)   -- 08: text before the first % is dropped; none: close
		if not pct then return nil end
		text = text:sub(pct)
	elseif text:sub(1, 1) ~= "%" or not text:sub(2, 2):match("^%d$") then
		return nil
	end
	if #text < (self:fw() and 7 or 6) then return nil end
	local letters = text:sub(3, 6)
	local name = sw["pjlink.command_case"] == "insensitive" and letters:upper() or letters
	local param = text:sub(8)
	return { text = text, class = text:sub(2, 2), letters = letters, name = name, param = param,
		cmd = name .. (param ~= "" and (" " .. param) or "") }
end

function P:reply_class(name, cls, is_set)
	local rc = self.prof.switches["pjlink.reply_class"]
	if rc == "echo" then return cls end
	if rc == "firmware" then   -- 08 R2.2
		if name == "POWR" or name == "INPT" then return cls == "1" and "1" or "2" end
		if name == "INST" then return cls end
		if FW_CLASS1[name] then return "1" end
		if FW_CLASS2[name] then return "2" end
		return cls   -- INST echoes the request's character
	end
	if name == "POWR" then return "1" end
	if name == "RCNC" or (name == "INPT" and is_set) then return "2" end
	return cls
end

local PJ = {}

local function last_char(c)
	return c.text:sub(-1)
end

function P:pj_model_line(conn, line)
	local sw = self.prof.switches
	local kept = sw["pjlink.sessions"] == "kept"
	local base = self.prof.timing.reply_ms
	local text = line
	if conn.seed and not conn.authed then
		if conn.auth_failed then   -- PJ11: after ERRA the session waits for the client to close
			return { close = kept and "keep" or "fin", delay = base, order = "act_first", verdict = "auth_failed" }
		end
		local digest, rest = self:pj_split_digest(line)
		if digest == nil and sw["pjlink.header"] == "loose" and sw["pjlink.malformed_with_password"] == "server_dies" then
			-- 08 R2.1: a line with no `%` while a password is set: the server thread dies, and with it the
			-- service [assumed, as the Python model]
			self.pj_dead = true
			self:log_entry({ server = "pjlink", kind = "control", note = "no % with a password: the PJLink server died" })
			return { close = "fin", delay = base, order = "act_first", verdict = "server_died" }
		end
		if digest == nil or digest:lower() ~= M.md5_hex(conn.seed .. conn.password) then
			conn.auth_failed = true
			return { reply = ERRA, close = kept and "keep" or "fin", delay = base, order = "act_first",
				verdict = "auth_failed" }
		end
		conn.authed = kept
		text = rest
	end
	return self:pj_command(text, kept, base)
end

function P:pj_command(text, kept, base)
	local sw = self.prof.switches
	local spec = sw["pjlink.errors"] == "spec"
	local keep_or_fin = kept and "keep" or "fin"
	local c = self:pj_parse(text)
	if not c then   -- PJ12: unparseable
		return { close = spec and keep_or_fin or "fin", delay = base, order = "act_first", verdict = "unknown" }
	end
	local handler = c.name:match("^[A-Z0-9]+$") and PJ[c.name] or nil
	if not handler then   -- PJ14
		if spec then
			return { reply = "%" .. c.class .. c.letters .. "=ERR1\r", close = keep_or_fin, delay = base,
				order = "act_first", cmd = c.cmd, class = c.class, verdict = "unknown" }
		end
		return { close = "fin", delay = base, order = "act_first", cmd = c.cmd, class = c.class, verdict = "unknown" }
	end
	local value, extra, order = handler(self, c)
	local is_set = not ((self:fw() and last_char(c) == "?") or (not self:fw() and c.param == "?"))
	local r = { close = keep_or_fin, delay = base, order = "act_first", cmd = c.cmd, class = c.class, verdict = "ok" }
	if value == UNDESCRIBED then   -- PJ15, 08 R2.2's "close"
		r.verdict = "undescribed"
		if spec or sw["pjlink.undescribed_param"] == "err2" then
			r.reply = self:pj_reply(c, is_set, "ERR2")
		else
			r.close = "fin"
		end
		return r
	end
	r.delay, r.order = base + (extra or 0), order or "act_first"
	if value ~= NO_REPLY then r.reply = self:pj_reply(c, is_set, value) end
	return r
end

-- PJ16, 08 R2.2: an RCNC reply ends in pjlink.rcnc_terminator, every other in CR.
function P:pj_reply(c, is_set, value)
	local ending = c.name == "RCNC" and self.prof.switches["pjlink.rcnc_terminator"] or "\r"
	return "%" .. self:reply_class(c.name, c.class, is_set) .. c.name .. "=" .. value .. ending
end

-- Each handler takes the parsed line and answers value, extra_ms, order[, opts] or UNDESCRIBED.

function PJ.POWR(self, c)
	local sw = self.prof.switches
	local q = self:fw() and last_char(c) or c.param   -- 08 R2.2: only the last character counts
	if q == "?" then
		if sw["pjlink.powr_query"] == "always_1" then return "1" end
		local p = self.st.power
		return (p == "on" and "1") or (p == "booting" and "3") or (p == "shutting_down" and "2") or "0"
	elseif q == "1" then
		self:act("power:store_1", "pjlink", self.pjt.conn)
		return "OK"
	elseif q == "0" then   -- PW3: the reply first, then the full shutdown
		local st = self.st
		if st.power == "on" or st.power == "booting" then
			self:act("power:shutdown", "pjlink", self.pjt.conn)
			self:start_shutdown("to_off")
		end
		return "OK", 0, "reply_first"
	end
	return UNDESCRIBED
end

-- 08 R2.2: a valid-looking pair is x in 1-6, and y in 1-9 (or A-Z after a class other than 1).
local function fw_input_pair(c)
	if #c.text ~= 9 then return nil end
	local x, y = c.text:sub(8, 8), c.text:sub(9, 9)
	if not x:match("^[1-6]$") then return nil end
	if y:match("^[1-9]$") or (c.class ~= "1" and y:match("^[A-Z]$")) then return x .. y end
	return nil
end

function PJ.INPT(self, c)
	local fw = self:fw()
	local st = self.st
	if (fw and last_char(c) == "?") or (not fw and c.param == "?") then
		-- PJ18: input.boot_stale_source answers the stored source's code while a boot has not reached
		-- the picture (the foreground is still `boot`) instead of ERR3
		if st.foreground == "boot" and self.prof.switches["input.boot_stale_source"] then
			return SOURCE_CODE[st.source] or "0"
		end
		if st.foreground ~= "livetv" then return "ERR3" end
		return SOURCE_CODE[st.source] or "0"
	end
	if fw then
		local pair = fw_input_pair(c)
		if not pair then return UNDESCRIBED end
		self:select_source(CODE_SOURCE[pair] or "hdmi1", "pjlink", self.pjt.conn, true)   -- any other pair: HDMI1
		return "OK", 0, "reply_first"   -- 08: OK is sent before the switch
	end
	if not CODE_SOURCE[c.param] then return UNDESCRIBED end
	self:select_source(CODE_SOURCE[c.param], "pjlink", self.pjt.conn, true)
	return "OK"
end

function PJ.AVMT(self, c)
	local st = self.st
	if c.param == "?" then return st.avmt_stored end   -- AV4
	local code = c.param
	if self:fw() then   -- 08 R2.2: exactly 9 characters, x in 1-3, y in 0-1
		if #c.text ~= 9 then return UNDESCRIBED end
		code = c.text:sub(8, 9)
		if not code:match("^[1-3][01]$") then return UNDESCRIBED end
	elseif not AVMT_CODES[code] then
		return UNDESCRIBED
	end
	local conn = self.pjt.conn
	if code:sub(1, 1) == "1" or code:sub(1, 1) == "3" then   -- AV3: 11 and 31 blank, 10 and 30 light
		st.laser = code:sub(2, 2) == "0"
		self:act(st.laser and "laser:on" or "laser:off", "pjlink", conn)
	end
	if code:sub(1, 1) == "2" or code:sub(1, 1) == "3" then
		self:set_muted(code:sub(2, 2) == "1", "pjlink", conn, "avmt")
	elseif code == "10" and self.prof.switches["avmt10.unmutes"] then   -- AV9: AVMT 10 also unmutes
		local shared = self.prof.switches["mute.shared"]
		if (shared and st.muted) or (not shared and st.muted_avmt) then
			self:set_muted(false, "pjlink", conn, "avmt")
		end
	end
	st.avmt_stored = code
	self:act("avmt_store:" .. code, "pjlink", conn)
	return "OK", 0, self:fw() and "reply_first" or "act_first"
end

function PJ.SVOL(self, c)
	local up
	if self:fw() then
		up = last_char(c) == "1"   -- 08 R2.2: anything but 1 is a step down, `?` included
	elseif c.param == "0" or c.param == "1" then
		up = c.param == "1"
	else
		return UNDESCRIBED
	end
	self:step_volume(up and 1 or -1, "pjlink", self.pjt.conn)
	return self.prof.switches["pjlink.svol_reply"] == "none" and NO_REPLY or "OK"
end

function PJ.RCNC(self, c)
	local digit = c.param:sub(1, 1)   -- only character 7 counts (FW)
	if digit ~= "" and ("012345678"):find(digit, 1, true) then
		local cost = self:inject_cost()   -- PJ17: the injection is synchronous
		self:inject(RCNC_KEYS[tonumber(digit)], "pjlink", self.pjt.conn)
		return "OK", cost, "act_first"
	end
	if self:fw() and digit ~= "9" then return UNDESCRIBED end   -- 08: a non-digit or nothing: close
	return "ERR2", 0, "act_first"
end

local function query(self, c, value)
	if c.param == "?" or self:fw() then return value end   -- 08: the parameter is ignored
	return UNDESCRIBED
end

function PJ.INST(self, c) return query(self, c, self.st.identity.inst) end
function PJ.NAME(self, c) return query(self, c, self.st.settings.name) end
function PJ.INF1(self, c) return query(self, c, self.st.identity.inf1) end
function PJ.INF2(self, c) return query(self, c, self.st.identity.inf2) end
function PJ.INFO(self, c) return query(self, c, self.st.identity.info) end
function PJ.CLSS(self, c) return query(self, c, self.st.identity.clss) end
function PJ.SVER(self, c) return query(self, c, self.st.identity.sver) end
function PJ.RRES(self, c) return query(self, c, self.st.identity.rres) end

function PJ.IRES(self, c)   -- AV7
	local st = self.st
	local timing = st.foreground == "livetv" and (st.signal[st.source] or "") or ""
	if timing == "" then timing = self.prof.switches["pjlink.ires_unavailable"] end
	return query(self, c, timing)
end

-- The 4660 server: a thread per connection (§3, 08 R3) ------------------------------------

-- K2, 08 R3.3: connections are accepted in order, `k01.accept_pause_ms` apart.
function P:k01_kick()
	while self.modes.k01 == "serve" and #self.k01_queue > 0 do
		if self.k01_next_accept and self.cur < self.k01_next_accept then
			if not self.k01_kick_pending then
				self.k01_kick_pending = true
				self:after(self.k01_next_accept - self.cur, function(s)
					s.k01_kick_pending = false
					s:k01_kick()
				end)
			end
			return
		end
		local conn = table.remove(self.k01_queue, 1)
		conn.accepted = true
		self.k01_open[#self.k01_open + 1] = conn
		self:conn_entry(conn, "accept")
		conn.state = "idle"
		self:k01_wake(conn)
		local pause = self.prof.switches["k01.accept_pause_ms"]
		self.k01_next_accept = (pause and pause > 0) and (self.cur + pause) or nil
	end
end

function P:k01_later(conn, delay, fn)
	local gen = conn.gen
	return self:after(delay, function(s)
		if conn.gen == gen and not conn.closed then fn(s) end
	end)
end

function P:k01_wake(conn)
	if not conn.accepted or conn.closed or conn.state ~= "idle" or conn.read_pending then return end
	if conn.inbuf == "" and not conn.client_closed then return end
	conn.read_pending = true
	self:k01_later(conn, 0, function(s)
		conn.read_pending = false
		s:k01_read(conn)
	end)
end

function P:k01_remove(conn)
	for i, c in ipairs(self.k01_open) do
		if c == conn then
			table.remove(self.k01_open, i)
			return
		end
	end
end

function P:k01_end(conn, how, fault, note, event)
	if conn.closed then return end
	conn.closed = true
	conn.gen = conn.gen + 1
	self:k01_remove(conn)
	self:conn_entry(conn, "end", { how = how, fault = fault_mark(fault), note = note })
	if event then self:emit(conn, event) end
end

-- K3: one recv of at most 100 bytes, whatever has arrived, matched as a whole.
function P:k01_read(conn)
	if conn.state ~= "idle" then return end
	if conn.inbuf == "" then
		if conn.client_closed then   -- 08 R3.3: the thread returns without closing its socket
			return self:k01_end(conn, "peer_fin", nil, "socket left open")
		end
		return
	end
	local chunk = conn.inbuf:sub(1, M.CHUNK)
	conn.inbuf = conn.inbuf:sub(M.CHUNK + 1)
	conn.state = "busy"
	local before
	for _, rec in ipairs(self.fault_list) do
		if rec.kind == "reply_delay" and live(rec) and acts_on(rec, "k01") and rec.params.phase == "before_action"
			and cmd_matches(rec.match, self:k01_match(chunk)) then
			before = rec
			break
		end
	end
	if before then
		self:fault_use(before)
		self:conn_entry(conn, "rx", { bytes = escape(chunk), fault = fault_mark(before), note = "held before the action" })
		return self:k01_later(conn, before.params.ms, function(s) s:k01_execute(conn, chunk, before) end)
	end
	self:k01_execute(conn, chunk, nil)
end

function P:k01_execute(conn, chunk, before)
	self.capture = {}
	local r = self:k01_chunk(chunk, conn)
	local acts = self.capture
	self.capture = nil
	local after, lose, cut
	if not before then
		after = self:fault_find("reply_delay", "k01", r.row)
		if after and after.params.phase ~= "after_action" then after = nil end
		lose = self:fault_find("lose_reply", "k01", r.row)
		cut = not lose and self:fault_find("reset_mid_reply", "k01", r.row) or nil
		for _, f in ipairs({ after or false, lose or false, cut or false }) do
			if f then self:fault_use(f) end
		end
		self:conn_entry(conn, "rx", { bytes = escape(chunk), cmd = r.row, frame = r.row, verdict = r.verdict,
			fault = fault_mark(after or lose or cut) })
	end
	self:flush(acts)   -- what the chunk did, logged now, whatever happens to the reply
	local reply_first = r.order == "reply_first"
	local extra = after and after.params.ms or 0
	local function next_chunk(s)
		conn.state = "idle"
		s:k01_wake(conn)
	end
	if lose then
		return self:k01_later(conn, reply_first and 0 or r.delay, function(s)
			local th = val(lose.params["then"]) or "keep"
			if th == "rst" then return s:k01_end(conn, "rst", lose, "reply lost", "reset") end
			if th == "fin" then return s:k01_end(conn, "fin", lose, "reply lost", "closed") end
			s:conn_entry(conn, "tx", { bytes = "", fault = fault_mark(lose), note = "reply lost" })
			next_chunk(s)
		end)
	end
	self:k01_later(conn, reply_first and extra or (r.delay + extra), function(s)
		if r.reply ~= nil then
			if cut then
				local n = val(cut.params.bytes) or math.floor(#r.reply / 2)
				s:conn_entry(conn, "tx", { bytes = escape(r.reply:sub(1, n)), fault = fault_mark(cut) })
				s:emit(conn, "data", r.reply:sub(1, n))
				return s:k01_end(conn, "rst", cut, nil, "reset")
			end
			s:conn_entry(conn, "tx", { bytes = escape(r.reply), fault = fault_mark(after) })
			s:emit(conn, "data", r.reply)
		end
		if reply_first then return s:k01_later(conn, r.delay, next_chunk) end
		next_chunk(s)
	end)
end

-- §5 k01_close: every open 4660 connection closed now, with a FIN.
function P:k01_close_all(rec)
	local list = {}
	for _, c in ipairs(self.k01_open) do list[#list + 1] = c end
	for _, c in ipairs(list) do self:k01_end(c, "fin", rec, nil, "closed") end
end

-- The 4660 chunks: the model (K4 to K8, 08 R1, R3) --------------------------------------

-- K4: the row (or query) a chunk matches: its id, the row (or the query and its name), and a
-- wildcard row's value.
function P:k01_match(chunk)
	for _, name in ipairs(sorted_keys(self.prof.k01_queries)) do   -- K7: a known (or stand-in) query frame
		local q = self.prof.k01_queries[name]
		if val(q.frame) ~= nil and chunk == q.frame then return "query:" .. name, nil, q, name end
	end
	for _, row in ipairs(self.rows) do   -- step 1: the whole chunk, its CR included
		if row.match == "exact" and chunk == row.frame then return row.id, row end
	end
	local prefix = self.prof.switches["k01.wildcard"] == "prefix"
	for _, kind in ipairs({ { "digits3", 5 }, { "any2", 6 } }) do   -- steps 2 and 3
		if #chunk >= kind[2] then
			for _, row in ipairs(self.rows) do
				if row.match == kind[1] and chunk:sub(1, kind[2]) == row.fixed then
					local value = self:k01_wildcard_value(chunk, kind[1], prefix)
					if value ~= nil then return row.id, row, nil, nil, value end
				end
			end
		end
	end
	return nil
end

-- 08 R3.1: the value bytes as a decimal integer, a sign accepted.
local function java_int(text, fallback)
	if text:match("^[%+%-]?%d+$") then return tonumber(text) end
	return fallback
end

-- A wildcard row's value, or nil when the chunk does not match it (k01.wildcard).
function P:k01_wildcard_value(chunk, match, prefix)
	if prefix then   -- 08 R3.1: no length, digit or CR check; unparseable 0 (digits3) or -1 (any2)
		if match == "digits3" then return #chunk >= 8 and java_int(chunk:sub(6, 8), 0) or 0 end
		return #chunk >= 8 and java_int(chunk:sub(7, 8), -1) or -1
	end
	if #chunk ~= 9 or chunk:sub(9) ~= "\r" then return nil end   -- K4 strict: exactly one frame
	if match == "digits3" then
		local v = chunk:sub(6, 8)
		return v:match("^%d%d%d$") and tonumber(v) or nil
	end
	local v = chunk:sub(7, 8)
	return v:match("^%d%d$") and tonumber(v) or -1   -- K6: not two digits is out of range
end

local KEY_ROW = { ["key:"] = true, ["source:"] = true, ["foreground:"] = true }   -- 08 R3.2

local function key_row(action)
	return KEY_ROW[action:match("^(%a+:)") or ""] or false
end

-- K4 to K8, 08 R1.2 and R3: one chunk, as the Python model's k01_chunk.
function P:k01_chunk(chunk, conn)
	local sw = self.prof.switches
	local base = self.prof.timing.reply_ms
	local id, row, q, qname, value = self:k01_match(chunk)
	if not id then return { verdict = "unmatched", delay = base, order = "act_first" } end   -- K5
	if q then return self:k01_query(id, q, qname, base) end
	local action, ack = row.action or "none", row.ack
	local early = ack == "before" or (ack == "after" and sw["k01.ack_before_effect"] and key_row(action))
	local reply = ACK   -- K6: after, before
	if ack == "nak" then
		reply = NAK   -- 08 R1.2: a NAK even on success
	elseif ack == "none" then
		reply = nil   -- 08 R1.2: stubs, rows without a handler, key 202
	end
	if (id == "volume_up" or id == "volume_down") and not sw["k01.ack_volume"] then
		reply = nil   -- AV9: the volume steps are not acknowledged
	end
	local r = { reply = reply, row = id, verdict = "ok", delay = base, order = early and "reply_first" or "act_first" }
	if action == "none" then
		return r   -- an empty stub or no handler (08 R1.2)
	elseif action:sub(1, 4) == "key:" then
		local cost = self:inject_cost()
		self:inject(action:sub(5), "k01", conn)
		if not early and reply ~= nil then r.delay = base + cost end   -- K6: the ACK waits for the injection
	elseif action:sub(1, 7) == "source:" then
		self:select_source(action:sub(8), "k01", conn, true)
	elseif action:sub(1, 11) == "foreground:" then
		self:set_foreground(action:sub(12), "k01", conn)
	elseif action == "mute:on" or action == "mute:off" then
		self:set_muted(action == "mute:on", "k01", conn)
	elseif action:sub(-4) == ":set" then
		local field = action:sub(1, -5)
		local top = (field == "volume" and sw["volume.max"]) or (field == "picture_mode" and 9) or nil
		local mode = sw["k01.out_of_range"]
		if top and mode == "ignore" then   -- 08 R1.2, R3.1: these rows are stubs, whatever the value
			return { row = id, verdict = "ok", delay = base, order = "act_first" }
		end
		if top and (value < 0 or value > top) then   -- K6, k01.out_of_range
			if mode ~= "clamp" then
				return { reply = mode == "nak" and NAK or nil, row = id, verdict = "ok", delay = base, order = "act_first" }
			end
			value = math.max(0, math.min(top, value))
		end
		self.st[field] = value
		self:act(field .. ":" .. string.format("%d", value), "k01", conn)
	else
		error("fake_projector: k01_table row " .. id .. " has an action the Lua fake does not know: " .. action, 0)
	end
	return r
end

function P:k01_query(id, q, name, base)
	local st = self.st
	local reply = self.prof.switches["k01.query_ack"] == "before" and ACK or ""
	if val(q.reply) ~= nil then
		local values = { volume = string.format("%d", st.volume), muted = st.muted and "1" or "0",
			mac = mac_text(st.identity.mac, "lower"), name = st.settings.name, source = st.source,
			temperature = tostring(TEMPERATURE) }
		reply = reply .. q.reply:gsub("{(%a+)}", function(k) return values[k] end)
	end
	return { reply = reply ~= "" and reply or nil, row = id, verdict = "ok", delay = base, order = "act_first",
		query = name }
end

-- The holder (§5 holder, wedged) -------------------------------------------------------

function P:holder_fault()
	return self:fault_find("wedged", "pjlink") or self:fault_find("holder", "pjlink")
end

function P:holder_start()
	if not self.holder then self.holder = { rounds = 0 } end
	self:holder_connect()
end

function P:holder_stop()
	local h = self.holder
	self.holder = nil
	if h and h.conn and not h.conn.done then
		h.conn.done = true
		self:client_close(h.conn)
	end
end

-- A round: connect to the own PJLink port (a refused or silent port: wait until it opens).
function P:holder_connect()
	local h = self.holder
	if not h or h.conn or h.gap then return end
	local rec = self:holder_fault()
	if not rec then
		self.holder = nil
		return
	end
	local mode = self.modes.pjlink
	if mode ~= "serve" and mode ~= "backlog" then
		h.waiting = true
		return
	end
	h.waiting = false
	local n = self:ephemeral("h")
	local conn = { id = "holder" .. n, server = "pjlink", holder = true, rec = rec, inbuf = "", rbuf = "", gen = 0,
		peer = self.host .. ":" .. (60000 + n) }
	h.conn = conn
	if not self:connect(conn) then
		h.conn = nil
		h.waiting = true
	end
end

function P:holder_event(conn, kind)
	if conn.done then return end
	if kind == "data" and not conn.greeted then
		conn.greeted = true
		if conn.rec.kind == "wedged" then return end   -- never lets go
		self:after(conn.rec.params.hold_s * 1000, function(s)
			if not conn.done then s:holder_release(conn) end
		end)
	elseif kind == "closed" or kind == "reset" or kind == "refused" then
		self:holder_round_end(conn, true)
	end
end

function P:holder_release(conn)
	local ends = conn.rec.params.ends_with
	if ends == "close" then
		self:client_close(conn)
		return self:holder_round_end(conn, false)
	end
	if not ends:match("[\r\n]$") then ends = ends .. "\r" end
	self:deliver_in(conn, ends)
	self:after(2000, function(s)   -- the holder waits for the reply, then closes (pjlink.py HOLDER_REPLY_S)
		if not conn.done then
			s:client_close(conn)
			s:holder_round_end(conn, false)
		end
	end)
end

function P:holder_round_end(conn, ended)
	if conn.done then return end
	conn.done = true
	local h = self.holder
	if not h or h.conn ~= conn then return end
	h.conn = nil
	h.rounds = h.rounds + 1
	local rec = conn.rec
	local last = false
	for _, r in ipairs(self.fault_list) do
		if r == rec then
			last = self:fault_use(rec)
			local rep = val(rec.params["repeat"])
			if (rec.kind == "wedged" and ended) or (rep and h.rounds >= rep) then
				self:fault_drop(rec)
				last = true
			end
		end
	end
	if last and not self:holder_fault() then
		self.holder = nil
		return
	end
	local gap = rec.kind == "wedged" and 0 or rec.params.gap_s * 1000
	h.gap = true
	self:after(gap, function(s)
		h.gap = false
		if s.holder == h then s:holder_connect() end
	end)
end

-- Several projectors on one network (ID4) -------------------------------------------------------------

-- fake_projector.network({ pj1, pj2, ... }): one transport over several projectors, so that the runtime
-- (or a scenario runner) talks to a small LAN: a connect goes to the unit that answers at the address it
-- names (the first one, when two claim it), a datagram to that address reaches that unit, a broadcast
-- reaches every unit (each answers for itself, a dual-homed unit once per address), and an address no
-- unit answers at stays silent, as the socket bridge's unrouted hosts do. A UDP listener of the runtime
-- is every unit's. The units keep their own state, log and faults: drive a unit through the object
-- net:unit(i). Attached to a runtime, every unit runs on its clock; alone, each on its own, moved
-- together by net:advance(ms).
local N = {}
N.__index = N

function M.network(list)
	assert(type(list) == "table" and #list >= 1, "fake_projector.network({ pj1, pj2, ... })")
	local self = setmetatable({ members = {}, owner = {}, listeners = {} }, N)
	for i, pj in ipairs(list) do
		self.members[i] = pj
		pj.network = self
	end
	return self
end

function N:unit(i)
	return self.members[i]
end

function N:attach(fake, c4)
	c4 = c4 or rawget(_G, "C4")
	for _, pj in ipairs(self.members) do pj:attach(nil, c4) end
	if fake ~= nil then fake.set_net_transport(self) end
	return self
end

-- The runtime the members were attached to was restarted: every member follows (P:rebind).
function N:rebind(new_c4, old_c4)
	for _, pj in ipairs(self.members) do pj:rebind(new_c4, old_c4) end
end

function N:now_ms()
	return self.members[1]:now_ms()
end

function N:advance(ms)
	if self.members[1].c4 then return self.members[1].c4.advance(ms) end
	for _, pj in ipairs(self.members) do pj:advance(ms) end
end

function N:tcp_connect(h)
	assert(type(h) == "table" and h.id ~= nil and h.host and h.port, "fake_projector: tcp_connect({id, host, port})")
	for _, pj in ipairs(self.members) do
		if pj:answers_at(h.host) then
			self.owner[h.id] = pj
			return pj:tcp_connect(h)
		end
	end
	return true   -- no unit there: silent
end

function N:tcp_send(id, data)
	local pj = self.owner[id]
	if not pj then return nil, "not connected" end
	return pj:tcp_send(id, data)
end

function N:tcp_close(id)
	local pj = self.owner[id]
	self.owner[id] = nil
	if pj then return pj:tcp_close(id) end
	return true
end

function N:udp_send(host, port, data, opts)
	local verdict, first
	for _, pj in ipairs(self.members) do
		local _, v = pj:udp_send(host, port, data, opts)
		first = first or v
		if v == "woke" then verdict = v end
	end
	return true, verdict or first
end

function N:udp_listen(port)
	if self.listeners[port] then return nil, "port " .. tostring(port) .. " is in use" end
	self.listeners[port] = true
	for _, pj in ipairs(self.members) do pj:udp_listen(port) end
	return true
end

function N:udp_unlisten(port)
	self.listeners[port] = nil
	for _, pj in ipairs(self.members) do pj:udp_unlisten(port) end
	return true
end

function N:arp(host)
	for _, pj in ipairs(self.members) do
		local mac = pj:arp(host)
		if mac then return mac end
	end
	return nil
end

function N:next_due()
	local best
	for _, pj in ipairs(self.members) do
		local d = pj:next_due()
		if d and (best == nil or d < best) then best = d end
	end
	return best
end

function N:take_due(now_ms)
	local out = {}
	for i, pj in ipairs(self.members) do
		for _, ev in ipairs(pj:take_due(now_ms)) do
			ev.unit = i
			out[#out + 1] = ev
		end
	end
	table.sort(out, function(a, b)
		if a.at_ms ~= b.at_ms then return a.at_ms < b.at_ms end
		return a.unit < b.unit
	end)
	for _, ev in ipairs(out) do ev.unit = nil end
	return out
end

return M

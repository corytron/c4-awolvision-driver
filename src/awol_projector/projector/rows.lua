-- The computed rows of Composer: Status, Attention and Control Ports, from
-- what the running objects report (docs/v1-design.md sections 10.1, 10.3;
-- V61, V62). Moved unchanged out of driver.lua (wave 0's pure move); agent
-- P11 owns it from here and adds the address states and items.
--
-- Pure: every function takes the context the driver builds,
--   { O = objects, S = driver state, A = attention flags,
--     address = function, now = function, epoch = function }
-- and reads nothing else; no C4 call, no state of its own.

local texts = require("projector.texts")

local M = {}

-- Status (section 10.1), from what the objects report.
function M.status(ctx)
	local O, S = ctx.O, ctx.S
	local now = ctx.now
	local st, info = O.power:state(), O.identity:info()
	local pj = O.transport:health("pjlink")
	return {
		os_old = S.os_old, min_os = texts.MIN_OS, address = ctx.address(),
		held = info.held and info.verdict == "mismatch", other_line = info.family == "other",
		power = st.observed, elapsed_ms = now() - (st.since or now()), since = st.since_epoch,
		input = (O.inputs:current()), pjlink = pj and pj.state, wake_failed_at = st.wake_failed_at,
		wake_again = st.will_wake,
	}
end

-- The PJLink items of Attention (section 10.3), from the two servers' health (section 6.2).
local function port_items(O, add)
	local pj, k = O.transport:health("pjlink").state, O.transport:health("k01").state
	if pj == "off" then
		add("pjlink_off")
	elseif pj == "auth_required" then
		add("password_needed")
	elseif pj == "auth_rejected" then
		add("password_refused")
	elseif (pj == "busy" or pj == "resting") and k == "mute" then
		add("hung")
	elseif pj == "busy" or pj == "resting" then
		add("pjlink_held")
	end
end

-- The identity's items of Attention (section 10.3).
local function identity_items(ctx, add, info)
	local A, S = ctx.A, ctx.S
	if info.verdict == "mismatch" then
		add("another_device", { address = ctx.address(), seen = info.reported or info.arp, stored = info.stored or info.mac })
	end
	if info.moved then add("moved", { address = info.moved }) end
	if A.reset then add("settings_reset", { old = A.reset.old, new = A.reset.new, controller = S.controller }) end
	if A.wake_failed then add("wake_failed") end
	if A.no_mac and not info.mac then add("no_mac") end
	if A.wake_failed and info.verdict == "unverified" then add("other_segment") end
	if info.wifi then add("wifi") end
end

-- Attention (section 10.3): the list of items, in order.
function M.attention(ctx)
	local O, S, A = ctx.O, ctx.S, ctx.A
	local items = {}
	local function add(key, item)
		item = item or {}
		item.key = key
		items[#items + 1] = item
	end
	port_items(O, add)
	identity_items(ctx, add, O.identity:info())
	local ls = O.listener:status()
	if ls.bound and (A.missed or 0) >= 2 then add("notifications", { controller = S.controller }) end
	if not ls.bound and ls.err and ls.err ~= "switched off" then add("udp_taken") end
	if A.controller_moved then add("controller_moved", { controller = S.controller }) end
	return items
end

-- Control Ports (section 10.1): the text of the row.
function M.ports(ctx)
	local O = ctx.O
	return texts.ports({ pjlink = O.transport:health("pjlink"), k01 = O.transport:health("k01"),
		udp = O.listener:status(), now = ctx.now(), epoch = ctx.epoch() })
end

return M

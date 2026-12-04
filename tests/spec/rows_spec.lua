-- projector/rows.lua (docs/v1-design.md §10.1, §10.3, §10.4, §10.6; V61, V62; docs/address-follow-design.md
-- §12.3 and §12.5): the Status, Attention and Control Ports rows as pure functions of what the objects report,
-- against doubles of address:info(), listener:status() and hub:role(). v1's rows stay as they were; the
-- address states, the six address items and the UDP part for the hub are the amendments of 2026-12-03.
-- Placeholders only: projector 10.0.2.160 (moved 10.0.2.161), a second unit 10.0.2.162, controller 10.0.2.10,
-- MAC 00:00:5e:00:53:01 (the second unit :53:02), devices 1204 and up, "Example Room".

local rows = require("projector.rows")
local texts = require("projector.texts")

local MAC = "00:00:5e:00:53:01"
local MAC2 = "00:00:5e:00:53:02"
local HDMI1 = { video = 1000, audio = 3000, name = "HDMI 1", pj = "31", var = "HDMI 1" }

local function at(h, m, s)
	return os.time({ year = 2026, month = 12, day = 3, hour = h, min = m, sec = s or 0 })
end

local NOW_EPOCH = at(21, 2)
local NOW_MS = 100000

-- A world of doubles: the objects rows.lua reads, and the context it is given. Tests change the tables of `w`
-- and ask for a fresh context.
local function new_world()
	local w = {
		power = { observed = "OFF", since = NOW_MS - 5000, since_epoch = at(21, 14), will_wake = false },
		identity = { held = false, verdict = "same", mac = MAC, family = "ltv" },
		health = { pjlink = { state = "ok" }, k01 = { state = "ok" } },
		input = nil,
		listener = { bound = true, receiving = true, role = "none", last = { epoch = NOW_EPOCH } },
		info = nil,       -- address:info(); nil: no address object is wired (v1)
		hub = nil,        -- { role = ..., hub = ..., devices = n }
		S = { controller = "10.0.2.10" },
		A = {},
		bound = "10.0.2.160",
		now = NOW_MS,
		epoch = NOW_EPOCH,
		calls = {},
	}
	function w.ctx()
		local O = {
			power = { state = function() return w.power end },
			identity = { info = function() return w.identity end },
			transport = { health = function(_, name) return w.health[name] end },
			inputs = { current = function() return w.input end },
			listener = { status = function() return w.listener end },
		}
		if w.info ~= nil then
			O.address = { info = function()
				w.calls[#w.calls + 1] = "info"
				if type(w.info) == "function" then return w.info() end
				return w.info
			end }
		end
		if w.hub ~= nil then
			O.hub = {
				role = function() return w.hub.role, w.hub.hub end,
				info = w.hub.devices ~= nil and function()
					return { role = w.hub.role, hub = w.hub.hub, devices = w.hub.devices }
				end or nil,
			}
		end
		return { O = O, S = w.S, A = w.A, address = function() return w.bound end,
			now = function() return w.now end, epoch = function() return w.epoch end }
	end
	return w
end

-- address:info() of a device with no address that has never held one (armed), and of one that has an address.
local function armed(extra)
	local i = { state = "armed", ever = false, switch = true, listening = true, settling = false, verified = true,
		found = {}, more = 0 }
	for k, v in pairs(extra or {}) do i[k] = v end
	return i
end

local function addressed(extra)
	local i = { state = "idle", ever = true, address = "10.0.2.160", switch = true, listening = true, settling = false,
		verified = true, found = {}, more = 0, follows_left = 3 }
	for k, v in pairs(extra or {}) do i[k] = v end
	return i
end

-- Status as Composer will show it: rows.status's table through texts.status, as sf:status writes it.
local function status_text(w)
	local s = rows.status(w.ctx())
	return texts.status(s), s
end

local function keys(items)
	local out = {}
	for i, item in ipairs(items) do out[i] = item.key end
	return out
end

local function item(items, key)
	for _, it in ipairs(items) do
		if it.key == key then return it end
	end
	return nil
end

describe("projector.rows", function()
	local w
	before_each(function()
		w = new_world()
	end)

	describe("Status, v1's rows unchanged (section 10.1)", function()
		local function say(mutate)
			mutate(w)
			return (status_text(w))
		end

		it("says what each state of the power machine says", function()
			assert.equal("Off since 21:14", say(function() end))
			assert.equal("Reading the projector at 10.0.2.160…", say(function(x) x.power.observed = "UNKNOWN" end))
			assert.equal("Waking the projector (35 s)", say(function(x)
				x.power.observed, x.power.since = "WAKING", NOW_MS - 35000
			end))
			assert.equal("Projector starting (12 s)", say(function(x)
				x.power.observed, x.power.since = "BOOTING", NOW_MS - 12000
			end))
			assert.equal("On, HDMI 1", say(function(x) x.power.observed, x.input = "ON", HDMI1 end))
			assert.equal("On, Android home or app", say(function(x) x.input = "android" end))
			assert.equal("On, HDMI 1 (PJLink busy)", say(function(x)
				x.input = HDMI1
				x.health.pjlink.state = "busy"
			end))
			assert.equal("Turning off (8 s)", say(function(x)
				x.power.observed, x.power.since = "SHUTTING_DOWN", NOW_MS - 8000
				x.health.pjlink.state = "ok"
			end))
			assert.equal("Turning off; will wake again", say(function(x) x.power.will_wake = true end))
			assert.equal("Not answering as a projector at 10.0.2.160 since 21:14", say(function(x)
				x.power.observed, x.power.will_wake = "UNREACHABLE", false
			end))
		end)

		it("says an identity held, another AWOL line, an old controller and no address as before", function()
			assert.equal("10.0.2.160 answers as another device: no command is sent (reads continue)", say(function(x)
				x.identity.held, x.identity.verdict = true, "mismatch"
			end))
			assert.equal("Another AWOL projector line answers at 10.0.2.160: this driver controls the LTV series",
				say(function(x) x.identity.held, x.identity.verdict, x.identity.family = false, "same", "other" end))
			assert.equal("Needs controller OS 3.3.0 or later", say(function(x)
				x.identity.family, x.S.os_old = "ltv", true
			end))
			assert.equal("No address: identify the projector under Connections ▸ Network", say(function(x)
				x.S.os_old, x.bound = nil, nil
			end))
		end)

		it("is the same table as before when no address object is wired, plus report_at", function()
			w.power.observed, w.power.report_at = "BOOTING", NOW_EPOCH + 18
			local s = rows.status(w.ctx())
			assert.same({ os_old = nil, min_os = texts.MIN_OS, address = "10.0.2.160", held = false, other_line = false,
				power = "BOOTING", elapsed_ms = 5000, since = at(21, 14), input = nil, pjlink = "ok", wake_failed_at = nil,
				wake_again = false, report_at = NOW_EPOCH + 18 }, s)
			assert.same({}, w.calls, "no address object: nothing asked of it")
		end)

		it("passes the epoch the proxy ON will go as report_at, for the suffix texts.status adds", function()
			w.power.observed, w.power.report_at = "ON", at(21, 2, 18)
			w.input = "android"
			assert.equal("On, Android home or app; Control4 told it is on at 21:02:18", (status_text(w)))
			w.info = addressed()
			local text, s = status_text(w)
			assert.equal("On, Android home or app; Control4 told it is on at 21:02:18", text)
			assert.equal(at(21, 2, 18), s.report_at)
		end)
	end)

	describe("Status, the address states (section 10.6)", function()
		-- Each row: the fields rows.lua hands texts_address (`s.find`, its kind and fields), and the words of
		-- section 10.6 they come out as.
		local function say(info, mutate)
			w.info, w.bound = info, nil
			if mutate then mutate(w) end
			local text, s = status_text(w)
			return text, s.find
		end

		it("armed, nothing found yet", function()
			local text, find = say(armed())
			assert.equal("No address yet: looking for the projector on the network", text)
			assert.same({ kind = "looking" }, find)
			-- a search the listener refused (the 60 s gap, the hourly cap) is not an answer either
			assert.same({ kind = "looking" }, select(2, say(armed({ discovery = { kind = "none", why = "search_gap",
				at = NOW_EPOCH } }))))
			-- a decision to adopt that is still under way
			assert.same({ kind = "looking" }, select(2, say(armed({ discovery = { kind = "adopt",
				value = { address = "10.0.2.160" }, count = 1 } }))))
		end)

		it("armed, the last search found none", function()
			local text, find = say(armed({ searched_at = at(21, 2), next_search_at = at(21, 17),
				discovery = { kind = "none", why = "nothing", at = at(21, 2), count = 0 } }))
			assert.equal("No address yet: no projector answered at 21:02 (it answers only while on, with PJLink switched on); "
				.. "searching again at 21:17", text)
			assert.same({ kind = "none_found", at = at(21, 2), next_at = at(21, 17) }, find)
			assert.same({ kind = "none_found" }, select(2, say(armed({ discovery = { kind = "none", why = "nothing",
				count = 0 } }))), "no times known: none handed over")
		end)

		it("armed, a candidate could not be checked", function()
			local text, find = say(armed({ next_search_at = at(21, 5), searched_at = at(21, 2),
				discovery = { kind = "none", why = "busy", value = { address = "10.0.2.160", class = "busy" }, count = 1 } }))
			assert.equal("No address yet: a projector answered at 10.0.2.160 but could not be checked (PJLink busy); "
				.. "trying again at 21:05", text)
			assert.same({ kind = "unchecked", address = "10.0.2.160", status = "busy", next_at = at(21, 5) }, find)
			-- silent on TCP is the same row with its own cause (the words are texts_address's)
			local _, silent = say(armed({ next_search_at = at(21, 5),
				discovery = { kind = "none", why = "unreachable", value = { address = "10.0.2.160" }, count = 1 } }))
			assert.same({ kind = "unchecked", address = "10.0.2.160", status = "unreachable", next_at = at(21, 5) }, silent)
			-- no time of the next search known: none handed over
			assert.same({ kind = "unchecked", address = "10.0.2.160", status = "busy" }, select(2, say(armed({
				discovery = { kind = "none", why = "busy", value = { address = "10.0.2.160" }, count = 1 } }))))
		end)

		it("armed, a candidate checked too often: the next try is the cap's end, never before the next search", function()
			-- 21:02 plus 63 minutes is 22:05, on the finder's monotonic clock, converted by the context's two clocks
			local capped = { address = "10.0.2.160", class = "busy", capped = true, next_at = NOW_MS + 63 * 60 * 1000 }
			local text, find = say(armed({ next_search_at = at(21, 17), discovery = { kind = "none", why = "capped",
				value = capped, count = 1 } }))
			assert.equal("No address yet: a projector at 10.0.2.160 was checked too often this hour; next try at 22:05", text)
			assert.same({ kind = "capped", address = "10.0.2.160", next_at = at(22, 5) }, find)
			-- the next search after the cap ends: that one is the next try
			assert.equal(at(22, 20), select(2, say(armed({ next_search_at = at(22, 20), discovery = { kind = "none",
				why = "capped", value = capped, count = 1 } }))).next_at)
			-- no search planned: the cap's end alone
			assert.equal(at(22, 5), select(2, say(armed({ discovery = { kind = "none", why = "capped", value = capped,
				count = 1 } }))).next_at)
			assert.is_nil(select(2, say(armed({ discovery = { kind = "none", why = "capped",
				value = { address = "10.0.2.160" }, count = 1 } }))).next_at)
		end)

		it("armed, the candidate an adoption could not take reads like the one the decision named", function()
			local text, find = say(armed({ next_search_at = at(21, 5),
				discovery = { kind = "adopt", value = { address = "10.0.2.160" }, count = 1 },
				candidate = { address = "10.0.2.160", status = "busy" } }))
			assert.equal("No address yet: a projector answered at 10.0.2.160 but could not be checked (PJLink busy); "
				.. "trying again at 21:05", text)
			assert.equal("unchecked", find.kind)
			assert.equal("No address yet: a projector at 10.0.2.162 asks for a PJLink password and was not checked: type the "
				.. "address of this device's projector", (say(armed({ candidate = { address = "10.0.2.162",
				status = "password" } }))))
			-- the finder's clock again, for a candidate checked too often
			find = select(2, say(armed({ candidate = { address = "10.0.2.160", status = "capped",
				next_at = NOW_MS + 63 * 60 * 1000 } })))
			assert.same({ kind = "capped", address = "10.0.2.160", next_at = at(22, 5) }, find)
			assert.same({ kind = "looking" }, select(2, say(armed({ candidate = { address = "10.0.2.160",
				status = "edited" } }))), "a reason that is not a check")
		end)

		it("armed, a candidate asks for a password", function()
			local text, find = say(armed({ discovery = { kind = "none", why = "password",
				value = { address = "10.0.2.162" }, count = 1 } }))
			assert.equal("No address yet: a projector at 10.0.2.162 asks for a PJLink password and was not checked: type "
				.. "the address of this device's projector", text)
			assert.same({ kind = "password", address = "10.0.2.162" }, find)
		end)

		it("armed, several eligible", function()
			local list = { { address = "10.0.2.160", class = "eligible" }, { address = "10.0.2.162", class = "eligible" } }
			local text, find = say(armed({ discovery = { kind = "offers", value = list, count = 3 } }))
			assert.equal("No address: 2 projectors answered; type the address of this one (see Found Projectors)", text)
			assert.same({ kind = "several", n = 2 }, find, "the eligible ones, not all heard")
			assert.equal(3, select(2, say(armed({ discovery = { kind = "offers", count = 3 } }))).n)
		end)

		it("armed, the only one found is claimed", function()
			local text, find = say(armed({ discovery = { kind = "none", why = "claimed", count = 1,
				value = { address = "10.0.2.160", class = "claimed", claimed_by = 1204, claimed_name = "Example Room" } } }))
			assert.equal("No address: the only projector found is controlled by device 1204 (Example Room)", text)
			assert.same({ kind = "claimed", device = 1204, room = "Example Room" }, find)
			assert.equal("No address: the only projector found is controlled by device 1204", (say(armed({
				discovery = { kind = "none", why = "claimed", count = 1,
					value = { address = "10.0.2.160", class = "claimed", claimed_by = "1204" } } }))))
		end)

		it("armed, one eligible, not adopted by itself", function()
			local function why(key)
				return say(armed({ discovery = { kind = "offer", why = key, count = 1,
					value = { address = "10.0.2.160", class = "eligible", model = "LTV-3500Pro" } } }))
			end
			local head = "No address: a projector answered at 10.0.2.160 (LTV-3500Pro) but this driver does not pick it by "
				.. "itself ("
			local tail = "); click Use This Address, or type the address"
			assert.equal(head .. "other devices of this driver exist" .. tail, (why("other_devices")))
			assert.equal(head .. "another projector asked for a password" .. tail, (why("password")))
			assert.equal(head .. "automatic address finding is off on this controller software until it has been checked "
				.. "here" .. tail, (why("build_not_measured")))
			w.S.os_version = "4.0.1"
			local text, find = why("build_not_measured")
			assert.equal(head .. "automatic address finding is off on this controller software (4.0.1) until it has been "
				.. "checked here" .. tail, text)
			assert.same({ kind = "not_picked", address = "10.0.2.160", model = "LTV-3500Pro", why = "build_not_measured",
				version = "4.0.1" }, find)
			-- the other keys of the finder and the address module are handed over as they are
			for _, key in ipairs({ "devices_unknown", "unresolved", "adopt_off", "write_refused", "address_switched_off" }) do
				assert.equal(key, select(2, why(key)).why)
			end
		end)

		it("armed, the one found is not eligible", function()
			local function none(why_, entry)
				return say(armed({ discovery = { kind = "none", why = why_, value = entry, count = 1 } }))
			end
			local text, find = none("other_model", { address = "10.0.2.162", model = "LTV-2500" })
			assert.equal("No address: a projector answered at 10.0.2.162 but is not an LTV-3500 Pro (LTV-2500); type its "
				.. "address to use it", text)
			assert.same({ kind = "not_eligible", address = "10.0.2.162", class = "other_model", model = "LTV-2500" }, find)
			-- the bare family name is no model name: nothing is handed over for the words "an LTV with no model name"
			assert.is_nil(select(2, none("other_model", { address = "10.0.2.162" })).model)
			assert.is_nil(select(2, none("other_model", { address = "10.0.2.162", model = "LTV" })).model)
			text, find = none("outside", { address = "10.0.2.162" })
			assert.equal("No address: a projector answered at 10.0.2.162 but is outside this controller's network; type its "
				.. "address under Connections ▸ Network", text)
			assert.same({ kind = "not_eligible", address = "10.0.2.162", class = "outside" }, find)
			-- a stranger and another unit: the classes of Found Projectors, the words texts_address's
			assert.same({ kind = "not_eligible", address = "10.0.2.170", class = "not_ltv" },
				select(2, none("not_ltv", { address = "10.0.2.170" })))
			assert.same({ kind = "not_eligible", address = "10.0.2.162", class = "other_unit" },
				select(2, none("other_unit", { address = "10.0.2.162" })))
		end)

		it("armed, a typed MAC that nothing answers to", function()
			local _, find = say(armed({ searched_at = at(21, 2), next_search_at = at(21, 17),
				discovery = { kind = "none", why = "override_missing", value = MAC, count = 0 } }))
			assert.same({ kind = "override_missing", mac = MAC }, find)
		end)

		it("armed, nothing can be heard", function()
			local want = "No address: type the projector's address under Connections ▸ Network (searching needs UDP 4352, "
				.. "which another driver holds)"
			local text, find = say(armed({ listening = false }))
			assert.equal(want, text)
			assert.same({ kind = "no_listener" }, find)
			assert.equal(want, (say(armed({ discovery = { kind = "none", why = "not_listening", at = NOW_EPOCH } }))))
			-- nothing is searched, so whatever an earlier round decided is not what Status says now
			assert.equal(want, (say(armed({ listening = false, discovery = { kind = "none", why = "nothing", count = 0 } }))))
		end)

		it("stopped, or the switch Off, with no address", function()
			local want = "No address: identify the projector under Connections ▸ Network"
			local text, find = say({ state = "stopped", ever = true, switch = true, listening = true })
			assert.equal(want, text)
			assert.is_nil(find)
			text, find = say(armed({ switch = false, discovery = { kind = "none", why = "nothing", count = 0 } }))
			assert.equal(want, text)
			assert.is_nil(find)
		end)

		it("a follow under way", function()
			w.info, w.bound = addressed({ address = "10.0.2.161", wrote = { address = "10.0.2.161", from = "10.0.2.160",
				mac = MAC, at = NOW_EPOCH, how = "follow", confirmed = false }, verified = false, settling = true }), "10.0.2.161"
			local text, s = status_text(w)
			assert.equal("Moving to 10.0.2.161: checking that it is the same projector", text)
			assert.equal("10.0.2.161", s.following)
			-- a re-apply after a restart is a move too, and it wins over an identity that is held meanwhile
			w.info.wrote.how = "reapply"
			w.identity.held, w.identity.verdict = true, "mismatch"
			assert.equal("Moving to 10.0.2.161: checking that it is the same projector", (status_text(w)))
			-- once confirmed, an adoption or a click, it is the power state's words again
			w.identity.held, w.identity.verdict = false, "same"
			w.info.wrote.confirmed = true
			assert.equal("Off since 21:14", (status_text(w)))
			w.info.wrote = { address = "10.0.2.161", at = NOW_EPOCH, how = "adopt", confirmed = false, mac = MAC }
			assert.equal("Off since 21:14", (status_text(w)))
			w.info.wrote = { address = "10.0.2.161", at = NOW_EPOCH, how = "click", confirmed = true }
			assert.equal("Off since 21:14", (status_text(w)))
		end)

		it("not answering while the address was changed and is pending", function()
			w.info = addressed({ state = "pending", pending = { address = "10.0.2.160", at = at(21, 2) } })
			w.power.observed, w.power.since_epoch = "UNREACHABLE", at(14, 2)
			local text, s = status_text(w)
			assert.equal("Not answering as a projector at 10.0.2.160 since 14:02 (the address was changed at 21:02; not "
				.. "moved automatically)", text)
			assert.equal(at(21, 2), s.changed_at)
			-- only while it is not answering, and not over an identity that is held
			w.power.observed, w.power.since_epoch = "OFF", at(21, 14)
			assert.equal("Off since 21:14", (status_text(w)))
			w.power.observed, w.power.since_epoch = "UNREACHABLE", at(14, 2)
			w.identity.held, w.identity.verdict = true, "mismatch"
			assert.equal("10.0.2.160 answers as another device: no command is sent (reads continue)", (status_text(w)))
			w.identity.held, w.identity.verdict = false, "same"
			w.info.pending = nil
			assert.equal("Not answering as a projector at 10.0.2.160 since 14:02", (status_text(w)))
			-- a pending record with no time (a row read back by a restore) hands nothing over
			w.info.pending = { address = "10.0.2.160", at = 0 }
			assert.is_nil(select(2, status_text(w)).changed_at)
		end)

		it("a hold pending: the epoch Control4 will be told, for the suffix of Starting and On", function()
			w.info = addressed()
			w.power.observed, w.power.since, w.power.report_at = "BOOTING", NOW_MS - 12000, at(21, 2, 18)
			local text, s = status_text(w)
			assert.equal("Projector starting (12 s); Control4 told it is on at 21:02:18", text)
			assert.equal(at(21, 2, 18), s.report_at)
			w.power.observed, w.input = "ON", "android"
			assert.equal("On, Android home or app; Control4 told it is on at 21:02:18", (status_text(w)))
			w.power.report_at = nil
			assert.equal("On, Android home or app", (status_text(w)))
		end)

		it("keeps the power state's words for a device with an address, whatever an earlier search decided", function()
			w.info = addressed({ discovery = { kind = "offers", count = 2, value = { {}, {} } },
				offer = { address = "10.0.2.161", why = "pending", typed = "10.0.2.160", time = at(21, 2) } })
			local text, s = status_text(w)
			assert.equal("Off since 21:14", text)
			assert.is_nil(s.find)
		end)

		it("an old controller says so before anything else", function()
			w.info, w.bound, w.S.os_old = armed(), nil, true
			local text, s = status_text(w)
			assert.equal("Needs controller OS 3.3.0 or later", text)
			assert.is_nil(s.find)
		end)

		it("is not misled by an address object that says armed while the page holds an address", function()
			w.info = armed({ discovery = { kind = "none", why = "nothing", count = 0 } })
			local text, s = status_text(w)
			assert.equal("Off since 21:14", text)
			assert.is_nil(s.find)
		end)

		it("survives an address object that fails or answers nothing readable", function()
			w.info, w.bound = function() error("boom") end, nil
			local s
			assert.has_no.errors(function() s = rows.status(w.ctx()) end)
			assert.is_nil(s.find)
			assert.equal("No address: identify the projector under Connections ▸ Network", texts.status(s))
			w.info = function() return "not a table" end
			assert.has_no.errors(function() s = rows.status(w.ctx()) end)
			assert.is_nil(s.find)
		end)

		it("does not change what the address object reported", function()
			local function make()
				return armed({ discovery = { kind = "offers", count = 2, value = { { address = "10.0.2.160" }, {} } } })
			end
			local info = make()
			w.info, w.bound = info, nil
			rows.status(w.ctx())
			rows.attention(w.ctx())
			assert.same(make(), info)
		end)
	end)

	describe("Attention, v1's items (section 10.3)", function()
		it("is None for a healthy projector: no items", function()
			assert.same({}, rows.attention(w.ctx()))
			w.info = addressed()
			assert.same({}, rows.attention(w.ctx()))
		end)

		it("lists the PJLink items from the two servers' health", function()
			for state, key in pairs({ off = "pjlink_off", auth_required = "password_needed", auth_rejected = "password_refused",
				busy = "pjlink_held", resting = "pjlink_held" }) do
				w.health.pjlink.state = state
				assert.same({ key }, keys(rows.attention(w.ctx())), state)
			end
			w.health.pjlink.state, w.health.k01.state = "busy", "mute"
			assert.same({ "hung" }, keys(rows.attention(w.ctx())))
		end)

		it("lists the identity's items with their fields", function()
			w.identity = { held = true, verdict = "mismatch", mac = MAC, stored = MAC, reported = MAC2, arp = MAC2 }
			local it1 = item(rows.attention(w.ctx()), "another_device")
			assert.same({ key = "another_device", address = "10.0.2.160", seen = MAC2, stored = MAC }, it1)
			w.identity = { verdict = "unverified", wifi = true }
			w.A = { reset = { old = "V1.00.1A.20250506", new = "V1.00.2A.20260101" }, wake_failed = true, no_mac = true }
			assert.same({ "settings_reset", "wake_failed", "no_mac", "other_segment", "wifi" }, keys(rows.attention(w.ctx())))
			assert.same({ key = "settings_reset", old = "V1.00.1A.20250506", new = "V1.00.2A.20260101",
				controller = "10.0.2.10" }, item(rows.attention(w.ctx()), "settings_reset"))
			w.identity = { verdict = "same", mac = MAC }
			assert.same({ "settings_reset", "wake_failed" }, keys(rows.attention(w.ctx())), "no_mac needs no MAC")
		end)

		it("no longer lists `moved` from the identity: an automatic follow raises nothing (AF16)", function()
			w.identity = { verdict = "same", mac = MAC, moved = "10.0.2.161" }
			assert.same({}, rows.attention(w.ctx()))
			w.info = addressed({ wrote = { address = "10.0.2.161", from = "10.0.2.160", mac = MAC, at = NOW_EPOCH,
				how = "follow", confirmed = true }, last_seen = { address = "10.0.2.161", at = NOW_EPOCH } })
			assert.same({}, rows.attention(w.ctx()), "a follow raises no item")
		end)

		it("lists instant updates off and the controller that moved", function()
			w.A = { missed = 2, controller_moved = true }
			assert.same({ key = "notifications", controller = "10.0.2.10" }, item(rows.attention(w.ctx()), "notifications"))
			assert.same({ key = "controller_moved", controller = "10.0.2.10" },
				item(rows.attention(w.ctx()), "controller_moved"))
			w.A = { missed = 1 }
			assert.same({}, rows.attention(w.ctx()))
		end)

		it("lists the UDP port taken by another driver, not a switch turned off", function()
			w.listener = { bound = false, receiving = false, err = "address in use" }
			assert.same({ "udp_taken" }, keys(rows.attention(w.ctx())))
			w.listener = { bound = false, err = "address in use" }
			assert.same({ "udp_taken" }, keys(rows.attention(w.ctx())), "a v1 listener has no `receiving`")
			w.listener = { bound = false, receiving = false, err = "switched off" }
			assert.same({}, rows.attention(w.ctx()))
		end)

		it("clears udp_taken when the device is receiving through the hub, and counts missed notifications then", function()
			w.listener = { bound = false, receiving = true, role = "subscriber", hub = 1204, err = "address in use" }
			assert.same({}, rows.attention(w.ctx()), "receiving: nothing is taken from it")
			w.A = { missed = 2 }
			assert.same({ "notifications" }, keys(rows.attention(w.ctx())), "a subscriber that hears nothing from the projector")
			w.listener = { bound = true, receiving = false }
			w.A = { missed = 5 }
			assert.same({}, rows.attention(w.ctx()), "bound, but not receiving: it cannot hear")
		end)
	end)

	describe("Attention, the address items (section 10.6)", function()
		local function moved(offer)
			w.info = addressed({ offer = offer })
			return item(rows.attention(w.ctx()), "moved")
		end

		it("moved: the projector announced itself and was held back, with the key of the gate", function()
			assert.same({ key = "moved", address = "10.0.2.161", was = "10.0.2.160", why = "address_switched_off" },
				moved({ address = "10.0.2.161", mac = MAC, why = "address_switched_off" }))
			for _, why in ipairs({ "build_not_measured", "write_refused", "outside" }) do
				assert.equal(why, moved({ address = "10.0.2.161", mac = MAC, why = why }).why, why)
			end
			local flapping = moved({ address = "10.0.2.161", mac = MAC, why = "flapping", n = 3, until_epoch = at(22, 5) })
			assert.same({ "flapping", 3 }, { flapping.why, flapping.n })
			local pending = moved({ address = "10.0.2.161", mac = MAC, why = "pending", typed = "10.0.2.162", time = at(21, 2) })
			assert.same({ "pending", "10.0.2.161", "10.0.2.160", "10.0.2.162", at(21, 2) },
				{ pending.why, pending.address, pending.was, pending.typed, pending.time },
				"the placeholders' fields, as they come")
		end)

		it("moved: reads as section 10.6 says for each clause", function()
			local function said(offer)
				w.info = addressed({ offer = offer })
				return texts.attention({ item(rows.attention(w.ctx()), "moved") })
			end
			local head = "The projector announced itself at 10.0.2.161, not at 10.0.2.160: "
			local tail = ". Click Use This Address, or type it in Connections ▸ Network (and reserve it in the router)"
			assert.equal(head .. "Find And Follow Address is Off" .. tail,
				said({ address = "10.0.2.161", why = "address_switched_off" }))
			assert.equal(head .. "automatic following is off on this controller software" .. tail,
				said({ address = "10.0.2.161", why = "build_not_measured" }))
			assert.equal(head .. "it is outside this network's /24" .. tail, said({ address = "10.0.2.161", why = "outside" }))
			assert.equal(head .. "it has moved 3 times in an hour" .. tail,
				said({ address = "10.0.2.161", why = "flapping", n = 3 }))
			assert.equal(head .. "the address was changed to 10.0.2.162 at 21:02" .. tail,
				said({ address = "10.0.2.161", why = "pending", typed = "10.0.2.162", time = at(21, 2) }))
		end)

		it("moved: is cleared with the offer, and an offer that is not an announcement raises none", function()
			assert.same({}, rows.attention((function() w.info = addressed() return w.ctx() end)()))
			-- the one eligible candidate of a Find Projector click, another unit or a claimed address: Status and
			-- Found Projectors say so, Attention does not
			for _, why in ipairs({ "found", "claimed", "other_mac" }) do
				assert.is_nil(moved({ address = "10.0.2.161", mac = MAC, why = why }), why)
			end
		end)

		it("moved: names the page's address as `was` even when the address object does not repeat it", function()
			w.info = addressed({ address = nil, offer = { address = "10.0.2.161", mac = MAC, why = "outside" } })
			assert.equal("10.0.2.160", item(rows.attention(w.ctx()), "moved").was)
		end)

		it("several_found: more than one eligible projector answered the search of a device with no address", function()
			local list = { { address = "10.0.2.160" }, { address = "10.0.2.162" } }
			w.bound, w.info = nil, armed({ discovery = { kind = "offers", value = list, count = 3 } })
			assert.same({ key = "several_found", n = 2 }, item(rows.attention(w.ctx()), "several_found"))
			w.info.discovery.value = nil
			assert.equal(3, item(rows.attention(w.ctx()), "several_found").n)
			-- an address is set, or one answer remains
			w.info.address, w.bound = "10.0.2.160", "10.0.2.160"
			assert.is_nil(item(rows.attention(w.ctx()), "several_found"))
			w.info.address, w.bound = nil, nil
			w.info.discovery = { kind = "offer", why = "other_devices", value = { address = "10.0.2.160" }, count = 1 }
			assert.is_nil(item(rows.attention(w.ctx()), "several_found"))
		end)

		it("several_found: says nothing once the device is stopped or switched Off, whatever it decided", function()
			-- address.lua never clears its last decision: a device that found two projectors and was then given an
			-- address and cleared again (stopped), or switched Off, must not go on saying that two answered
			local list = { { address = "10.0.2.160" }, { address = "10.0.2.162" } }
			w.bound = nil
			w.info = armed({ discovery = { kind = "offers", value = list, count = 2 } })
			assert.is_not_nil(item(rows.attention(w.ctx()), "several_found"), "armed with the switch On: said")
			w.info.state = "stopped"
			assert.is_nil(item(rows.attention(w.ctx()), "several_found"), "stopped")
			w.info.state, w.info.switch = "armed", false
			assert.is_nil(item(rows.attention(w.ctx()), "several_found"), "switched Off")
			w.info.switch = true
			assert.is_not_nil(item(rows.attention(w.ctx()), "several_found"), "back on: said again")
			w.info.state = "idle"
			assert.is_nil(item(rows.attention(w.ctx()), "several_found"), "idle (an address was taken)")
		end)

		it("flapping: the projector moved too often and is not followed until the guard clears", function()
			w.info = addressed({ follows_left = 0, flapping_until = at(22, 5) })
			assert.same({ key = "flapping", n = 3, time = at(22, 5) }, item(rows.attention(w.ctx()), "flapping"),
				"the cap of an hour when the count is not given")
			w.info.follows_hour = 4
			assert.equal(4, item(rows.attention(w.ctx()), "flapping").n)
			w.info.follows_hour = nil
			w.info.offer = { address = "10.0.2.161", mac = MAC, why = "flapping", n = 3, until_epoch = at(22, 5) }
			local items = rows.attention(w.ctx())
			assert.same({ "moved", "flapping" }, keys(items))
			assert.equal(3, item(items, "flapping").n)
			-- the guard clears with time
			w.epoch = at(22, 5, 1)
			assert.is_nil(item(rows.attention(w.ctx()), "flapping"))
			w.epoch = NOW_EPOCH
			assert.is_not_nil(item(rows.attention(w.ctx()), "flapping"))
			-- and with a click, which bypasses it and is then the latest write
			w.info.wrote = { address = "10.0.2.161", at = at(21, 3), how = "click", confirmed = true }
			assert.is_nil(item(rows.attention(w.ctx()), "flapping"))
			w.info.wrote.how = "follow"
			assert.is_not_nil(item(rows.attention(w.ctx()), "flapping"), "a later follow raises it again")
			w.info.flapping_until = nil
			assert.is_nil(item(rows.attention(w.ctx()), "flapping"))
		end)

		describe("the count of follows the flap items name", function()
			local DAY = 24 * 3600
			-- address.lua offers n = caps.hour, which is 0 when the day's cap (six a day) is what holds: the stated
			-- count must never be "0 times in an hour"
			local function day_cap(n)
				w.info = addressed({ follows_left = 0, flapping_until = NOW_EPOCH + DAY - 600,
					offer = { address = "10.0.2.161", mac = MAC, why = "flapping", n = n, until_epoch = NOW_EPOCH + DAY - 600 } })
				return rows.attention(w.ctx())
			end

			it("is never 0: when only the day's cap holds, both items fall back to the cap of an hour", function()
				local items = day_cap(0)
				assert.same({ "moved", "flapping" }, keys(items))
				assert.equal(3, item(items, "moved").n)
				assert.equal(3, item(items, "flapping").n)
				local said = texts.attention(items)
				assert.is_nil(said:find("0 times", 1, true), said)
				assert.is_truthy(said:find("it has moved 3 times in an hour", 1, true))
				assert.is_truthy(said:find("The projector moved 3 times in an hour: not following until ", 1, true))
			end)

			it("treats a count that is not a whole number of at least one as unknown", function()
				for _, bad in ipairs({ 0, -2, 0.5, "many", 0 / 0, true }) do
					local items = day_cap(bad)
					assert.equal(3, item(items, "moved").n, tostring(bad))
					assert.equal(3, item(items, "flapping").n, tostring(bad))
				end
			end)

			it("says one count in both items: the module's hour count first, then the offer's", function()
				local items = day_cap(2)
				assert.same({ 2, 2 }, { item(items, "moved").n, item(items, "flapping").n })
				w.info.follows_hour = 4
				items = rows.attention(w.ctx())
				assert.same({ 4, 4 }, { item(items, "moved").n, item(items, "flapping").n })
				w.info.follows_hour = 0
				items = rows.attention(w.ctx())
				assert.same({ 2, 2 }, { item(items, "moved").n, item(items, "flapping").n }, "a zero count is not a count")
			end)

			it("takes the cap from ctx.config when it is given", function()
				local ctx = (function() day_cap(0) return w.ctx() end)()
				ctx.config = { FOLLOW_MAX_PER_HOUR = 5 }
				local items = rows.attention(ctx)
				assert.same({ 5, 5 }, { item(items, "moved").n, item(items, "flapping").n })
			end)

			it("gives no count to a `moved` that is not about the flap guard", function()
				w.info = addressed({ offer = { address = "10.0.2.161", mac = MAC, why = "outside", n = 7 } })
				assert.is_nil(item(rows.attention(w.ctx()), "moved").n)
			end)
		end)

		it("follow_failed: the ARP table did not show the projector where it announced itself", function()
			w.info = addressed({ follow_failed = { address = "10.0.2.161", seen = MAC2, at = NOW_EPOCH,
				until_epoch = NOW_EPOCH + 600 } })
			assert.same({ key = "follow_failed", address = "10.0.2.161", seen = MAC2 },
				item(rows.attention(w.ctx()), "follow_failed"))
			-- REJECT_MS passes
			w.epoch = NOW_EPOCH + 600
			assert.is_nil(item(rows.attention(w.ctx()), "follow_failed"))
			w.epoch = NOW_EPOCH + 599
			assert.is_not_nil(item(rows.attention(w.ctx()), "follow_failed"))
			-- no ARP entry at all: the MAC is not known, the item stands
			w.info.follow_failed = { address = "10.0.2.161", until_epoch = NOW_EPOCH + 600 }
			assert.same({ key = "follow_failed", address = "10.0.2.161" }, item(rows.attention(w.ctx()), "follow_failed"))
			-- the address changes: the address module drops the record
			w.info.follow_failed = nil
			assert.is_nil(item(rows.attention(w.ctx()), "follow_failed"))
		end)

		it("other_unit: another LTV answers where this device has a MAC of its own", function()
			w.info = addressed({ other_unit = { address = "10.0.2.162", mac = MAC2 } })
			assert.same({ key = "other_unit", address = "10.0.2.162", seen = MAC2, stored = MAC },
				item(rows.attention(w.ctx()), "other_unit"))
			-- the MAC in use changes to that one: it is not another unit any more
			w.identity.mac = MAC2
			assert.is_nil(item(rows.attention(w.ctx()), "other_unit"))
			-- no MAC in use: nothing to be another to
			w.identity.mac = nil
			assert.is_nil(item(rows.attention(w.ctx()), "other_unit"))
			w.identity.mac = MAC
			-- it stops answering: the finder's list no longer has it
			w.info.other_unit = nil
			assert.is_nil(item(rows.attention(w.ctx()), "other_unit"))
		end)

		it("wifi_offer: the projector answers from another network interface; the offer is not `moved`", function()
			w.info = addressed({ offer = { address = "10.0.2.161", mac = MAC, why = "wifi" },
				follow_failed = { address = "10.0.2.161", seen = MAC2, at = NOW_EPOCH, until_epoch = NOW_EPOCH + 600 } })
			local items = rows.attention(w.ctx())
			assert.same({ "follow_failed", "wifi_offer" }, keys(items))
			assert.same({ key = "wifi_offer", address = "10.0.2.161", seen = MAC2 }, item(items, "wifi_offer"))
			-- the MAC seen comes from the failed confirmation of that address, else from the offer
			w.info.follow_failed = nil
			assert.same({ key = "wifi_offer", address = "10.0.2.161", seen = MAC }, item(rows.attention(w.ctx()), "wifi_offer"))
			w.info.follow_failed = { address = "10.0.2.170", seen = MAC2, until_epoch = NOW_EPOCH + 600 }
			assert.equal(MAC, item(rows.attention(w.ctx()), "wifi_offer").seen, "another address's failure is not this one's")
			-- it stops answering, or the address changes: the offer is gone
			w.info.offer = nil
			assert.is_nil(item(rows.attention(w.ctx()), "wifi_offer"))
		end)

		it("reads as section 10.6 says, item by item", function()
			local function said(key, info)
				w.info = info
				return texts.attention({ item(rows.attention(w.ctx()), key) })
			end
			w.bound = nil
			assert.equal("2 projectors answered the search: type the address of this device's under Connections ▸ Network, or "
				.. "its wired MAC in MAC Address Override", said("several_found", armed({ discovery = { kind = "offers",
				value = { {}, {} }, count = 2 } })))
			w.bound = "10.0.2.160"
			assert.equal("The projector moved 3 times in an hour: not following until 22:05. Reserve an address for it in the "
				.. "router, or click Use This Address", said("flapping", addressed({ follows_left = 0,
				flapping_until = at(22, 5) })))
			local failed = { address = "10.0.2.161", seen = MAC2, until_epoch = NOW_EPOCH + 600 }
			assert.equal("10.0.2.161 answered as a projector but the controller's ARP table does not show it there (MAC "
				.. "…:53:02): not followed", said("follow_failed", addressed({ follow_failed = failed })))
			assert.equal("Another LTV answers at 10.0.2.162 (MAC …:53:02, not …:53:01): if it replaces this projector, type "
				.. "its address and click Use This Projector", said("other_unit", addressed({
				other_unit = { address = "10.0.2.162", mac = MAC2 } })))
			assert.equal("A projector answers at 10.0.2.161 from a different network interface (MAC …:53:02); Wake-on-LAN is "
				.. "not confirmed there. If it is this projector, click Use This Address", said("wifi_offer", addressed({
				offer = { address = "10.0.2.161", mac = MAC, why = "wifi" }, follow_failed = failed })))
			w.listener = { bound = false, receiving = false, err = "address in use" }
			assert.equal("Instant updates and automatic address finding are off: another driver holds UDP 4352 on this "
				.. "controller", said("udp_taken", addressed()))
		end)

		it("lists the items in the order of the table, udp_taken where v1 had it", function()
			w.bound = nil
			w.info = armed({
				offer = { address = "10.0.2.161", mac = MAC, why = "pending", typed = "10.0.2.162", time = at(21, 2) },
				discovery = { kind = "offers", count = 2, value = { {}, {} } },
				follows_left = 0, flapping_until = at(22, 5),
				follow_failed = { address = "10.0.2.161", seen = MAC2, until_epoch = NOW_EPOCH + 600 },
				other_unit = { address = "10.0.2.162", mac = MAC2 },
			})
			w.identity = { held = true, verdict = "mismatch", mac = MAC, stored = MAC, reported = MAC2, family = "ltv",
				wifi = true }
			w.A = { wake_failed = true, controller_moved = true }
			w.health.pjlink.state = "off"
			w.listener = { bound = false, receiving = false, err = "address in use" }
			assert.same({ "pjlink_off", "another_device", "moved", "several_found", "flapping", "follow_failed", "other_unit",
				"wake_failed", "wifi", "udp_taken", "controller_moved" }, keys(rows.attention(w.ctx())))
		end)

		it("raises nothing for a stopped device, a quiet armed one or an address object that fails", function()
			w.bound, w.info = nil, { state = "stopped", ever = true, switch = true }
			assert.same({}, rows.attention(w.ctx()))
			w.info = armed({ discovery = { kind = "none", why = "nothing", count = 0 } })
			assert.same({}, rows.attention(w.ctx()))
			w.info = function() error("boom") end
			assert.same({}, rows.attention(w.ctx()))
		end)

		it("has no state of its own: the same world gives the same items, and clears them when the world does", function()
			w.info = addressed({ offer = { address = "10.0.2.161", mac = MAC, why = "outside" },
				follow_failed = { address = "10.0.2.161", seen = MAC2, until_epoch = NOW_EPOCH + 600 } })
			local first = rows.attention(w.ctx())
			assert.same(first, rows.attention(w.ctx()))
			w.info = addressed()
			assert.same({}, rows.attention(w.ctx()))
		end)
	end)

	describe("Found Projectors (section 10.4, 10.6)", function()
		local function found()
			return rows.found(w.ctx())
		end

		it("is nil without an address object, and until a search has run", function()
			assert.is_nil(found())
			w.info = armed()
			assert.is_nil(found(), "never searched: the row is left as it is")
			w.info = armed({ searched_at = NOW_EPOCH })
			assert.equal("No answers in 5 s", found())
			w.info = armed({ discovery = { kind = "none", why = "nothing", count = 0 } })
			assert.equal("No answers in 5 s", found())
		end)

		describe("an empty list says `No answers in 5 s` only after a search window ran to its end", function()
			local NO_ANSWERS = "No answers in 5 s"

			it("says nothing while nothing could hear: UDP 4352 held by another driver, nothing sent", function()
				-- the ladder stamps `searched_at` at every round, sent or not
				w.bound = nil
				w.info = armed({ listening = false, searched_at = NOW_EPOCH,
					discovery = { kind = "none", why = "not_listening", at = NOW_EPOCH } })
				assert.is_nil(rows.found(w.ctx()))
				-- Status says so, and the row is not contradicting it
				assert.is_truthy(status_text(w):find("UDP 4352", 1, true))
			end)

			it("says nothing for a search the listener refused (its gap or hourly cap)", function()
				for _, why in ipairs({ "search_gap", "search_cap", "search_listener" }) do
					w.info = armed({ searched_at = NOW_EPOCH, discovery = { kind = "none", why = why, at = NOW_EPOCH } })
					assert.is_nil(rows.found(w.ctx()), why)
				end
				-- the same list of an earlier round, still the finder's: said as it is
				w.info = armed({ searched_at = NOW_EPOCH, discovery = { kind = "none", why = "search_gap" },
					found = { { address = "10.0.2.162", mac = MAC2, class = "eligible", model = "LTV-3500Pro" } } })
				assert.equal("10.0.2.162 " .. MAC2 .. " (LTV-3500Pro, not used)", rows.found(w.ctx()))
			end)

			it("says nothing while a window is open: the list is cleared, `searched_at` is the last round's", function()
				w.info = armed({ searching = true, searched_at = NOW_EPOCH - 900,
					discovery = { kind = "none", why = "nothing", count = 0 } })
				assert.is_nil(rows.found(w.ctx()), "a refresh in the middle of the window leaves the last text")
				w.info.searching = false
				assert.equal(NO_ANSWERS, rows.found(w.ctx()), "and says it once the window has found nothing")
				-- the first window of all, under way
				w.info = armed({ searching = true })
				assert.is_nil(rows.found(w.ctx()))
				-- a window with no ladder round before it, ended with nothing
				w.info = armed({ searched_at = NOW_EPOCH })
				assert.equal(NO_ANSWERS, rows.found(w.ctx()))
			end)

			it("says it after a round that decided something about the answers, whatever it decided", function()
				for _, d in ipairs({ { kind = "none", why = "nothing" }, { kind = "none", why = "busy" },
					{ kind = "offer", why = "other_devices", value = { address = "10.0.2.160" } },
					{ kind = "offers", value = {}, count = 2 }, { kind = "adopt", value = { address = "10.0.2.160" } } }) do
					w.info = armed({ searched_at = NOW_EPOCH, discovery = d })
					assert.equal(NO_ANSWERS, rows.found(w.ctx()), d.kind .. "/" .. tostring(d.why))
				end
			end)

			it("lists what the finder holds, whatever the state of the search", function()
				local entry = { address = "10.0.2.160", mac = MAC, class = "this" }
				for _, extra in ipairs({ { searching = true }, { discovery = { kind = "none", why = "not_listening" } },
					{ discovery = { kind = "none", why = "search_gap" } } }) do
					extra.found, extra.searched_at = { entry }, NOW_EPOCH
					w.info = armed(extra)
					assert.equal("10.0.2.160 " .. MAC .. " (this projector)", rows.found(w.ctx()))
				end
			end)

			it("leaves the row to the Find Projector action when no round has run (no stamp, no decision)", function()
				w.info = armed({ discovery = nil, searched_at = nil, found = {} })
				assert.is_nil(rows.found(w.ctx()))
			end)
		end)

		it("lists the classified entries with their classes, this device's own first", function()
			w.info = addressed({ searched_at = NOW_EPOCH, found = {
				{ address = "10.0.2.160", mac = MAC, class = "this" },
				{ address = "10.0.2.162", mac = MAC2, class = "eligible", model = "LTV-3500Pro" },
				{ address = "10.0.2.161", mac = "00:00:5e:00:53:03", class = "claimed", claimed_by = 1204 },
				{ address = "10.0.2.170", mac = "00:00:5e:00:53:04", class = "not_ltv" },
			} })
			assert.equal("10.0.2.160 " .. MAC .. " (this projector) · 10.0.2.162 " .. MAC2 .. " (LTV-3500Pro, not used) · "
				.. "10.0.2.161 00:00:5e:00:53:03 (used by device 1204) · 10.0.2.170 00:00:5e:00:53:04 (not an AWOL LTV)", found())
		end)

		it("marks an entry carrying the MAC in use as this projector, as the Find Projector action does", function()
			w.info = armed({ searched_at = NOW_EPOCH, found = { { address = "10.0.2.160", mac = MAC:upper() } } })
			assert.equal("10.0.2.160 " .. MAC:upper() .. " (this projector)", found())
			w.identity.mac = nil
			assert.equal("10.0.2.160 " .. MAC:upper(), found(), "no MAC in use: nothing to be this projector")
		end)

		it("says how many more answers the list dropped", function()
			local list = {}
			for i = 1, 8 do list[i] = { address = "10.0.2." .. (170 + i), mac = "00:00:5e:00:54:0" .. i, class = "not_ltv" } end
			w.info = addressed({ searched_at = NOW_EPOCH, found = list, more = 3 })
			assert.is_truthy(found():find("%(not an AWOL LTV%) · and 3 more$"))
		end)

		it("does not change the entries the finder listed", function()
			local entry = { address = "10.0.2.162", mac = MAC2, class = "eligible" }
			w.info = addressed({ searched_at = NOW_EPOCH, found = { entry } })
			found()
			assert.same({ address = "10.0.2.162", mac = MAC2, class = "eligible" }, entry)
		end)
	end)

	describe("next_change: when a row changes by the clock alone", function()
		local function change()
			return rows.next_change(w.ctx())
		end

		it("is nil without an address object, or with nothing that waits on the clock", function()
			assert.is_nil(change())
			w.info = addressed()
			assert.is_nil(change())
		end)

		it("is the earliest of the flap guard, a refused follow's notice and the next search, after now", function()
			w.info = addressed({ flapping_until = at(22, 5), next_search_at = at(21, 17),
				follow_failed = { address = "10.0.2.161", seen = MAC2, until_epoch = at(21, 12) } })
			assert.equal(at(21, 12), change())
			w.info.follow_failed.until_epoch = at(21, 30)
			assert.equal(at(21, 17), change())
			w.info.next_search_at = nil
			assert.equal(at(21, 30), change())
			w.info.follow_failed = nil
			assert.equal(at(22, 5), change())
		end)

		it("ignores a moment that has passed, and anything that is not a time", function()
			w.info = addressed({ flapping_until = NOW_EPOCH, next_search_at = NOW_EPOCH - 5,
				follow_failed = { address = "10.0.2.161", until_epoch = "soon" } })
			assert.is_nil(change(), "now and earlier are not ahead")
			w.info.follow_failed.until_epoch = 0 / 0
			assert.is_nil(change())
			w.info.next_search_at = NOW_EPOCH + 1
			assert.equal(NOW_EPOCH + 1, change())
		end)

		it("agrees with attention: the item is there before that moment and gone at it", function()
			w.info = addressed({ follows_left = 0, flapping_until = at(22, 5) })
			assert.is_not_nil(item(rows.attention(w.ctx()), "flapping"))
			w.epoch = change()
			assert.is_nil(item(rows.attention(w.ctx()), "flapping"))
			assert.is_nil(change(), "nothing is waiting any more")
		end)

		it("survives an address object that fails", function()
			w.info = function() error("boom") end
			assert.is_nil(change())
		end)
	end)

	describe("Control Ports (section 10.4, 10.6)", function()
		local function ports()
			return rows.ports(w.ctx())
		end

		it("is the v1 text for every state of v1: the two servers and a listener of its own", function()
			w.health.pjlink = { state = "busy", since = NOW_MS - 28000 }
			assert.equal("PJLink: busy (another system, 28 s) · 4660: answering · UDP 4352: listening (last 21:02)", ports())
			w.health.pjlink = { state = "ok" }
			w.listener = { bound = false, err = "address in use" }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: held by another driver", ports())
			w.listener = { bound = false, err = "switched off" }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: switched off (polling only)", ports())
			w.listener = { bound = false }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: not listening", ports())
			w.listener = { bound = true, receiving = true, role = "none" }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: listening", ports(), "nothing heard yet")
		end)

		it("says hub for N devices when this device holds the port and others subscribed to it", function()
			w.listener = { bound = true, receiving = true, role = "hub", hub = 1203, last = { epoch = NOW_EPOCH } }
			w.hub = { role = "hub", hub = 1203, devices = 2 }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: listening (hub for 2 devices; last 21:02)", ports())
			w.hub.devices = 3
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: listening (hub for 3 devices; last 21:02)", ports())
			-- the monotonic time of the last datagram, against the context's clocks
			w.listener.last = { at = NOW_MS - 60000 }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: listening (hub for 3 devices; last 21:01)", ports())
		end)

		it("takes the role from hub:role(), else from the listener's status", function()
			-- the hub says it is the hub; the listener's status has not caught up
			w.listener = { bound = true, receiving = true, role = "none", last = { epoch = NOW_EPOCH } }
			w.hub = { role = "hub", hub = 1203, devices = 2 }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: listening (hub for 2 devices; last 21:02)", ports())
			-- a hub that is dormant (SHARE_UDP off) says none: v1's text
			w.hub = { role = "none", devices = 2 }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: listening (last 21:02)", ports())
			-- no hub object at all: the listener's own status
			w.hub = nil
			w.listener = { bound = true, receiving = true, role = "hub", hub = 1203, last = { epoch = NOW_EPOCH } }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: listening (last 21:02)", ports(),
				"a hub with no count of devices is the plain text")
		end)

		it("says via device N when another device holds the port and forwards what it hears", function()
			w.listener = { bound = false, receiving = true, role = "subscriber", hub = 1204, last = { epoch = NOW_EPOCH } }
			w.hub = { role = "subscriber", hub = 1204 }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: via device 1204 (last 21:02)", ports())
			w.listener.last = nil
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: via device 1204", ports())
			-- the hub of hub:role() wins over the listener's
			w.listener.last, w.listener.hub = { epoch = NOW_EPOCH }, 1111
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: via device 1204 (last 21:02)", ports())
			w.hub = nil
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: via device 1111 (last 21:02)", ports())
		end)

		it("says held by another driver when nothing hears: a subscriber no hub confirmed, a port taken", function()
			w.listener = { bound = false, receiving = false, role = "subscriber", hub = 1204, err = "address in use" }
			w.hub = { role = "subscriber", hub = 1204 }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: held by another driver", ports())
			w.hub, w.listener = nil, { bound = false, receiving = false, role = "none", err = "address in use" }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: held by another driver", ports())
		end)

		it("keeps the two servers' words beside the UDP part", function()
			w.health.pjlink, w.health.k01 = { state = "auth_required" }, { state = "mute" }
			w.listener = { bound = false, receiving = true, role = "subscriber", hub = 1204, last = { epoch = NOW_EPOCH } }
			assert.equal("PJLink: password needed · 4660: not responding · UDP 4352: via device 1204 (last 21:02)", ports())
		end)

		it("does not change the listener's status or ask the hub more than it needs", function()
			w.listener = { bound = true, receiving = true, role = "none", last = { epoch = NOW_EPOCH } }
			w.hub = { role = "hub", hub = 1203, devices = 2 }
			ports()
			assert.same({ bound = true, receiving = true, role = "none", last = { epoch = NOW_EPOCH } }, w.listener)
		end)
	end)

	-- Beta 2 (docs/projector-driver-design.md section 10, #48): a 1.0 device by its package (E3), and no row that
	-- depends on Director reporting another device's address (E4). S.siblings and S.sibling_files are driver.lua's.
	describe("the family's devices (beta 2: E3, E4)", function()
		local V1, V2 = "awol_projector.c4z", "awol_ltv3500.c4z"
		local HELD = { bound = false, receiving = false, role = "none", err = "address in use" }

		it("Status: a failed bind beside a device of the family is the family's, whatever its address", function()
			w.bound = nil
			w.info = armed({ listening = false })
			w.listener = HELD
			w.S.siblings, w.S.sibling_files = { 1201 }, { [1201] = V1 }
			local s = rows.status(w.ctx())
			assert.same({ kind = "no_listener", family = true }, s.find)
			assert.equal("No address: type this projector's address under Connections ▸ Network (another device of this "
				.. "driver family, or another driver, holds UDP 4352; if that device drives this same projector, clear its "
				.. "address first)", texts.status(s))
			w.info = armed({ discovery = { kind = "none", why = "not_listening", at = NOW_EPOCH } })
			assert.same({ kind = "no_listener", family = true }, rows.status(w.ctx()).find)
			-- not while the listener is switched off, nor with no other device of the family
			w.listener = { bound = false, receiving = false, err = "switched off" }
			w.info = armed({ listening = false })
			assert.same({ kind = "no_listener" }, rows.status(w.ctx()).find)
			w.listener, w.S.siblings = HELD, nil
			assert.same({ kind = "no_listener" }, rows.status(w.ctx()).find)
		end)

		it("Status and Control Ports: the device the port is left to, by its package", function()
			w.bound = nil
			w.info = armed({ listening = false })
			w.listener = { bound = false, receiving = false, role = "none", yielded = 1201 }
			w.S.siblings, w.S.sibling_files = { 1201 }, { [1201] = V1 }
			local s = rows.status(w.ctx())
			assert.same({ kind = "yielded", device = 1201, package = V1 }, s.find)
			assert.truthy(texts.status(s):find("UDP 4352 is left to the 1.0 device 1201 (awol_projector), which has an "
				.. "address", 1, true), texts.status(s))
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: left to the 1.0 device 1201 (awol_projector), "
				.. "which has an address", rows.ports(w.ctx()))
			w.S.sibling_files = { [1201] = V2 }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: left to device 1201 of this driver, which has "
				.. "an address", rows.ports(w.ctx()))
			w.S.sibling_files = nil
			assert.same({ kind = "yielded", device = 1201 }, rows.status(w.ctx()).find, "no file known: no package")
		end)

		it("Control Ports: held by another device of the family while one is in the project", function()
			w.listener = HELD
			w.S.siblings, w.S.sibling_files = { 1201 }, { [1201] = V1 }
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: held by another device of this driver family "
				.. "or another driver", rows.ports(w.ctx()))
			w.S.siblings = {}
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: held by another driver", rows.ports(w.ctx()))
			assert.same(HELD, w.listener, "the listener's status is not changed")
		end)

		it("Attention: udp_family and also_controlled carry the device's package", function()
			w.listener = HELD
			w.S.siblings, w.S.sibling_files = { 1201, 1205 }, { [1201] = V1, [1205] = V2 }
			w.S.also = { { id = 1205, room = "Example Room" } }
			local items = rows.attention(w.ctx())
			assert.same({ key = "also_controlled", device = 1205, package = V2, room = "Example Room" }, items[1])
			assert.same({ key = "udp_family", device = 1201, package = V1 }, items[2])
			assert.equal("Also controlled by device 1205 of this driver in Example Room: two devices drive this projector; "
				.. "clear the address of the one not in use · Instant updates and automatic address finding are off until "
				.. "UDP 4352 is free: the 1.0 device 1201 (awol_projector), or another driver, holds it (tried again every "
				.. "minute)", texts.attention(items))
			w.S.also = { { id = 1201, package = V1, room = "Example Room" } }
			assert.same({ key = "also_controlled", device = 1201, package = V1, room = "Example Room" },
				rows.attention(w.ctx())[1], "the family's own package wins")
		end)
	end)
end)

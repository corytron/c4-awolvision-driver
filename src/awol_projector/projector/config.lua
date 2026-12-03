-- Every constant, switch and route of the driver, in one place
-- (docs/v1-design.md, sections 4.5 and 6.4), so that the result of a hardware
-- or Composer check is a change to this file and nothing else.
--
-- The modules read this table and never change it. The values marked
-- "pending" are the defaults the code is built with until the check named
-- beside them has run on the projector or the controller.
--
-- Pure: no C4 call, no state.

local M = {}

-- Exchange deadlines, in milliseconds.
M.CONNECT_MS = 3000 -- pending K14, C14
M.PROBE_CONNECT_MS = 1500
M.GREETING_MS = 3000 -- pending H4, C1
-- An idle projector greets at once. When an exchange of the driver's own has
-- waited this long for its greeting, PJLink counts as occupied for a new
-- command: one that has a second route takes it instead of queueing behind.
M.GREETING_SLOW_MS = 500 -- pending H4
M.REPLY_MS = 5000 -- pending C14
M.KEY_REPLY_MS = 5000 -- pending G1
M.K01_REPLY_MS = 3000 -- pending G6

-- PJLink (TCP 4352) health: how often "busy" before resting, and the rests.
M.PJLINK_BUSY_LIMIT = 2
M.PJLINK_REST_MS = 30000
M.PJLINK_REST_MAX_MS = 300000
M.PJLINK_OFF_RETRY_MS = 300000

-- The 4660 server: unanswered frames in a row, within the span, before it is
-- called mute; and how long it stays mute before one frame is tried again
-- (only an answer ends mute, and nothing is sent while mute, so without the
-- retry a mute server could never recover).
M.K01_MUTE_LIMIT = 3
M.K01_MUTE_SPAN_MS = 60000
M.K01_MUTE_RETRY_MS = 60000

-- Polling.
M.POLL_ON_MS = 30000 -- pending H7
M.POLL_OFF_MS = 60000 -- pending H7
M.POLL_TRANSITION_MS = 2000
M.POLL_BACKOFF_MS = 60000
M.POLL_BACKOFF_MAX_MS = 300000

-- What "off" looks like and how long silence must last to count.
M.CONFIRM_SILENCE_MS = 5000 -- pending H7
M.STANDBY_LOOKS = "silent" -- or "refused"; pending H7
M.FRESH_READ_MS = 3000

-- Wake-on-LAN.
M.WOL_PORTS = { 9, 7 } -- pending H7
M.WOL_BURST = 3
M.WOL_BURST_GAP_MS = 500
M.WOL_REPEAT_MS = 2000

-- Power sequences.
M.WAKE_WINDOW_MS = 180000 -- pending H7
M.BOOT_WINDOW_MS = 180000 -- pending H7
M.BOOT_SETTLE_MS = 5000 -- pending H7, H15
M.LATE_ADOPT_MS = 300000
M.OFF_MIN_HOLD_MS = 5000 -- pending H7
M.OFF_WINDOW_MS = 60000 -- pending H7

-- Inputs.
M.INPUT_SETTLE_MS = 2000 -- pending H15, G2
M.INPUT_TRIES = 3
M.INPUT_WINDOW_MS = 30000

-- Keys.
M.KEY_REPEAT_MS = 250 -- pending G1
M.KEY_HOLD_MAX_MS = 10000

-- UDP 4352: datagrams taken per minute, bind retry, gap between searches.
M.HINTS_PER_MIN = 10
M.LISTEN_RETRY_MS = 3600000
M.SRCH_MIN_GAP_MS = 300000 -- pending K9, C12

-- Identity: how long to wait for the projector's own report of its MAC.
M.IDENTITY_REPORT_MS = 3000 -- pending C12, H2

-- After a Director start, an ON inside this window does not wake a
-- projector that is off (switch GUARD_STARTUP_ON).
M.STARTUP_REPLAY_MS = 30000 -- pending K10

-- Debug Mode turns itself off after this many hours.
M.DEBUG_HOURS = 8

-- How many outcome records the surface keeps (one per command, numbered).
M.HISTORY_MAX = 50

-- Switches.
M.POWER_OFF_PATH = "standby" -- or "shutdown"; pending H7 (section 6.6)
M.K01_KEEP = true -- one kept 4660 connection; pending H6, H21
M.CLOSE_FROM_TIMER = false -- close a socket from a timer, not in its callback; pending K14
M.LISTEN_UDP = true -- pending K9, G7
M.UNBLANK_ON_POWER_ON = true -- pending H16, owner question Q3
M.GUARD_STARTUP_ON = true -- pending owner question Q5, K10

-- The frame (V59): which audio frame driver.xml declares (false: the fallback
-- frame, every audio capability False; pending H30, H31, K19, K13), and the
-- maxima of the two delay properties, which the XML's <maximum> must equal.
M.AUDIO_FRAME = false
M.REPORT_DELAY_MAX_S = 120 -- Power On Delay (s); pending PTK1
M.INPUT_DELAY_MAX_S = 60 -- Input Switch Delay (s); pending PTK2

-- Power-on timing (docs/power-timing-design.md; v1 V37 to V45). Readiness by
-- evidence is built and off; the power-on input profile; the hold of the
-- proxy ON lives in power_hold.lua and reads the two delay properties.
M.TVAPP_EVIDENCE = false -- pending PTH2
M.TVAPP_CONFIRMS = 2
M.INPUT_AFTER_READY_MS = 1000 -- pending PTH2
M.INPUT_TRIES_ON = 12
M.INPUT_WINDOW_ON_MS = 60000 -- from the first set
M.INPUT_RETRY_GAP_MS = 5000 -- pending PTH2
M.INPUT_HOLD_MS = 3000 -- 0 = off; pending PTH2

-- Address finding and following (docs/address-follow-design.md; v1 V46 to
-- V50). Every automatic act is off until K3, K8 and AFK1 have run.
M.ADDRESS_ADOPT = false -- pending K3, K8, AFK1
M.ADDRESS_FOLLOW = false -- pending K3, K8, AFK1
M.MEASURED_OS = {} -- { "3.4.3" } after K3b on both probe shapes
M.SHARE_UDP = false -- pending AFK1
M.REVERT_MS = 0 -- at most 30000 if K3e shows a revert
M.WRITE_SURVIVES = true -- pending K3
-- true only if K3d shows the cycle write, clear, write works (AF12); else a failed adoption keeps the address
M.ADOPT_UNDO_CLEARS = false
M.DISCOVER_LADDER_MS = { 5000, 60000, 120000, 300000, 600000 }
M.DISCOVER_REPEAT_MS = 900000
M.SEARCH_WINDOW_MS = 5000
M.FOLLOW_WAKE_SEARCH_MS = { 30000, 100000 }
M.FOLLOW_SEARCH_GAP_MS = 60000
M.SEARCHES_PER_HOUR = 12
M.LKUP_ANY_PER_MIN = 6
M.SUBNET_PREFIX = 24
M.ADOPT_MODELS = { "LTV-3500Pro" }
M.VERIFY_MS = 120000
M.VERIFY_RETRY_MS = { 10000, 30000, 90000 }
M.VERIFY_PER_HOUR = 6 -- windows
M.CANDIDATES_MAX = 3
M.LISTED_MAX = 8
M.ARP_LAG_MS = 1000 -- 1.5 times K3b's lag; above 4000 means no automatic move
M.CONFIRM_MS = 10000
M.CONFIRM_READS_MS = { 0, 1000, 3000, 6000 }
M.WRITE_READBACK_MS = 2000
M.REJECT_MS = 600000
M.OFFER_MS = 600000
M.CANDIDATE_KEEP_MS = 120000
M.SETTLE_MAX_MS = 30000
M.SETTLE_POLL_MS = 250 -- how often the queue looks at address:settling() while a state-changing job is parked
M.QUIET_MAX_MS = 10000
M.EDIT_SETTLE_MS = 2000
M.SYNC_MS = 30000
M.ADDRESS_HISTORY_MAX = 10
M.FOLLOW_MAX_PER_HOUR = 3
M.FOLLOW_MAX_PER_DAY = 6
M.FORWARD_PER_MIN = 60
M.WHO_WAIT_MS = 3000
M.SUB_REFRESH_MS = 300000
M.HUB_RETRY_MS = { 2000, 10000, 60000 }

-- Audio (docs/av-compliance-review.md section 5; v1 V51 to V53), dormant
-- while AUDIO_FRAME is false.
M.AUDIO_DISCRETE_MUTE = true -- false if K19 picks toggle only
M.VOL_REPEAT_MS = 250 -- proposed; H30 sets it, never below 200
M.VOL_BURST_MS = 1000 -- proposed; above the slider's default 750 ms
M.VOL_HOLD_MAX_MS = 2000 -- provisional
M.VOL_HOLD_MAX_STEPS = 8 -- provisional
M.K01_AUDIO_COUNTS_TOWARD_MUTE = false

-- Routes, by op. `servers` lists the servers to try, the first usable one
-- first; a later one is tried only when nothing was written on an earlier
-- one. `kind` says how the op may be repeated:
--   "query"     a read; safe to repeat
--   "absolute"  sets a value; safe to repeat, confirmed by a read-back
--   "one_way"   cannot be undone by repeating it, and repeating does no harm
--   "toggle"    repeating it undoes it: written at most once per request
--   "key"       a key press: written at most once per request
--   "probe"     a connect that sends nothing
-- `except[name]`, where present, replaces `servers` for that one key name.
M.ROUTES = {
	power_off = { kind = "toggle", servers = { "k01" } },
	power_off_full = { kind = "one_way", servers = { "pjlink" } },
	input_set = { kind = "absolute", servers = { "pjlink", "k01" } },
	input_read = { kind = "query", servers = { "pjlink" } },
	blank_set = { kind = "absolute", servers = { "pjlink" } },
	blank_read = { kind = "query", servers = { "pjlink" } },
	key = { kind = "key", servers = { "pjlink", "k01" }, except = { home = { "pjlink" } } },
	identity_read = { kind = "query", servers = { "pjlink" } },
	probe = { kind = "probe", servers = { "k01" } },
	-- The audio frame's routes (V52, av-compliance section 5.5), served like any other; used only while
	-- AUDIO_FRAME is true. A mute is `%1AVMT 21` or `%1AVMT 20` over PJLink, read back with `AVMT ?`; the mute key
	-- and a volume step are 4660 frames (`k01sU009`, `k01sP201`, `k01sP200`), never PJLink: `SVOL` never replies.
	mute_set = { kind = "absolute", servers = { "pjlink" } },
	mute_read = { kind = "query", servers = { "pjlink" } },
	mute_key = { kind = "toggle", servers = { "k01" } },
	vol_step = { kind = "key", servers = { "k01" } },
}

return M

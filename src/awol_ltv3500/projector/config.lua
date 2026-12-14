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
-- measured 2026-12-03 (B2: an idle unit greets in 0.01 s; B1: 13 s and 27.5 s while the stock driver held the thread)
M.GREETING_MS = 3000
-- An idle projector greets at once. When an exchange of the driver's own has
-- waited this long for its greeting, PJLink counts as occupied for a new
-- command: one that has a second route takes it instead of queueing behind.
M.GREETING_SLOW_MS = 500 -- measured 2026-12-03 (as GREETING_MS)
M.REPLY_MS = 5000 -- pending C14
M.KEY_REPLY_MS = 5000 -- pending G1
M.K01_REPLY_MS = 3000 -- kept; G6 ran 2026-12-03 (every 4660 acknowledgement came in 25 to 35 ms)
-- G2's hard cap on one PJLink connection of the driver's, from its start (projector/transport.lua; never less than
-- CONNECT_MS + GREETING_MS + the reply deadline + 1 s); the projector never drops an idle one itself (FW 08 R2.1).
M.PJLINK_CAP_MS = 15000 -- docs/projector-driver-design.md §11, G2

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
M.POLL_ON_MS = 30000 -- kept; H7 ran 2026-12-03 and changed neither poll
M.POLL_OFF_MS = 60000 -- kept; as POLL_ON_MS
M.POLL_TRANSITION_MS = 2000
M.POLL_BACKOFF_MS = 60000
M.POLL_BACKOFF_MAX_MS = 300000

-- What "off" looks like and how long silence must last to count.
M.CONFIRM_SILENCE_MS = 5000 -- measured 2026-12-03 (C8 to C10: refused for about 5 s, then silent for 3 minutes)
M.STANDBY_LOOKS = "silent" -- or "refused"; measured 2026-12-03 (no ARP, no ping, no port)
M.FRESH_READ_MS = 3000

-- Wake-on-LAN.
-- measured 2026-12-03: this burst woke the unit from the remote's off, from 4660 Power_Off and from POWR 0
M.WOL_PORTS = { 9, 7 }
M.WOL_BURST = 3
M.WOL_BURST_GAP_MS = 500
M.WOL_REPEAT_MS = 2000

-- Power sequences. Measured 2026-12-03 (the hardware session, nine wakes): ping at 18 s, PJLink at 41 to 43 s.
M.WAKE_WINDOW_MS = 120000 -- measured 2026-12-03
M.BOOT_WINDOW_MS = 120000 -- measured 2026-12-03
-- measured 2026-12-03: an input set sent at the first PJLink answer landed on the first try, four times of four
M.BOOT_SETTLE_MS = 1000
M.LATE_ADOPT_MS = 300000
-- The off: with the confirming OK below the unit is off about 6 s after the key (23 s without it, by the
-- countdown), so the hold and the window keep their values.
M.OFF_MIN_HOLD_MS = 5000 -- measured 2026-12-03
M.OFF_WINDOW_MS = 60000 -- measured 2026-12-03
-- The confirming OK (the settling contract, 2026-12-03; power_confirm.lua): 4660 Power_Off raises the projector's
-- own power-off dialog, which counts down and turns the unit off by itself after 23 s; the OK key (k01sU004) on
-- the dialog turns it off after about 6 s. OFF_CONFIRM_READ_MS after the Power_Off is acknowledged the driver reads
-- `%1INPT ?` once; only an ERR3 (the dialog is an Android screen) makes it press OK, once, on 4660, never
-- repeated and never on PJLink; any other answer sends nothing and the countdown finishes the off.
M.OFF_CONFIRM_OK = true -- measured 2026-12-03 (Power_Off then OK: ports closed 5.6 s after the key)
M.OFF_CONFIRM_READ_MS = 1000
-- The standby is a 4660 frame and the 4660 app opens after PJLink in a boot (PJLink 41 to 43 s after the wake; 4660
-- once, at 58 s, and not within 60 s in eight wakes), while a wake is over at PJLink's first answer. A Control4 Off
-- whose 4660 connect is refused (nothing written, so safe to try again) waits for it this long from the first
-- refusal, trying every POLL_TRANSITION_MS, then fails `not_sent`. Provisional: the hardware has timed 4660's first
-- answer once. 300 s since #55 (2026-12-14): 4660 was still refused 227 s after a wake on the house, and pjsim's
-- question (e) lost 13 % of Offs after a PJLink stall at 90 s and none at 300 s.
M.OFF_K01_WAIT_MS = 300000
-- #55: an Off with no fresh answer (PJLink accepting and greeting no one, as after a fast off and on) waits this long
-- from its first failed pair of reads, reading again every OFF_PJLINK_RETRY_MS, and goes at the first fresh answer;
-- the longest stall seen was about 5.5 min (2026-12-14). 0 restores the immediate no_fresh_answer.
M.OFF_PJLINK_WAIT_MS = 600000
M.OFF_PJLINK_RETRY_MS = 5000

-- Inputs.
M.INPUT_SETTLE_MS = 2000 -- measured 2026-12-03: the read-back shows the new input at 2.1 to 2.3 s
M.INPUT_TRIES = 3
M.INPUT_WINDOW_MS = 30000

-- Keys.
M.KEY_REPEAT_MS = 250 -- pending G1
M.KEY_HOLD_MAX_MS = 10000

-- UDP 4352: datagrams taken per minute, bind retry, gap between searches. A failed bind is tried again at the
-- steps of HUB_RETRY_MS (2 s, 10 s, 60 s), then every LISTEN_RETRY_MS, never hourly (2.0,
-- docs/projector-driver-design.md L2 (c): a 1.0 device never gives the port up by itself, so a 2.0 device takes it
-- within a minute of the 1.0 device's deletion; 1.0 waited an hour, research 10 PF10).
M.HINTS_PER_MIN = 10
M.LISTEN_RETRY_MS = 60000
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
-- or "shutdown"; measured 2026-12-03 (section 6.6: the standby, confirmed with OK; POWR 0 stays selectable)
M.POWER_OFF_PATH = "standby"
M.K01_KEEP = true -- one kept 4660 connection; measured 2026-12-03 (H21: a kept link stays open 5 minutes idle)
M.CLOSE_FROM_TIMER = false -- close a socket from a timer, not in its callback; pending K14
M.CONNECT_DRAIN_MS = 200000 -- a timed-out connect kept until it ends, then closed (#110); past Linux's 127 s
M.LISTEN_UDP = true -- pending K9, G7
M.UNBLANK_ON_POWER_ON = true -- measured 2026-12-03 (C11: the stored blank survives an off), owner question Q3 (yes)
M.GUARD_STARTUP_ON = true -- pending owner question Q5, K10

-- The frame (V59): which audio frame driver.xml declares (false: the fallback
-- frame, every audio capability False; his receiver owns volume; H30, H31, K19 and K13 not run), and the
-- maxima of the two delay properties, which the XML's <maximum> must equal.
M.AUDIO_FRAME = false
M.REPORT_DELAY_MAX_S = 120 -- Power On Delay (s); pending PTK1
M.INPUT_DELAY_MAX_S = 60 -- Input Delay (s) (beta 3: Input Switch Delay (s)); pending PTK2

-- Power-on timing (docs/power-timing-design.md; v1 V37 to V45). Readiness by
-- evidence is built and off; the power-on input profile; the hold of the
-- proxy ON lives in power_hold.lua and reads the two delay properties.
-- Measured 2026-12-03 (PTH2's sample, S1 to S4): every earliest set landed on the first try (L 0 s, read-back at
-- 2.3 s, no revert in 15 s); the source picture shows 30 to 33 s after the wake, PJLink first answers at 41 to 43 s.
M.TVAPP_EVIDENCE = false -- measured 2026-12-03: kept, no boot needed the evidence
M.TVAPP_CONFIRMS = 2
M.INPUT_AFTER_READY_MS = 0 -- measured 2026-12-03
M.INPUT_TRIES_ON = 12 -- kept
M.INPUT_WINDOW_ON_MS = 60000 -- from the first set; kept
M.INPUT_RETRY_GAP_MS = 5000 -- kept
M.INPUT_HOLD_MS = 3000 -- 0 = off; kept

-- Address finding and following (docs/address-follow-design.md; v1 V46 to
-- V50; docs/follow-enable-design.md section 4). Settled by Round 1 on the
-- controller, 2026-12-06 (#77): K3b and K3d for the flags, K8 route 1 and K16
-- for adoption; SHARE_UDP stays pending AFK1, K8 and K9a.
M.ADDRESS_ADOPT = true -- K3d (a) on both probe shapes, K8 route 1, K16 (2026-12-06, #77)
M.ADDRESS_FOLLOW = true -- K3b on both probe shapes (2026-12-06, #77)
M.MEASURED_OS = { "3.4.3" } -- K3b on both shapes; Director "3.4.3.727848-res" (2026-12-06, #77)
M.SHARE_UDP = false -- pending AFK1, K8, K9a (not run, follow-enable-design section 2.5)
M.REVERT_MS = 0 -- K3e: no revert at Back Up As or the Network page (2026-12-06, #77)
M.WRITE_SURVIVES = true -- K3c: the written address survives an update in place (2026-12-06, #77)
-- K3d (b): the cycle write, clear, write works on both shapes (AF12; 2026-12-06, #77)
M.ADOPT_UNDO_CLEARS = true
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
M.ARP_LAG_MS = 1000 -- K3b: GetDeviceMAC tracked at 0.0 s on both shapes, so max(1000, 1.5 x 0) (2026-12-06, #77)
M.CONFIRM_MS = 10000
M.CONFIRM_READS_MS = { 0, 1000, 3000, 6000 }
M.WRITE_READBACK_MS = 2000 -- K3b: the write read back at 0.0 s (R <= 1 s gives 2000; 2026-12-06, #77)
M.REJECT_MS = 600000
M.OFFER_MS = 600000
M.CANDIDATE_KEEP_MS = 120000
M.SETTLE_MAX_MS = 30000
M.SETTLE_POLL_MS = 250 -- how often the queue looks at address:settling() while a state-changing job is parked
M.QUIET_MAX_MS = 10000
M.EDIT_SETTLE_MS = 2000 -- K3a: a page edit's false and true came 3 to 5 ms apart (2026-12-06, #77)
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
	-- The OK that confirms the power-off dialog (OFF_CONFIRM_OK): the 4660 enter key, nowhere else, written at most once.
	power_off_ok = { kind = "key", servers = { "k01" } },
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

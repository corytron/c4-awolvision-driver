# v1 contract: architecture, 4.20 to 4.26

> Part of the v1 contract; the entry point, the decision index and the file map are in [`v1-design.md`](v1-design.md). Section and decision numbers are the contract's; history is in [`archive/v1-design-history.md`](archive/v1-design-history.md).

## 4. Architecture (continued)

### 4.20 `projector/delays.lua` and `projector/readiness.lua` (V33, V41)

```lua
-- projector/delays.lua (pure): the two delay properties as milliseconds
delays.report_ms(raw, cfg) -> ms   -- raw = Properties["Power On Delay (s)"]: '' / a non-number / negative -> 0; a decimal, written with a point or a comma, floors ("7.9" and "7,9" both read 7); above REPORT_DELAY_MAX_S clamps
delays.input_ms(raw, cfg) -> ms    -- the same for Properties["Input Switch Delay (s)"], clamped at INPUT_DELAY_MAX_S
```

```lua
-- projector/readiness.lua (pure rule plus a small recorder)
readiness.decide(f, cfg) -> "ready", reason | "wait", ms | nil
-- f = { now, first_up, last_pj_answer, tv_run, pj_unusable, k01_up }; reason is "evidence", "settle" or "k01_settle";
-- "wait" gives the time until the rule can change by itself, nil when only evidence can change it
local st = readiness.stages()
st:reset(kind, at)    -- kind "wake" or "first_answer"; t0
st:mark(name, at)     -- "wake" "up" "pjlink" "tvapp" "ready" "told" "input_landed"; the first mark wins
st:since(name) -> ms | nil    st:list() -> { { name, ms }, ... } in time order    st:clear()
```

BOOTING ends in **ready** at the first of (PT5, power-timing §4.3):

- **(a) evidence**: `TVAPP_EVIDENCE` is true (default **false**) and the last
  `TVAPP_CONFIRMS` `INPT ?` answers since the first contact are all `31` to `34`,
  with a PJLink answer since the first contact;
- **(b) settle** (v1): a PJLink answer since the first contact and
  `BOOT_SETTLE_MS` since the first contact;
- **(c) 4660 only** (v1): PJLink unusable for a reason of §6.2, the 4660 link up and
  `BOOT_SETTLE_MS` since the first up; or `BOOT_WINDOW_MS` ending with 4660 up and
  PJLink never answering (`ready_4660`).

A projector found already answering on PJLink is ready at once. Evidence can end
the wait earlier than the settle only when PTH2 has raised the settle above 5 s
(V41). The recorder is reset wherever `first_up` is cleared (silence confirmed,
`forget()`), at a new wake and on a change to UNKNOWN, **not** by an address
follow that keeps WAKING or BOOTING (V47). `delays_spec.lua` pins `''`, `'abc'`,
a negative, `'7.9'`, `'7,9'`, `nil`, an over-range value and exactly the maximum.

### 4.21 `projector/power_hold.lua` (V33, V38, V40)

Installs on power's object as `power_seq.lua` does; all new hold logic is here
(power-timing §10.3).

```lua
-- ctx additions: delays = { report_ms = fn() -> ms, input_ms = fn() -> ms }, on_timing = fn(list, kind, at_epoch)
H:hold_wanted(old, it) -> ms | nil  -- nil unless PT3: `old` is WAKING (or OFF/UNREACHABLE with a Control4 `on` intent `it`),
                                    --   told ~= "ON", and it.report_ms > 0; never for UNKNOWN (found), an outside boot or a late adoption
H:hold_arm(ms)                      -- arms timer "report"; self.hold = { due, due_epoch }
H:hold_release()                    -- timer end: PT4's checks, the refresh read if needed, then tells
H:contact_fresh() -> bool           -- the last PJLink reply, or a fresh NEW 4660 up, within FRESH_READ_MS; never the kept-link probe
H:hold_cancel(why)                  -- disarms, self.hold = nil; from request_off it also calls on_state(obs, obs,
                                    --   { reason = "report_cancelled", events = {} })
pw:state() adds: report_at (epoch or nil: when the proxy ON will go), reported (told == "ON"), stages (readiness:list()), stage_kind
pw:takes_input() -> bool            -- obs == "ON" and not (an `on` intent whose input step has not finished); proxy.lua uses it for SET_INPUT
```

`ready()` (obs == "ON") is unchanged for keys and the rest. The release's fresh
contact: when a PJLink reply line is younger than `FRESH_READ_MS` the `ON` goes
at once, otherwise one `INPT ?` goes first at `seq` priority and the release waits
for its answer or for confirmed silence; when PJLink is unusable the refresh is a
**new 4660 connection** (the driver closes the kept link and probes), since a
probe on an open kept link answers "connected" without a connect and proves
nothing.

### 4.22 `projector/address.lua` and `projector/address_follow.lua` (V34, V46)

The signatures of address-follow §12.3, which is the text for everything else.
All flags default off (V46); new modules follow §4.1's rules.

```lua
-- projector/address.lua: the record, the dealer's edits, the reconcile, the gates, the caps, the offer
local ad = address.new(ctx)
-- ctx: log, now, epoch, timer, config, store,
--      get = fn() -> host | nil          C4:GetBindingAddress(6001)
--      identity, finder, follower, queue, power, hub, transport, listener   LATE-BOUND: fn() -> object
--      switch = fn() -> bool             the property Find And Follow Address (an empty property reads On)
--      measured = fn() -> bool           C4:GetVersionInfo().version is in MEASURED_OS (AF24)
--      controller = fn() -> host | nil   C4:GetControllerNetworkAddress()
--      devices = fn() -> table | nil     C4:GetDevices({ C4iNames = C4:GetDriverFileName() }); nil = unknown, never "none"
--      row = fn(text)                    the Projector Address row (AF28)
--      on_edit = fn(kind)                "edit" or "cleared": after EDIT_SETTLE_MS, the driver runs v1's handler body
--      on_change = fn(info)              the surface: rows, Attention, Last Action
ad:start(dit)   ad:edited()   ad:sync()   ad:switched()   ad:candidate(c)   -- c = { address, mac, source }
ad:wake_started()   ad:wake_ended()   ad:outage(kind)   ad:mismatch()
ad:settling() -> bool   ad:when_settled(fn)   ad:verified() -> bool   ad:proven()
ad:use_this() -> true | false, reason          -- the action; reason is a key of texts.REASONS
ad:info() -> { state, ever, pending, offer = { address, mac, why } or nil, wrote, adopted, last_seen, searching,
               follows_left, follows_hour, follows_day, flapping_until, confirming }
ad:stop()
-- Persists awol.address. Never: writes while pending, stopped, switched Off or on a hostname; writes to an address a
-- sibling holds; uses an address the page does not show; sends anything to the projector.

-- projector/address_follow.lua: the candidate pipeline
local fl = follower.new(ctx)    -- ctx: log, now, timer, config, set = fn(host) (C4:SetBindingAddress(6001, host)),
                                --      address, identity, transport, power, queue (late-bound)
fl:run(candidate, how, done)    -- the gates have passed: the reads, write_binding, the ARP confirmation; done(ok, why)
fl:write(value, why)            -- write_binding: the ONLY caller of C4:SetBindingAddress
fl:confirming() -> bool    fl:stop()
```

The write (AF8): persist the record; read the binding and abandon unless it
equals `known`; `C4:SetBindingAddress(6001, value)`; set `known = value`; close
the kept 4660 link and abandon exchanges in flight to the old address (their late
results are dropped; a greeting that comes there later gets nothing of the
caller's, only the harmless read `%1CLSS ?`, #55); read the binding back within `WRITE_READBACK_MS`; at a quiet
point, **no `NetConnect`** (departure AF-D1). The confirmation (AF7): ARP equal to
the **stored MAC** twice at least a second apart, the first at least
`ARP_LAG_MS` after the write; a report's vouch never confirms an automatic write.

### 4.23 `projector/finder.lua` (V34)

```lua
local fd = finder.new(ctx)
-- ctx: log, now, timer, config, listener, transport (pjlink_at), hub (lookups),
--      anchor = fn() -> host | nil, mac = fn() -> mac | nil, override = fn() -> mac | nil
fd:window(done)              -- one search window: the broadcast, 5 s of replies, then done(list)
fd:heard(item)               -- a datagram item: { cmd, mac, ip, port, at }
fd:classify(candidate, done) -- the reads (CLSS ?, SVER ?, INF2 ?, no digest); done(class, strings)
fd:decide(list) -> "adopt", candidate | "offer", candidate | "offers", list | "none", why
fd:list() -> { { address, mac, class, model, claimed_by }, ... }       -- Found Projectors' data
fd:stop()
```

The classes (§10.4): this projector, used by device N, `LTV-3500Pro` not used,
another unit, another LTV model, not an AWOL LTV, outside this network, PJLink
busy, password set, not answering on TCP.

### 4.24 `projector/hub.lua` (V34, V49)

Dormant while `SHARE_UDP` is false; last in its writer's commit order so it can
slip a release without touching anything else.

```lua
local hb = hub.new(ctx)
-- ctx: log, timer, config, send = fn(id, command, params), siblings = fn() -> { id, ... } or nil, my_id = fn() -> id,
--      listener, mine = fn() -> { address, mac, verdict, state }, on_dgram = fn(item, ip, port), on_bye = fn(id)
hb:start()   hb:role() -> "hub" or "subscriber" or "none", hub_id
hb:command(name, params)     -- the seven AWOL_* commands of §3.13, held until late init is done
hb:forward(item, ip, port)   -- the hub: to every subscriber, capped (FORWARD_PER_MIN)
hb:who(done)                 -- the sibling round: done({ iam, ... }, complete)
hb:bye()   hb:stop()
```

Election, subscription, the forward cap, `WHO`/`IAM`, `BYE`, two hubs resolved by
the higher id yielding, and the fallbacks are address-follow §8.

### 4.25 `projector/avmt.lua` and `projector/volume.lua` (V36, V51, V52)

Dormant until the audio gate (V51): built, wired and tested with `AUDIO_FRAME`
both ways, used only when it is true. The shapes below are this contract's; the
agent that builds them records any change in its hand-back.

```lua
-- projector/avmt.lua: one AVMT set-then-read sequence at a time, for mute and blank
local av = avmt.new(ctx)       -- ctx: now, timer, log, config
av:acquire(name, start)        -- name "blank" or "mute"; start(release) runs when the lane is free (arrival order, inside the
                               --   caller's own window); the caller calls release() when its read-back ends
av:busy() -> bool    av:stop() -- stop drops waiting callers silently
```

`picture.lua` and `volume.lua` both call it; `driver.lua` hands the same object to
both; a mute never supersedes a queued blank or the reverse (no queue-key
coalescing between them).

```lua
-- projector/volume.lua: volume steps, ramps and mute
local vo = volume.new(ctx)     -- ctx: now, timer, log, config, queue, avmt, ready = fn() -> bool[, reason],
                               --      on_outcome = fn(record), on_mute = fn(muted, output)
vo:step(dir, from)             -- dir "up" or "down": one 4660 step (route vol_step), never repeated after a lost reply; steps of one
                               --   direction each within VOL_BURST_MS of the last share one record, written when the run ends
vo:hold(dir)   vo:release(dir) -- START_VOL_*, SET_VOL_UP and STOP_VOL_*: a bounded run paced at VOL_REPEAT_MS after each acknowledgement,
                               --   ending at the first of VOL_HOLD_MAX_MS, VOL_HOLD_MAX_STEPS, a release, an OFF or a failure; one record
vo:mute(state, from, output)   -- "On" or "Off": an avmt sequence (%1AVMT 21 or 20, read back, one re-send) ending accepted with
                               --   `stored`; on_mute(muted, output) only after a read equal to the write
                               -- "Toggle": the key mute_key once, never retried, accepted, no on_mute
vo:busy() -> bool    vo:stop()
```

`keys.lua` stays untouched. Volume and mute are state-changing: refused
`projector_off` or `projector_starting` while not ON, held on an identity
mismatch. The `no_reply` of the new 4660 frames is counted apart (§4.6).

### 4.26 `tools/make_icons.py` and `tools/icons/render_device.py` (V35, V57; `icons-design.md` §8)

**Rewritten the afternoon of 2026-12-03** (the character maps and the standard-library generator are
withdrawn with the pixel art, V58). `tools/icons/render_device.py` (numpy, run by hand when the art changes,
never by CI or `tools/build.sh`) renders the projector as a faceted low-poly figurine in its real grey and
writes the committed 16 and 32 px PNGs; `tools/make_icons.py` (standard library only, serial) holds the
paths (`COMPOSER`, `NAVIGATOR`, `SHIPPED = ("composer",)`), the PNG writer and the **checker** of the committed
files' properties (`--root`, `--navigator --out` for the K17 probe's Navigator group, `--inspect`);
`tools/tests/test_make_icons.py` checks the files, the checker and that nothing CI runs imports the
renderer; `build.sh`'s `check_package` requires every `image_source="c4z"` icon path to exist in the
package. Interface, rules and tests: `icons-design.md` §8 and §6.

---

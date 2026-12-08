# v1 contract: architecture, 4.9 to 4.19

> Part of the v1 contract; the entry point, the decision index and the file map are in [`v1-design.md`](v1-design.md). Section and decision numbers are the contract's; history is in [`archive/v1-design-history.md`](archive/v1-design-history.md).

## 4. Architecture (continued)

### 4.9 `projector/wol.lua`

```lua
local w = wol.new(ctx)     -- ctx: now, timer, log, config, send = fn(mac, port) (C4:SendWOL)
w:start(mac)               -- WOL_BURST rounds WOL_BURST_GAP_MS apart, then one round every WOL_REPEAT_MS
w:stop(why)  w:running() -> bool  w:count() -> packets sent
```

A round is one `C4:SendWOL(mac, port)` (API `32_serial_network_device/_22-SendWOL.md`)
per port of `WOL_PORTS`. Stops itself at `WAKE_WINDOW_MS` as a safety cap.
**Never**: sends without a MAC; runs two bursts; sends from a timer after
`stop`.

### 4.10 `projector/inputs.lua`

```lua
inputs.TABLE                -- §3.4 rows: { video, audio, name, pj, k01, var }, in back-panel order
inputs.by_binding(id) -> row | nil      -- a video or an audio id (2.0 beta 5: or an alias)
inputs.by_code(code) -> row | "android" | "other" | nil   -- an INPT ? answer
inputs.cause(result, info, generic) -> a key of queue.REASONS, or generic
local s = inputs.new(ctx)   -- ctx: now, timer, log, config, queue, on_input, on_outcome [, epoch]
s:want(binding) -> row | nil, "no input <id> on this projector"
s:apply(from, done)         -- done("landed" | "accepted" | "failed" | "superseded", detail), once
s:note(result)              -- every input_read result: updates the current input
s:current() -> row | "android" | "other" | nil, since (epoch), since_ms
s:wanted() -> row | nil     s:cancel(why)    s:stop()
```

**Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** a row carries `audio` (AV In's 3003, a declared input) or `alias` (an HDMI row's 3000 to 3002, no longer a connection in 2.0), and `by_binding` matches the video id, the audio id or the alias.

The sequence: when the last read already shows the input wanted, it reads
first and switches only if needed (so an input already shown is not re-sent,
`EC` R4); else `input_set`, then after `INPUT_SETTLE_MS` an `input_read`;
equal: landed; `android` or another input: `input_set` again, up to
`INPUT_TRIES` within `INPUT_WINDOW_MS`; then failed `input_not_confirmed`.
When PJLink cannot be read the sequence ends **accepted** with the queue's
reason (`not_read` when it gave none): there is no other read-back (`08`
R1.1).

- `from` `"proxy"` or `"programming"`: an outcome record of its own (cmd
  `"input"`); `"power"` or `"resume"`: the input step of a power-on, no
  record here (power reports the whole `ON`). `want()` with an unknown id
  records nothing: its caller refuses.
- A newer `want()` replaces the older and restarts a running sequence: the
  older command's record and `done` say superseded, or accepted when its set
  was already written; a power-on waiting for the input step follows the new
  sequence. A second `apply()` for the input in progress joins it.
- `cancel(why)` ends a running sequence (its `done` says superseded) and
  writes nothing more.
- Record reasons: `input_not_confirmed` (with `seen`), a key of
  `queue.REASONS` when nothing was written or nothing could be read,
  `not_sent`, `not_read`, `no_reply`, `projector_error` (an `ERRn`),
  `unsupported` (a 4660 `k01n`), `superseded`, `identity_held`.
- **Never** selects an input because a poll saw another one (`EP` R2); never
  builds a code outside §3.4.

**Amended 2026-12-03 (V42; power-timing §7, §10.3).**

```lua
s:apply(from, done)   -- from "power" or "resume": the power-on profile; "proxy" or "programming": V11's
-- profile = { tries, window, gap, hold, pre_set_ms, fresh_first }:
--   V11's  { INPUT_TRIES, INPUT_WINDOW_MS, 0, 0, 0, false }
--   power  { INPUT_TRIES_ON, INPUT_WINDOW_ON_MS, INPUT_RETRY_GAP_MS, INPUT_HOLD_MS,
--            INPUT_AFTER_READY_MS + it.input_ms, true }
-- done detail gains: sets = n, landed_ms, held = true or nil, reverted = "android" or "other" or <name> or nil
```

- The power-on step **begins with one fresh `%1INPT ?`**; a read that already shows
  the wanted input ends it landed (nothing sent, no delay, no hold read).
  Otherwise the first set waits until `pre_set_ms` after the step began, **one
  more `INPT ?`** confirms the set is still needed, and only a disagreeing answer
  is followed by the set. With PJLink unreadable the set goes after the wait and
  the step ends accepted. `pre_set_ms` is counted from the step's start, the
  window from the first set; the wait and the profile live inside `inputs.lua`,
  so the verify path and the set path cannot bypass them.
- Sets are spaced at least `gap` apart and a repeat only follows a read that
  disagreed; **the window governs** (12 sets at a 5 s gap fill 60 s; the cap by
  tries is a safety bound).
- After a landing that followed a set, one more read at `hold` is **observation
  only**: a different input ends the `ON` failed `input_reverted` (V43) and
  nothing is sent again; `reverted` names what was seen.
- (a) `Inputs:want()` with a different row retires the old sequence and begins a
  new one at once; the replacement **inherits the power-on profile and its carried
  power dones**. (b) The job deadline follows the profile. (c) A second `apply`
  for the input in progress joins it and the **longer** profile wins. `cancel` and
  `stop` kill every timer, the pre-set wait and the hold read included.
- Split into `inputs_seq.lua` if `inputs.lua` (398 lines) passes 500.

### 4.11 `projector/keys.lua`

```lua
keys.KEYS     -- up, down, left, right, ok, back, menu, settings, home -> { rcnc = 0..8, k01 = id | nil, name }
keys.PROXY    -- proxy command -> key, e.g. UP, START_UP and STOP_UP -> "up"
keys.proxy(cmd) -> key, "press" | "hold" | "release"   -- nil for a command that is not a key
local k = keys.new(ctx)   -- ctx: now, timer, log, config, queue, ready = fn() -> bool[, reason], on_outcome [, epoch]
k:press(key, from) -> true | nil, reason
k:hold(key[, from]) -> true | nil, reason
k:release(key)    k:busy() -> bool    k:stop()
```

- One key in flight; extra presses refused (`key_in_flight`), never queued,
  never retried. A hold presses once now, then once `KEY_REPEAT_MS` after each
  reply, until released or `KEY_HOLD_MAX_MS` has passed since it began; a
  press with no reply in `KEY_REPLY_MS` "may have been pressed" and ends the
  hold, unrepeated.
- `ready()` returns false with a reason while the projector is not ON:
  `projector_off`, or `projector_starting` while it boots.
- Records (cmd `"key"`, what the key): one per press; one per hold, when it
  ends (`detail.hold`, `detail.presses` accepted, `detail.ended` =
  `released`, `cap`, `another_key` or a failure's reason). accepted (no
  reason); refused `projector_off`, `projector_starting`, `key_in_flight`,
  `unknown_key`, `identity_held`; failed `no_reply`, a key of
  `queue.REASONS` when nothing was written (`pjlink_held`, `no_route`,
  `expired` …; `not_sent` otherwise), `projector_error`, `unsupported` (a
  4660 `k01n`). Home has no 4660 row, so with PJLink unusable it fails with
  PJLink's reason.

### 4.12 `projector/picture.lua`

```lua
local p = picture.new(ctx)   -- ctx: now, timer, log, config, queue, on_outcome, on_blank = fn(blanked, how) [, epoch]
p:blank(state, from)         -- "On" | "Off" | "Toggle"
p:after_power_on(done)       -- done("landed" | "accepted" | "failed" | "unchanged" | "superseded", detail)
p:note(result)               -- every blank_read result
p:state() -> { blanked = bool | nil, how = "set" | "stored" | nil, at = epoch | nil, code = "11" | ... }
p:stop()
```

- Only `%1AVMT 11` and `%1AVMT 10` are built (never 2x or 3x: they share the
  one stored value, `08` R2.2). A set lands when `AVMT ?` returns the value
  set ("the projector stores On"); it is sent again once when the read-back
  disagrees.
- **Toggle** reads first: a stored `11` or `31` (blanked) sets Off, anything
  else (`10`, `30`, a 2x code) sets On, since a 2x code says nothing of the
  laser and the picture is taken as shown; a read that fails ends the Toggle
  failed `not_read`, with nothing set.
- `after_power_on`: `UNBLANK_ON_POWER_ON` off: `unchanged` (`switch_off`);
  a stored value other than `11`: `unchanged`; `11`: one `AVMT 10`, then
  landed, accepted or failed as for a set; it makes no record (power
  reports).
- Records (cmd `"blank"`, what `On`, `Off`, or `Toggle` when it could not
  read): landed (`detail.stored`, `detail.set_at`); accepted (the projector
  said `OK` and no read followed: the queue's reason, or `not_read`); failed
  `stored_other`, `no_reply`, the queue's reason when nothing was written
  (`not_sent` otherwise), `not_read`, `projector_error`; refused `bad_state`,
  `identity_held`; superseded (a later blank before this one's set was
  written; accepted when it was).
- A stored `11` that this driver did not set (a never-used unit, another
  PJLink client) is shown as "stored by the projector" (`how = "stored"`),
  never as blanked by Control4.

**Amended 2026-12-03 (V52; av-compliance §5.5).** After `%1AVMT 21` the
projector answers `21` to `AVMT ?`, which says nothing of the laser, so:
`Picture:note` keeps the last known blank state across a 2x code (the row shows
it as "last known"); `Toggle` works from a known state (a stored `10`, `11`,
`30` or `31`, or the in-memory one) and from an unknown one (a 2x code and no
in-memory state, as after a Director restart: `awol.seen.blank` only seeds
variables) **refuses** with `blank_unknown` ("the laser state is not known:
choose Blank On or Off"); `after_power_on` stays conditional (one `AVMT 10` only
when the stored value reads `11` or `31`; a 2x code writes nothing and is logged;
whether a blank can hide behind a stored 2x is H31's question, and only then the
owner's Q19). Picture and mute share **one AVMT sequence at a time** through
`avmt.lua` (§4.25); they are not coalesced by queue key.

### 4.13 `projector/identity.lua`

```lua
local id = identity.new(ctx)
-- ctx: log, epoch, timer, config, store,
--      arp = fn() -> mac | nil       C4:GetDeviceMAC(6001) (API 32_serial_network_device/_7-GetDeviceMAC.md)
--      override = fn() -> text       the MAC Address Override property
--      search = fn() -> false | other   listener:search(); false when nothing was sent
--      listening = fn() -> bool      listener:status().bound
--      on_change = fn(verdict, info) info as id:info()
--    optional: address = fn() -> host | nil   (the bound address: where a report must come from)
--              project = fn() -> text         (the MAC Address row as the project kept it, EC L15)
id:mac() -> mac | nil, how    id:reset()    id:check(done)    id:report(ip, mac)
id:strings(t) -> "changed" | nil    id:held() -> bool    id:verdict()
id:accept_current() -> info | nil, why    id:use_previous() -> info | nil, why
id:locate() -> bool           -- a wake got no answer (EP A1): one search, if allowed
id:info() -> { mac, how, at, stored, override, arp, reported, verdict, held, checking, wifi,
               moved = ip | nil, family = "ltv" | "other" | nil, model, sver, name, clss, history }
id:stop()
```

Verdicts: **learned** (nothing stored and no override: the ARP MAC at the
dealer's address, `EP` A8); **same** (ARP equals the MAC in use, or ARP
differs and the `ACKN` from the bound address within `IDENTITY_REPORT_MS`
equals it: another interface, `EP` A6; an ARP MAC a report once vouched for is
accepted again without a search); **unverified** (no ARP entry: another
segment, `EP` N3; not a hold); **mismatch** (ARP differs and the report differs
or does not come, or no listener is bound, or no search may be sent).

- `held()` is true from a mismatch until a click (Use This Projector, Use
  Previous Projector) or a later check that finds the MAC in use again;
  **while a doubt waits for the report**; and **while the identity strings
  show another AWOL line** (`CLSS ?` other than `CLASS2`, or a firmware not
  starting `V1.`: `family = "other"`, `EP` A4). A missing ARP entry, a
  silence, time or a reset never releases a hold. Reads are never held.
- Searches: at most one per `SRCH_MIN_GAP_MS` from this module; Find
  Projector's searches are the listener's and do not count.
- A report of the stored MAC from another address only sets `info.moved`
  (Attention, §10.3); the address never moves (V17).
- **Persists** `awol.identity`. **Never** overwrites the stored MAC except on
  first learning or a click; never learns from a report or another address;
  logs a MAC only as its last two octets.

**Amended 2026-12-03 (V46, V47; address-follow §12.3).** `id:arp_now()` (a pure
read of `GetDeviceMAC(6001)`, no verdict); `id:adopt(mac)` (a **tentative** MAC,
in memory, `how = "ackn"`, never vouched for: `check` against it is strict);
`id:settle_adopted()` (persists it, history as `learn`); `id:drop_adopted(mac)`
(forgets an adopted MAC, history kept, so Use Previous Projector still works);
`id:vouched(mac, arp) -> bool` (a pair recorded earlier at the bound address);
`id:check` **parks while `ctx.settling()`** and runs when it ends, so a forged
host's report cannot be vouched for meanwhile; `id:report(ip, mac)` also calls
`ctx.on_candidate(ip, mac, "ackn")` for a report of the MAC in use from another
address; **`id:locate()` is removed** (the address module owns the searches);
`info.moved` stays as evidence but **no longer feeds Attention** (AF16). Seam if
the file passes 500 lines: its Searches and Clicks sections to
`identity_clicks.lua`.

### 4.14 `projector/listener.lua`

```lua
local l = listener.new(ctx)
-- ctx: log, timer, now, config,
--      create = fn(port, delim, udp) -> ok, err   C4:CreateServer (API 33_server_sockets/_2-CreateServer.md)
--      destroy = fn(port)                         C4:DestroyServer (API 33_server_sockets/_3-DestroyServer.md)
--      broadcast = fn(payload, port)              C4:SendBroadcast (API 32_serial_network_device/_18-SendBroadcast.md)
--      address = fn() -> host | nil, mac = fn() -> mac | nil (identity:mac),
--      on_hint = fn(dg), on_ackn = fn(ip, mac)    dg = { cmd, value, mac, ip, port, at }
--    optional: epoch = fn(), on_status = fn(status)   (when bound or err changes)
l:start()            -- create(4352, "", true): no delimiter; on failure one more try per LISTEN_RETRY_MS
l:data_in(handle, data, ip, port)   -- from the global OnServerDataIn (API 33_server_sockets/_5-OnServerDataIn.md)
l:search() -> true | false, why     -- one "%2SRCH" CR broadcast to 4352; false when not bound
l:status() -> { bound, err, last = { at, cmd, ip, epoch } | nil, seen, retry_at, hints, limited, dropped, searched }
l:stop()             -- destroys only a server this object holds
```

- Each `%2…` item of a datagram is parsed (it may end with CR or with
  nothing, `08` R2.4); anything else, this controller's own search echo
  included, is logged at debug and dropped.
- An item from the bound address, or an `LKUP` or `ACKN` carrying the MAC in
  use, becomes `on_hint`, at most `HINTS_PER_MIN` a minute; every `ACKN` also
  goes to `on_ackn`.
- `search()` sends on every call while bound (a Find Projector click is one
  search); the identity check limits its own (§4.13). Without the listener
  bound no reply can be heard, so nothing is sent.
- A failed bind is reported in `status()` and the log and retried every
  `LISTEN_RETRY_MS`; the port is never fought over. `LISTEN_UDP` false: nothing
  is bound.
- Persists nothing. **Never** treats a datagram as a state.

**Amended 2026-12-03 (V46, V49; address-follow §12.3).** The ctx gains
`armed = fn() -> bool`, `on_candidate = fn(item)`, `forward = fn(item, ip, port)`,
`subscribed = fn() -> bool` and `retry_ms = fn(attempt) -> ms` (the hub's
schedule; default `LISTEN_RETRY_MS`). `l:forwarded(item, ip, port)` runs the same
acceptance as a datagram heard directly. An `LKUP` or `ACKN` from an unknown
address is a **candidate** when the device is armed or the MAC is the one in use
(`LKUP_ANY_PER_MIN`). **`l:search(owner)` is the one place that enforces the 60 s
gap and the hourly cap** for every non-click caller (identity, finder, address)
and refuses with `gap` or `hour`; a click is exempt from the gap and counted.
`l:rebind()` tries to bind now. **`l:status()` carries `bound` (this device holds
the socket), `receiving` (bound, or subscribed with a refresh the hub confirmed),
`role` and `hub`**; `search` works while `receiving`; with `SHARE_UDP` false
`receiving` equals `bound`. The five consumers of `status().bound` that mean
"this device can hear UDP 4352" read `receiving`.

### 4.15 `projector/store.lua`, `projector/texts.lua`, `projector/surface.lua`

```lua
local s = store.new({ get = fn(key), set = fn(key, value), delete = fn(key), log = log })
-- the driver wraps C4:PersistGetValue(key), C4:PersistSetValue(key, value), C4:PersistDeleteValue(key)
-- (API 26.5_persistence/_3-PersistGetValue.md, _4-PersistSetValue.md, _2-PersistDeleteValue.md)
s:load() -> { [key] = value }      -- every key of §3.11, read once
s:get(key) -> a copy | nil
s:put(key, value) -> true | false | nil, why   -- true written, false unchanged, nil refused (unknown key, bad shape)
s:delete(key) -> true | false | nil, why       -- put(key, nil) deletes too
s:schema() -> n | nil, newer       s:stop()
```

Only §3.11's keys exist, so no desired state can be persisted. `awol.schema`
is written as 1 when absent and never rewritten when higher or malformed;
under a newer schema the known keys are used as usual. Reads are tolerant (a
field of the wrong type dropped, an unknown field kept and carried over on
every put), writes strict (a malformed put refused and logged), only on
change; it never raises.

**`texts.lua`** (pure) turns state into the words of §10: `texts.status(s)`,
`texts.last_action(record)`, `texts.attention(items)`, `texts.power(state)`,
`texts.ports(health)`, `texts.input(current)`, `texts.picture(state)`,
`texts.projector(identity)`, `texts.found(list)`, `texts.seconds(ms)`.
`texts.REASONS` has a phrase for every key of `queue.REASONS`, of
`power.REASONS` and of the record reasons of §4.10–§4.12 and §4.17;
`texts.FAULTS` marks the refusal reasons that are faults (§1.2). Every
dealer-facing text is chosen by key; a spec checks that no key lacks a
phrase.

**The outcome record**:

```lua
record = {
  seq = n,            -- set by the surface: 1, 2, … per runtime start, no gaps
  cmd = "on" | "off" | "input" | "blank" | "key" | "action" | "unsupported",
  what = "HDMI 1" | "OK" | "Test Connection" | ...,   -- with cmd and from, which command it was
  result = "landed" | "accepted" | "failed" | "refused" | "superseded",
  reason = <a key of texts.REASONS> | nil,      -- nil only for landed or accepted with nothing to add
  detail = { ... }, ms = elapsed, at = epoch,
  from = "proxy" | "programming" | "action" | "resume" | "outside",
  event = 5 | 6 | nil,                          -- set by power for its two failure events
}
```

The module that ends a command makes its record (power for `ON` and `OFF`,
inputs, picture and keys for theirs, the proxy for the refusals of §4.16,
actions for the actions and a command with a bad parameter) and passes it to
`on_outcome`; the driver hands it to `surface:outcome`.

**`surface.lua`** writes Composer and programming, every C4 call under
`pcall`:

```lua
surface.add_variables(c4, seen, by_code)   -- OnDriverInit: §3.8 in order, seeded from awol.seen
local sf = surface.new({ c4 = C4, log = log, seen = <awol.seen>, by_code = inputs.by_code })
sf:row(name, text)   sf:var(name, value)   sf:event(id)   sf:binding_status(online)
sf:test_condition(name, params) -> bool
sf:power(new, old, why)   sf:input(current, since)   sf:picture(state)   sf:attention(items)
sf:outcome(record) -> text   sf:status(s)   sf:counts()   sf:history() -> { record, ... }   sf:stop()
```

`sf:outcome(record)` numbers the record (`seq`), keeps the last `HISTORY_MAX`
records (`sf:history()` returns copies, oldest first), logs **one line per
record**, `Outcome #<seq> <cmd> <result> <reason>: <Last Action text>` (warn
for failed, info otherwise), writes Last Action (only when the text changes:
the history, not the row, is what counts), and fires event 5, 6 or 8 as §1.2
says (`record.event` first). Rows and variables are written only on change;
events fire only for real changes, at start-up only when the state differs
from `awol.seen`.

**Amended 2026-12-03 (V46, V61, V66).** `store.lua`: `awol.address` is a key
(validated shape, tolerant reads, strict writes, unknown fields kept).
`texts.lua` keeps `FIELDS`, which gains `was`, `why`, `n`, `time` and `typed`, and
**a template placeholder with no field renders `?` instead of raising** (the
Attention refresh must never fail); the Last Action builders move to
`texts_records.lua` first (a pure move), and the new texts live in
`texts_timing.lua`, `texts_address.lua` and `texts_audio.lua`; `texts_reasons.lua`
gains the keys of §3.14. `surface.lua`: `sf:timing(text)` writes the
`Power-On Timing` row; `surface:address_outcome(record)` writes Last Action and one
log line and keeps its **own** ring of `ADDRESS_HISTORY_MAX` records: address
records are not command outcomes, never count in AC1's tally or the 50-record
history and fire no event; Found Projectors is written from the finder; the
Attention items come from `address:info()`. `Surface:power` is **not changed**
(a held `ON` with an observed ON only re-writes the observed word and `IS_ON`,
no events).

### 4.16 `projector/proxy.lua`

Registers `dispatch.binding(5001)` handlers (`common/dispatch.lua`) and sends
notifications with `C4:SendToProxy(5001, name, params)` (API
`25_proxy/_5-ReceivedFromProxy.md`, `_6-SendToProxy.md`).

```lua
local px = proxy.new({ log, send = fn(cmd, params), power, inputs, keys, on_outcome,
                       by_binding = inputs.by_binding, epoch })
px:register(dispatch)
px:power(on)          -- ON or OFF, only when it differs from the last sent (the first after a start always goes)
px:state(new, old)    -- power's transition, as §6.5 says
px:input(row)         -- INPUT_CHANGED { INPUT = row.video }, only for a new input of §3.4
px:command(name, params)   px:stop()
```

| Proxy command | Does | Record |
| --- | --- | --- |
| `ON` | `power:request_on({ from = "proxy" })` | power's |
| `OFF` | `power:request_off({ from = "proxy" })` | power's |
| `SET_INPUT` (the key `INPUT` or `Input Binding ID`: any spelling that, upper-cased with spaces and underscores removed, reads `INPUT` or `INPUTBINDINGID`; `PREV DEV LIST` and `Output Binding ID` ignored; V45) | `power:request_on({ input = id })` when off or turning off; `inputs:want` + `inputs:apply("proxy")` when on; an id outside §3.4 refused (`EC` R16) | power's or inputs'; a refusal: the proxy's (`no_input`, or `no_input_given`) |
| `UP`, `DOWN`, `LEFT`, `RIGHT`, `ENTER` | `keys:press` | keys' |
| `MENU`, `SETTINGS`, `HOME`; the `START_`/`STOP_` form of every key | `keys:press`; `keys:hold` / `keys:release` | keys' (one per press, one per hold) |
| `BACK`, `CANCEL`, `EXIT` | key back | keys' |
| volume and mute (`PULSE_VOL_*`, `START_VOL_*`, `STOP_VOL_*`, `SET_VOLUME_LEVEL`, `MUTE_*`) | refused (V15), each one, while `AUDIO_FRAME` is false; routed to `volume.lua` and `avmt.lua` when it is true (V52) | `unsupported`, reason `volume`: "Not supported by the projector: the room's receiver or soundbar controls volume" |
| `PULSE_INPUT`, `INPUT_TOGGLE`, `TV_VIDEO`, `SET_DEFAULT_INPUT` | refused (`AV` A14, A15) | `unsupported`, reason `choose_input`: "Not supported: choose an input" |
| `PASSTHROUGH` (`PASSTHROUGH_COMMAND`), **ASSUMED**: neither display command list names it (below) | the named command, through this table | the named command's |
| `GET_DEFAULT_INPUT`, `DISCONNECT_OUTPUT`, `CONNECT_OUTPUT` | logged, nothing sent (`AV` A15, A16; `CONNECT_OUTPUT` is in `LOG_ONLY` until K4 shows the real set, V45) | none (informational) |
| anything else (channel, tone, number, transport, `INFO`, `GUIDE`, `RECALL`, `PAGE_*`, `PIP`, `CLOSED_CAPTION`, `PULSE_ASPECT_RATIO`, `EMIT_*`, unknown names) | logged at debug (`AV` A9, A10, A17) | `unsupported`, reason `unsupported`: "Not supported by the projector: <name>" |

Command names come from PP `28_tv_proxy_commands/` and
`18_projector_proxy_commands/`; the plain d-pad names that neither page lists
are handled anyway (`AV` A10).

**`PASSTHROUGH` is ASSUMED, not sourced (second pass).** It appears on no page of
`28_tv_proxy_commands/` or `18_projector_proxy_commands/`; the only mention of
the word under `~/c4-tools/reference/` is `PASSTHROUGH_PROXY` in the universal
minidrivers overview (FUND `21_universal_minidrivers/_1-OVERVIEW.md`), which is
another mechanism. v1 built it as an inert handler: it only re-enters this table
and refuses a nested one, so it can send nothing the table does not already send.
**K4 gains the observation "is `PASSTHROUGH` ever sent to a `tv` device"** (§11.5).
The settling PR keeps the row, and records the observation as HOUSE, only if K4
saw it sent; otherwise it removes the handler, its `NAMED` entry, this row and the
cases in `proxy_spec.lua` and `lifecycle_spec.lua`'s AC1 table. Until then it stays
as built, and no wave-1 agent touches it.

**Amended 2026-12-03 (V38, V45, V52; power-timing §10.3, av-compliance §5.4).**

- `SET_INPUT` asks `power:takes_input()` instead of `ready()`: while a Control4
  `ON` runs and its input step has not finished it folds into the `ON` through
  `request_on` (PT12, PTA7); afterwards it is a lone command with V11's profile.
  A lone `SET_INPUT` while the projector is not ready still wakes it (A92).
- `INPUT_CHANGED` is held while `power:state().report_at` is non-nil and sent right
  after the `ON` that follows the hold (TR4); `Proxy:state` drops a held one when
  `new` is neither BOOTING nor ON and on `why.reason == "report_cancelled"`.
  `Proxy:state` acts on `why.reason == "report_released"` like any `why.proxy`.
- With `AUDIO_FRAME` true: `PULSE_VOL_UP`, `PULSE_VOL_DOWN` and a run of them go
  to `volume:step`; `START_VOL_*` and `SET_VOL_UP` start a bounded ramp, a
  `STOP_VOL_*` ends one (accepted by name, informational when nothing runs);
  `MUTE_ON` and `MUTE_OFF` go through `avmt` as `%1AVMT 21` and `20` (accepted
  with `stored`, never landed; `MUTE_CHANGED { output, MUTE }` only after a write
  read back equal, with the output id the command carried, else 4000);
  `MUTE_TOGGLE` is the key `k01sU009` once, never retried; `SET_VOLUME_LEVEL`,
  tone, balance and loudness are refused ("the projector sets volume in steps
  only"); all of them are refused `projector_off` or `projector_starting` while
  not ON. With it false the table above stands. **`MUTE_CHANGED` is the only
  notification added**; `VOLUME_LEVEL_CHANGED` is never sent.

### 4.17 `projector/actions.lua`

```lua
local ac = actions.new({ log, now, epoch, timer, transport, queue, identity, listener, power, picture, keys,
                         surface, texts, on_outcome, address = fn() -> host | nil,
                         pjlink = <projector.pjlink>, evidence = <transport.evidence> })
ac:register(dispatch)   ac:ackn(ip, mac)   ac:stop()
```

Registers `dispatch.actions` for §3.6 and `dispatch.commands` for §3.10.
Test Connection and Find Projector only read (`ac:ackn` collects Find
Projector's replies); Use This Projector and Use Previous Projector change
only the driver's own identity. Picture Blank goes to `picture:blank`, Send
Key to `keys:press`, which make their own record; a parameter outside the
command's LIST is refused here (`bad_state` or `unknown_key`). Every action
and command ends in exactly one record (cmd `"action"` for the actions).

**Amended 2026-12-03 (V46, V61).** Step 0: `actions_address.lua` takes Find
Projector and the `ACKN` code from `actions.lua` (a pure move). Then
`ac:use_this_address()` with every outcome and reason of address-follow §12.5
(`nothing_to_use`, `offer_stale`, `other_mac`, `claimed`, `address_switched_off`,
`write_refused`; a click on it makes one action record); Find Projector classifies
each answer, sets the offer through the finder and still never writes the address;
Use This Projector calls `address:proven()`. Both new texts live in
`texts_address.lua`.

### 4.18 `driver.lua` (the coordinator's)

| Entry point | Does |
| --- | --- |
| `OnDriverInit(dit)` | `surface.add_variables` from the persisted `awol.seen`; `C4:AllowExecute(false)` in a release build (as the scaffold); nothing else (FUND `28_api_specific_info/_2-DRIVERINIT.md`) |
| `OnDriverLateInit(dit)` | build the objects in dependency order (store, tcp_tx, transport, queue, identity, wol, inputs, picture, keys, listener, power, proxy, actions); replay the properties; the OS check; Debug Mode's deadline; `queue:set_unsupported` from `awol.unsupported`; `listener:start()`; `power:start(dit)`; `C4:GetBoundProviderDevice` for the Inputs row at late init and at each power-on (API `32/_4`; 0 means nothing bound, HOUSE) |
| `OnDriverDestroyed` | every object's `stop()`, the listener's (which destroys only the UDP server it holds) and the store's last; `tcp_tx.invalidate()`, which closes every TCP client and link the driver holds (`AV` A73); nothing sent to the projector |
| `OnDriverRemovedFromProject` | the same; **no** command to the projector (`EC` L7) |
| `OnNetworkBindingChanged(6001, bound)` | `power:hint("address")` and `transport:k01_close`; with no address: the queue cleared with its reason, binding offline, Status "No address" (`EC` N3–N5) |
| `OnConnectionStatusChanged` | logged only (route C never connects 6001) |
| `OnServerDataIn` | `listener:data_in` |
| `ReceivedFromProxy`, `ExecuteCommand`, `OnPropertyChanged` | `common/dispatch.lua` |
| `TestCondition(name, params)` | `surface:test_condition` |

**What `driver.lua` computes itself**: the Status row (`texts.status`), the
Attention items, the Control Ports row, the start record ("Director started;
projector off", "Updated to build N; projector on, HDMI 2"), Debug Mode's
automatic Off after `DEBUG_HOURS`, `awol.controller` and `awol.unsupported`.
The proxy device's id, for the Inputs row, comes from
`C4:GetBoundConsumerDevices(C4:GetDeviceID(), 5001)` (API
`32_serial_network_device/_3-GetBoundConsumerDevices.md`,
`22_miscellaneous/_11-GetDeviceID.md`). The PJLink Password property bypasses
`common/dispatch.lua`'s debug line, so the password never reaches the log.

**Wiring**: the queue's `on_result` feeds `power:note`, `inputs:note` and
`picture:note` (power passes the identity strings to `identity:strings`
itself); `on_unsupported` persists `awol.unsupported`; every `on_outcome`
goes to `surface:outcome`; power's `on_state` goes to `surface:power` (with
`why`), `proxy:state` and the Status row; the listener's `on_hint` to
`power:hint("datagram")`, `on_ackn` to `identity:report` and `actions:ackn`;
`ctx.epoch` is `os.time`; wol's `send` is `C4:SendWOL`; identity's
`listening` is `listener:status().receiving` (V62: every consumer that means "can hear", S4's missed-input count included, reads `receiving`). `OnServerDataIn` joins the globals
of `.luacheckrc`. The coordinator also writes `config.lua`, `driver.xml` and
the fake runtime's additions (§11.1).

**Amended 2026-12-03 (V62; address-follow §12.3, power-timing §10.3).** The
coordinator wires with the O table (74 of 180 locals used before this change;
`tools/lua_limits.py` passes), in the build order store, tcp_tx, transport, queue,
identity, wol, inputs, picture (with avmt), keys, volume, listener, finder,
follower, hub, address, power, proxy, actions, `address` reached by the others
through late-bound closures (`function() return O.address end`, the pattern
`listening` already uses). `OnNetworkBindingChanged` calls `address:edited()` and
**nothing else**: v1's body (clear the queue, UNKNOWN, `power:hint("address")`, the
4660 close) becomes `on_address_edit(kind)`, which the address module calls after
`EDIT_SETTLE_MS` for a dealer edit or a clear. The `delays` closures read
`Properties["Power On Delay (s)"]` and `["Input Switch Delay (s)"]` (the exact keys
carry spaces and parentheses) at receipt; `on_timing` is wired to
`surface:timing`; **`first_rows()` writes the none text to `Power-On Timing` at
every late init**; `status_of()` passes `report_at`. The property handler for
`Find And Follow Address` is `dispatch.properties["Find_And_Follow_Address"]`; the
two delays have none. The seven `AWOL_*` commands register in `dispatch.commands`
at load (wave 2: until `hub:start()` the handler hands a message to `hub.hold`;
`hub.clear()` runs on the destroy paths only; `on_bye` is not wired because
nothing consumes it, and `on_ackn` feeds the finder through the click's window
alone, `actions:ackn`, while every other window reaches the address module
through its candidate path). `OnDriverDestroyed` and `OnDriverRemovedFromProject` call
`hub:bye()` first; `STOP_ORDER` gains `address`, `follower`, `hub`, `finder`,
`volume`, `avmt`. Dev builds ship `ADDRESS_ADOPT`, `ADDRESS_FOLLOW` and `SHARE_UDP`
off. **`driver.lua` computes none of the rows** (the Status states, the Attention
items, Control Ports): `rows.lua` does, owned by P11 (V62), and `driver.lua` calls
it with `address:info()`, `listener:status()`, `hub:role()` and the power state.

### 4.19 Two flows

**A source picked while the projector is in standby** (`EC` R1; possibly
`SET_INPUT` before `ON`, possibly each twice):

1. `SET_INPUT {INPUT=1000}`: `power:request_on({ input = 1000 })` (the
   projector is off). `ON`: the same intent, no second sequence.
2. `power`: MAC known, identity not held: WAKING; `wol:start(mac)`; one read
   every 2 s through the queue, PJLink's `INPT ?` and a 4660 probe (a
   connect) in turn, so PJLink is looked at every 4 s (V68, item 5).
3. The first read that answers or probe that is accepted, from either
   server: BOOTING; `wol:stop`; `identity:check`; proxy `ON`. On the measured
   unit that is PJLink, 41 to 43 s after the wake (seen up to 4 s later by the
   alternation), and 4660 only much later (once, at 58 s, and not in the reads of the other eight wakes).
4. A PJLink answer and `BOOT_SETTLE_MS` since the first contact (1 s after
   it, when PJLink was the first): ON; event Powered On;
   `picture:after_power_on`; `inputs:apply`: `%1INPT ?` first, `%1INPT 31`
   and `%1INPT ?` = `31` when a set is needed: landed; proxy
   `INPUT_CHANGED {INPUT=1000}`; Last Action "On: landed in 46 s (HDMI 1
   confirmed)" (on the shared fake with the unit's timings: 46 s when the
   projector already shows the input, about 52 s when a set and its
   read-back are needed).

**Room Off while on** (`EC` R5): `OFF`: the last reply line is younger
than `FRESH_READ_MS`, or an `input_read` is queued first (two at most). Then the off path:
`standby`, 4660 `Power_Off`, `k01y`; or `shutdown`, `%1POWR 0`,
`%1POWR=OK`. SHUTTING_DOWN; probes every 2 s; two silent contacts at least
`CONFIRM_SILENCE_MS` apart after `OFF_MIN_HOLD_MS`: OFF; proxy `OFF`; event
Powered Off; Last Action "Off: landed in 20 s (OK pressed on the projector's power-off screen)": the
projector is dark about 6 s after the command, and the off lands at confirmed silence, about 20 s after it
(the 5 s of refused connections after the ports close do not count as silence, then two silent contacts at
least `CONFIRM_SILENCE_MS` apart; about 38 s when no OK was pressed).

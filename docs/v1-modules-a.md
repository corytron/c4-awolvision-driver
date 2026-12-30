# v1 contract: architecture, 4.1 to 4.8

> Part of the v1 contract; the entry point, the decision index and the file map are in [`v1-design.md`](v1-design.md). Section and decision numbers are the contract's; history is in [`archive/v1-design-history.md`](archive/v1-design-history.md).

## 4. Architecture

### 4.1 Layout and conventions

```
src/common/tcp_tx.lua                 one TCP exchange, or a kept link, over C4:CreateTCPClient (new)
src/common/md5.lua                    MD5 in pure Lua, arithmetic only (new)
src/awol_ltv3500/driver.lua         entry points and wiring (coordinator)
src/awol_ltv3500/driver.xml         §3 (coordinator)
src/awol_ltv3500/projector/
  config.lua      constants, switches, routes (§6.4; coordinator)
  pjlink.lua      PJLink codec (pure)
  k01.lua         the 4660 codec and its frame table (pure)
  transport.lua   PJLink exchanges, the 4660 link
  health.lua      per-server health: the table and its outcome rules (seam cut from transport, V61; 2026-12-03)
  queue.lua       one command in flight, priorities, coalescing, query retry
  queue_route.lua routing, the fallback and AC3's exception (seam cut from queue, V61; 2026-12-03)
  power.lua       the power state machine: state, intents, entry points
  power_seq.lua   power's wake, off and polling (methods installed on power's object)
  power_evidence.lua  power's evidence: note and the contact_* helpers (seam cut from power_seq, V61; 2026-12-03)
  power_hold.lua  the report hold of the proxy ON (PT2 to PT4; new 2026-12-03, §4.21)
  power_confirm.lua  the OK that confirms the projector's power-off dialog (settling contract, V68; 2026-12-03, §4.8)
  readiness.lua   the ready rule and the stage recorder (new 2026-12-03, §4.20)
  delays.lua      the two delay properties as milliseconds (pure; new 2026-12-03, §4.20)
  wol.lua         Wake-on-LAN bursts
  inputs.lua      the input table and the input sequence, with the two profiles of V42
  inputs_seq.lua  the sequence itself, if inputs.lua passes 500 lines (new 2026-12-03)
  keys.lua        navigation keys, held keys
  picture.lua     laser blank
  avmt.lua        the one AVMT sequencer for mute and blank (new 2026-12-03, dormant until the audio gate, §4.25)
  volume.lua      volume steps, ramps and mute (new 2026-12-03, dormant until the audio gate, §4.25)
  identity.lua    the MAC, the identity check, the hold, history
  identity_clicks.lua  identity's searches and clicks, if identity.lua passes 500 lines (new 2026-12-03)
  listener.lua    UDP 4352: datagrams, the search, candidates, the hub's receiving side
  address.lua     the address record, the dealer's edits, the reconcile, the gates, the caps, the offer (new 2026-12-03, §4.22)
  address_follow.lua  the candidate pipeline: reads, write_binding, confirmation, undo (new 2026-12-03, §4.22)
  finder.lua      searches, the heard list, the classes, the decision (new 2026-12-03, §4.23)
  hub.lua         the UDP 4352 hub and the messages between devices (new 2026-12-03, dormant: SHARE_UDP, §4.24)
  store.lua       persistence with the schema version
  texts.lua       every Composer text (pure): FIELDS and the rendering
  texts_records.lua  the Last Action builders (seam cut from texts, V61; 2026-12-03)
  texts_reasons.lua  the phrase of every reason key (texts' data)
  texts_timing.lua, texts_address.lua, texts_audio.lua  the new texts (pure; new 2026-12-03)
  surface.lua     properties, variables, events, conditionals
  rows.lua        the Status, Attention, Control Ports and start-record computation (seam cut from driver.lua by the coordinator, V61; the address states, items and ports are P11's, V62)
  proxy.lua       the proxy's commands and notifications
  actions.lua     Composer actions and programming commands
  actions_address.lua  Find Projector, Use This Address and the ACKN code (seam cut from actions, V61; 2026-12-03)
tools/make_icons.py                   the icon PNGs, standard library only (V57, §4.26; 2026-12-03)
```

Rules for every module:

- Lua 5.1, tabs, `.luacheckrc` clean, no globals, `local M = {} … return M`,
  `require("projector.<name>")` or `require("common.<name>")`, nothing outside
  the package, no LuaSocket (API `3_whats_new/_7-WhatsNewin400.md`), no Snap
  One code. Each function stays far under Lua 5.1's 180 locals and 50
  upvalues (`tools/lua_limits.py`); each module aims under 500 lines.
  Four files stand above it for v1, each with its next seam named:
  `transport.lua` (664: the health table and its outcome rules move to
  `projector/health.lua`), `queue.lua` (634: routing, the fallback and AC3's
  exception move to `projector/queue_route.lua`), `texts.lua` (615, with
  `texts_reasons.lua` already split out: the Last Action builders move to
  `projector/texts_records.lua`), `driver.lua` (820: the Status, Attention,
  Control Ports and start-record computation moves to `projector/rows.lua`).
- **Amended 2026-12-03 (V61):** each file has exactly one writer across all
  contracts, and each writer cuts its own seam as step 0, a pure move with its
  existing spec unchanged and green, before adding features: `transport` to
  `health.lua` and `queue` to `queue_route.lua` (the transport and queue agent),
  `power_seq` to `power_evidence.lua` (the power agent), `actions` to
  `actions_address.lua` (the actions agent), `texts` to `texts_records.lua` (the
  texts agent), `driver.lua` to `rows.lua` (the coordinator, wave 0's pure move; then
  P11's, V62). There is no global "piece 0" barrier. New logic goes in new files; `power.lua` (501 lines)
  and `power_seq.lua` (487) take only the few edited lines named in §4.8.
- **Pure modules** (`pjlink`, `k01`, `texts`, `texts_reasons`, `texts_records`,
  `texts_timing`, `texts_address`, `texts_audio`, `config`, `delays`,
  `common/md5`, and `readiness.decide`) call no C4 function and keep no state
  between calls (`readiness.stages()` is a small recorder object).
- **Stateful modules** are `M.new(ctx)` objects. Every DriverWorks call they
  need comes through `ctx`, so specs inject fakes. Shared `ctx` fields:

  | Field | What the driver passes |
  | --- | --- |
  | `now()` | milliseconds, `C4:GetTime()` (API `34_timer/_2-GetTime.md`) |
  | `epoch()` | `os.time()`: the driver's only call of it; every module takes seconds from `ctx.epoch`, so specs fake the clock (the fake runtime does not fake `os.time` or `os.date`) |
  | `timer(ms, fn)` | `C4:SetTimer(ms, fn)` (API `34_timer/_1-SetTimer.md`, `ms` ≥ 1), returning a handle with `:cancel()` |
  | `log` | `common/log.lua` |
  | `config` | `projector/config.lua` |

- Every object has `:stop()`: it cancels its timers and sets `stopped`, and
  every timer or socket callback of the object returns at once when
  `stopped` is set. Calls into another object's callbacks run under `pcall`,
  with the error logged.
- No module reads another's fields; it calls the methods given here.
- Logs: the address is logged; a MAC only as its last two octets
  (`…:53:01`); the PJLink password and any digest never (`EP` rule 7).

**The exchange result** every transport call returns, and every module that
reads evidence takes:

```lua
result = {
  server   = "pjlink" | "k01",
  op       = "input_read",         -- the route key of §4.5
  outcome  = "replied" | "connected" | "refused" | "unreachable" | "connect_timeout"
           | "busy" | "greeting_closed" | "not_pjlink" | "auth_required" | "auth_rejected"
           | "no_reply" | "reply_timeout" | "reply_closed" | "overflow" | "error" | "cancelled"
           | "resting" | "unusable",     -- §5.1, §5.3
  written  = true | false,         -- the command's bytes were handed to Write
  reply    = <pjlink.reply()> | <k01.reply()> | nil,
  at       = ms, t = { connect = ms, greeting = ms, reply = ms },
  code     = n | nil, msg = text | nil,
}
transport.evidence(result) -> "answer" | "up" | "refused" | "silent" | "none"
```

`answer`: a reply line was read (any value, `ERR3` included; `k01y` or
`k01n`). `up`: TCP was accepted, so a server listens, but no answer came
(`busy`, `greeting_closed`, `auth_required`, `auth_rejected`, `no_reply`,
`reply_timeout`, `reply_closed`, a 4660 connect `connected`). `refused`: the
address refused. `silent`: `connect_timeout` or `unreachable`. `none`: not
attempted (`resting`, `unusable`, `cancelled`).

### 4.2 `common/tcp_tx.lua`

TCP over `C4:CreateTCPClient()` (API `14_lua_tcp_client/`: `_1-Overview.md`,
`_2-Close.md`, `_3-Connect.md`, `_6-OnConnect.md`, `_7-OnDisconnect.md`,
`_8-OnError.md`, `_9-OnRead.md`, `_11-Option.md`, `_13-ReadUntil.md`; `Write`
from the example in `_1-Overview.md`, which has no page of its own). Generic:
it knows no projector. Two shapes: a one-shot **exchange** (PJLink) and a
kept **link** (4660).

```lua
local tcp_tx = require("common.tcp_tx")
local tx = tcp_tx.new({ client = fn() -> C4:CreateTCPClient(), timer = fn(ms, fn) -> handle,
                        now = fn() -> ms, log = common.log, config = projector.config })
local run = tx:exchange({
  host = "10.0.2.160", port = 4352, connect_ms = 3000, nodelay = true,
  greeting = nil | { ms = 3000, max = 64, on_line = fn(line) -> bytes | nil, reason },
  write = nil | bytes,                  -- written in OnConnect when there is no greeting
  reply = nil | { ms = 5000, max = 256 },
}, done)                                -- done(result) once, from a 1 ms timer
run:cancel(reason)
local link = tx:open({ host, port = 4660, connect_ms, nodelay = true }, on_open, on_closed)
link:send(bytes, { ms = 3000, max = 128 }, done)
link:is_open() -> bool    link:close(why)
tx:stop()                 -- this instance's runs and links end; nothing more is reported
tcp_tx.invalidate()       -- OnDriverDestroyed: every run and link of the Lua state ends
result = { outcome, written, line, greeting, at, t = { connect, greeting, reply }, code, msg }
```

| Step | Outcomes |
| --- | --- |
| connect | `connected` (a link, or a run with nothing to write); `refused` (`OnError` code 111 before `OnConnect`, HOUSE, the only code relied on); `unreachable` (any other code before `OnConnect`); `connect_timeout`; `error` (`Connect` returned nil) |
| greeting | `greeting_timeout` (its deadline; the transport calls it `busy`); `greeting_closed` (closed before a line); `overflow` |
| after the write | `replied`; `no_reply` (closed with nothing); `reply_closed` (closed after part of a line); `reply_timeout`; `overflow`; `error` (`OnError` after `OnConnect`) |
| a link's send | `replied`; `reply_timeout` (the link then closes); `reply_closed` (the peer closed: the link ends `disconnected`); `error` when bytes arrive while no send waits (the link ends `unexpected_data`); `overflow` |
| any | `cancelled` |

- `line` and `greeting` hold the raw bytes with their terminators; the
  codecs strip and parse. `t` holds each step's time, or the time it had
  taken when the connection ended in it.
- `written` is true as soon as the bytes are handed to `Write`.
- `on_open(result)` and `on_closed(why)` fire once each. A link is single-use:
  once closed, a new one is opened.
- A line ends at the first CR or LF (a `ReadUntil` function); lines empty
  after stripping CR, LF, NUL and spaces are skipped (so `RCNC`'s second CR is
  harmless).
- `on_line` runs synchronously inside `OnRead` and its bytes are written in
  the same callback: no PJLink connection ever waits on the driver.
- `nodelay` sets `client:Option("nodelay", true)` before `Connect`.
- Every step has its deadline; a deadline closes the client (`Close(false)`)
  and its late `OnError` is ignored; generation numbers keep every callback
  of a closed connection, and every timer of a finished step, from acting.
- **Amended 2026-12-13 (#110):** no client is let go while Director may still
  hold its socket. On the house's OS 3.4.3 a `Close` did not end a pending
  connect, and Director kept one descriptor per timed-out connect until its
  4096 were gone (2026-12-12). A connection that ends while its connect is
  pending is still closed, then kept (`CONNECT_DRAIN_MS`, 200 s, past
  Linux's 127 s of SYN retries); its first later callback (the cancel's or
  the kernel's `OnError`, or an `OnConnect` after all) closes it again, with
  flush, as does the backstop. After a connection's last `Close`, tcp_tx
  keeps nothing of the client, and the client's callbacks become no-ops.
  The house showed (build 116) that Director frees such a socket only when
  the client object is destroyed: tcp_tx asks the driver for a full
  collection (`ctx.collect`) one second after it lets a client go, and the
  transport's PJLink wrapper passes tcp_tx's no-op (`tcp_tx.NOP`) through
  unwrapped, so nothing of the request keeps the client reachable.
  None of this reaches the caller, who hears `connect_timeout` at the
  deadline as before.
- `done` runs from a 1 ms timer, never inside a socket callback. Whether a
  `Close` made inside `OnRead` takes effect at once is K14's question;
  `CLOSE_FROM_TIMER` (default false) moves it to that timer.
- `new()` makes no C4 call; the driver starts no exchange or link before
  `OnDriverLateInit` (`_1-Overview.md`). Persists nothing. **Never**: connects
  twice in one connection; writes after a deadline; logs a byte written or
  read (a line may carry a digest).

**MD5** (V22): `common/md5.lua` gives `md5.hex(text)` (32 lower-case hex
characters) and `md5.digest(text)` (16 bytes), arithmetic only. The driver
passes the transport `C4:Hash("MD5", text, { return_encoding = "HEX" })`,
lower-cased, when `C4:GetSupportedDigests()` lists MD5, else `md5.hex`.

### 4.3 `projector/pjlink.lua` (pure)

```lua
pjlink.LINES            -- the only lines the driver can build (§5.2), by name
pjlink.line(name, param) -> "%1INPT 31\r" | nil, "not allowed"
pjlink.greeting(raw) -> { auth = false } | { auth = true, seed = "498e4a67" } | { erra = true } | nil, why
pjlink.auth_prefix(seed, password, md5hex) -> 32 lower-case hex           -- md5hex(seed .. password)
pjlink.reply(raw, cmd) -> { class = "1" | "2", cmd = "INPT", value = "31" | "OK" | ..., err = nil | "ERR1".."ERR4" }
                        | { erra = true } | nil, why
pjlink.datagram(raw) -> list of { cmd = "LKUP" | "POWR" | "INPT" | "ACKN", value = text, mac = mac | nil }
pjlink.mac(text) -> "00:00:5e:00:53:01" (lower case, colons) | nil
pjlink.input(value) -> "31".."34" | "other" (value "0") | "android" (err "ERR3") | nil
```

Parsing follows `08` R2: CR, LF and CR LF end a line; leading NULs and
spaces stripped; text before the first `%` ignored; command letters compared
exactly (upper case); the reply class taken as it comes (it is fixed per
command and not always the request's, §5.2); `PJLINK 0 ` with its stray
space; a datagram may have no terminator; a MAC is accepted in either case
and normalised to lower case. A reply for another command is
`nil, "other command"`. `line()` refuses everything V23 lists.

**Amended 2026-12-03 (V52):** `line()` also builds `%1AVMT 21` and
`%1AVMT 20`, the discrete mute and unmute (V23 amended: `31`, `30` and `SVOL`
are still never built, `31` and `30` because they blank the picture too);
`pjlink_spec.lua` pins the closed set of AVMT lines and its count. The lines
are built whatever `AUDIO_FRAME` says; nothing sends them until the audio
modules are wired and the frame is true.

### 4.4 `projector/k01.lua` (pure)

```lua
k01.ROWS                  -- §5.3's table: id -> { frame, kind }
k01.frame(id) -> bytes | nil, "never send"
k01.reply(raw) -> { ack = true } | { nak = true } | nil, why     -- "k01y" / "k01n", CR (08 R1.2)
```

v1's rows only (§5.3): `power_off`, the four inputs and eight keys. There are
no query rows: 4660 has no reachable query in build 20250506 (`08` R1.1).

**Amended 2026-12-03 (V52):** `k01.ROWS` gains `vol_up` (`k01sP201`),
`vol_down` (`k01sP200`) and `mute_key` (`k01sU009`, kind `toggle`), with their
shapes in the shape rule; the `P` stub family with a value, and every other
volume frame, stay in the never-send list (§5.3, V23). Built dormant.

### 4.5 `projector/config.lua` (the coordinator's)

Every constant, switch and the route table of §6.4, one place, so a check's
result is a one-file change. Agents read it and never edit it; a needed
change goes to the coordinator. Routes, by op (first usable server first):

| Op | Default route | Kind |
| --- | --- | --- |
| `power_off` | `k01` (`POWER_OFF_PATH` = `standby`) | toggle |
| `power_off_full` | `pjlink` (`POWER_OFF_PATH` = `shutdown`) | one-way |
| `input_set` | `pjlink`, `k01` | absolute |
| `input_read` | `pjlink` | query |
| `blank_set`, `blank_read` | `pjlink` | absolute / query |
| `key` | `pjlink`, `k01` (not Home) | key |
| `identity_read` | `pjlink` (`NAME`, `INF2`, `SVER`, `CLSS`) | query |
| `probe` | `k01` (a connect: opens the kept link) | probe |
| `mute_set` | `pjlink` (`%1AVMT 21`, `%1AVMT 20`) | absolute (audio frame only, V52) |
| `mute_read` | `pjlink` | query (audio frame only) |
| `mute_key` | `k01` (`k01sU009`) | toggle (audio frame only) |
| `vol_step` | `k01` (`k01sP201`, `k01sP200`), never PJLink: `SVOL` never replies | key (audio frame only) |

**Amended 2026-12-03 (V46, V61):** `config.lua` also holds every constant of
§6.4's new rows, each at its default. It stays immutable: a runtime "off" of
`ADDRESS_ADOPT`, `ADDRESS_FOLLOW` or `SHARE_UDP` is module state, never a write
to the table.

### 4.6 `projector/transport.lua`

One exchange per call on PJLink; one frame per call on the kept 4660 link;
owns each server's health (§6.2).

```lua
local tr = transport.new(ctx)
-- ctx: now, timer, log, config, tx (a common.tcp_tx), address = fn() -> host | nil,
--      password = fn() -> text, md5 = fn(text) -> hex, on_health = fn(server, health, why)
tr:pjlink(line, opts, done)    -- opts = { reply_ms, op }; done(result) once
tr:k01(id, opts, done)         -- opts = { reply_ms, op }; opens the link if needed, sends one frame
tr:probe(done)                 -- opens the 4660 link if it is not open
tr:k01_close(why)              -- the projector went off, the address changed, or stop
tr:health(server) -> { state, since, rest_until, detail, reason, last }
tr:usable(server, op) -> true | false, why, reason
tr:password_changed()   tr:stop()
transport.evidence(result) -> "answer" | "up" | "refused" | "silent" | "none"
transport.REASONS        -- this module's part of queue.REASONS (§4.7)
```

- PJLink: §5.1's steps; tcp_tx's `greeting_timeout` becomes `busy`; its
  `no_reply` (a close after the line with nothing) stays `no_reply`, the
  firmware's answer to a line it does not know.
- 4660: §5.3; a reply deadline is `no_reply` and the link closes itself.
- **A probe on an open link** answers `connected` with `kept = true` at
  once, without a connect. So a caller that must see whether the projector
  still accepts (power, after a written off) calls `k01_close` first.
- **PJLink occupied**: while one of the driver's own PJLink exchanges has
  waited more than `GREETING_SLOW_MS` for its greeting (an idle projector
  greets at once), `usable("pjlink", op)` is false with `pjlink_slow`; the
  exchange in flight runs on to its own deadline. So a command with a second
  route goes to 4660 at once instead of queuing behind, or trying, a held
  thread (AC3).
- A call while one of that server's own exchanges is in flight ends
  `unusable` (reason `in_flight`) with no socket; no address: `unusable`
  (`address_unset`); a resting or unusable server: `resting` or `unusable`
  with the health's reason. A watchdog ends a call tcp_tx never answers,
  with `written = true` when the bytes had been handed over.
- Every result that is not `replied` or `connected` carries `reason`, a key
  of the closed list (§4.7); `usable`'s third value and `health.reason` are
  keys of the same list.
- Evidence (§4.1): `replied` is an answer; `busy`, `greeting_closed`,
  `auth_required`, `auth_rejected`, `not_pjlink`, `no_reply`,
  `reply_timeout`, `reply_closed`, `overflow` and `connected` are up (a
  server listened); `error` is up when it came after a connect, else none;
  `refused` is refused; `connect_timeout` and `unreachable` are silent;
  `resting`, `unusable` and `cancelled` are none.
- How each outcome moves health is §6.2's table; the outcomes it names leave
  health as it is.
- Lines are logged without the authentication prefix; the password and the
  digest never.
- **Never**: retries (the queue's job); opens 4352 without a line; opens a
  second connection to a server while one of its own is open; sends while
  `address()` is nil.

**Amended 2026-12-03 (V49, V52, V61; address-follow §12.3, av-compliance
§5.5).** The health table and its outcome rules move to `projector/health.lua`
first (a pure move, `transport_spec.lua` unchanged). Then:

- `tr:pjlink_at(host, line, opts, done)`: one exchange at a host that is not the
  bound address. It **never authenticates** (a `PJLINK 1` greeting ends it
  `auth_required` with nothing of the caller's written; since 2026-12-05, #55,
  the connection carries only the harmless `%1CLSS ?`, no digest, which a
  password-protected host answers `PJLINK ERRA` before it closes), never
  touches `health`, never uses the
  bound address's in-flight slot; at most one exchange per host at a time, and
  §6.2's busy rest rules per host (a small table cleared after `VERIFY_MS`);
  the same deadlines and evidence mapping as `tr:pjlink`.
- `ctx.verified = fn() -> bool`: a `PJLINK 1` greeting at the bound address is
  answered with a digest only when it returns true; otherwise the exchange ends
  `unverified`, nothing of the caller's written (only the harmless `%1CLSS ?`,
  no digest, #55), no health note (AF21).
- `_deliver` adds `host = req.host` to the result it hands on.
- A **separate counter** for the `no_reply` of the new 4660 frames (volume steps
  and the mute key): it never feeds `K01_MUTE_LIMIT` while
  `K01_AUDIO_COUNTS_TOWARD_MUTE` is false (ARA4).

### 4.7 `projector/queue.lua`

```lua
local q = queue.new(ctx)   -- ctx: now, timer, log, config, transport, identity,
                           --      on_result = fn(job, result), on_unsupported = fn(op, server, map)
local id, why, reason = q:submit(job)   -- nil, why, reason when refused at once: done is then never called
job = { op, kind = "query" | "absolute" | "key" | "toggle" | "one_way" | "probe",
        prio = "user" | "seq" | "poll", key, pjlink = line, k01 = id, name,   -- name: a label for logs
        changes_state, reply_ms, deadline = ms (ctx.now's clock), done = fn(result, info) }
-- info = { attempts, server, why, reason }
q:cancel(key_or_id, why) -> n   -- queued jobs end "cancelled"; an exchange in flight finishes, its done says cancelled
q:clear(why)   q:idle() -> bool   q:stop()
q:unsupported() -> { ["op:server"] = true }   q:set_unsupported(map)   q:forget_unsupported(why)
queue.REASONS            -- the closed list below
```

- **One exchange in flight per server, and normally one across both**
  (`EP` T12); never two of the driver's own connections to 4352. Jobs start
  from a 1 ms timer, never inside `submit`. Order: `user`, then `seq`, then
  `poll`; first in, first out within one. **The one exception** (AC3): while
  the driver's own PJLink exchange waits past `GREETING_SLOW_MS` for its
  greeting (`usable` says `pjlink_slow`), the first queued `user` job that has
  a 4660 frame and a 4660 route (an input, a key but Home) starts on 4660 at
  once, beside it; it never tries PJLink and ends accepted (an input: not
  confirmed). PJLink-only jobs and `seq` or `poll` jobs wait as before and
  end `pjlink_held` when the exchange in flight ends `busy`.
- **Coalescing**: a job with a `key` replaces the queued, not yet started job
  of that key, whose `done` gets `superseded`. A **query** whose key is queued
  or in flight joins it: one exchange, and each request gets its result.
- **Keys**: a `key` job while another key job is queued or in flight is
  refused at submit (`key_in_flight`).
- **Routing**: the first server of `config.ROUTES[op]` for which the job has
  something to send and `transport:usable()` allows; none: `unusable`
  (`no_route`, or the health's reason).
- **Fallback**: only after an attempt that wrote nothing, only to the next
  server of the route, never twice on one server.
- **Retry**: only a `query`, once, after its write, on a new connection.
- **Deadline**: a job not started by `deadline` ends `expired`.
- **Identity**: a `changes_state` job while `identity:held()` ends `refused`
  (`identity_held`).
- **Unsupported** (`EP` S6, T7): `no_reply` for one op on one server twice in
  a row, with an answer from that server in between, marks the pair; routing
  skips it; `on_unsupported(op, server, map)` lets the driver persist the map
  in `awol.unsupported`; `set_unsupported` restores it at start and
  `forget_unsupported` clears it when `sver` changes.
- A watchdog ends an attempt the transport never answers, as written.
- **Every attempt's result** goes to `on_result(job, result)` as it arrives
  (the fallback's first attempt included, for its evidence); the final one
  then goes to `done(result, info)`. An ending without an exchange goes to
  both, from a 1 ms timer. After `stop()` nothing is reported or sent.

**The closed list of reasons.** Every `why` text has a stable key beside it:
`info.reason`, `result.reason`, `submit`'s third value, `usable`'s third
value, `health.reason`. Dealer-facing texts are chosen by key (`texts.lua`
has a phrase for each); the `why` texts are only logged. `queue.REASONS`:

| Group | Keys |
| --- | --- |
| PJLink | `pjlink_held` (busy, or resting after busy), `pjlink_slow` (the driver's own exchange waits past `GREETING_SLOW_MS` for its greeting; a fault like `pjlink_held`; phrase "PJLink held by another system (no greeting yet)"), `pjlink_off` (refuses while 4660 answers), `pjlink_password_required`, `pjlink_password_rejected`, `not_pjlink` |
| 4660 | `k01_mute` |
| the network | `refused`, `unreachable` (connect timeout, no route), `closed` (closed before the greeting), `no_reply` (written, no answer: a deadline or a close), `bad_reply` (an overflow or a line no codec reads), `error`, `no_result` (the layer below never answered) |
| the driver | `address_unset`, `in_flight`, `never_send`, `cancelled`, `stopped` |
| the queue | `identity_held`, `unsupported`, `superseded`, `expired`, `no_route`, `bad_job`, `key_in_flight` |
| health only | `not_contacted` (unknown: start, address or password change), `answered` (ok) |

The outcome records' own reasons (§4.8, §4.10–§4.12, §4.17) are further keys
of `texts.REASONS`; a reason a record takes from an exchange is one of the
list above.

**Amended 2026-12-03 (V49, V52, V61).** Routing, the fallback and AC3's
exception move to `projector/queue_route.lua` first (a pure move,
`queue_spec.lua` unchanged). Then:

- `q:quiet() -> bool`: no exchange of the driver's own in flight to the bound
  address.
- `ctx.settling`: a state-changing job that is submitted, or reaches the front,
  while it returns true is **parked** under its own deadline (`SETTLE_MAX_MS`) and
  released when it turns false or when that deadline ends, then follows the
  normal path (a held identity still refuses). A parked job is never refused and
  never ends `identity_held` for the wait.
- `ctx.proven` is called when a state-changing exchange is written.
- The new routes of §4.5 are served generically; mute and volume jobs are
  state-changing (refused off or starting, held on an identity mismatch).

### 4.8 `projector/power.lua` and `projector/power_seq.lua`

The state machine of §6.1. `power.lua` holds the state, the intents and the
entry points; `power_seq.lua` installs the wake, the off, the evidence and
the polling on the same object (nothing calls it from outside). It sends
nothing except inside its own sequences, which only Control4 commands start.

```lua
local pw = power.new(ctx)
-- ctx: now, epoch, timer, log, config, queue, transport, wol, identity, inputs, picture, store,
--      address = fn() -> host | nil, on_state = fn(new, old, why), on_outcome = fn(record)
pw:request_on({ input = binding | nil, from = "proxy" | "programming" | "resume" })
pw:request_off({ from = "proxy" | "programming" })
pw:note(result)    pw:hint(kind)    pw:start(dit)    pw:stop()
pw:state() -> { observed, desired, since, intent = { kind, input, deadline, started } | nil, outside,
                word, since_epoch, will_wake, wake_failed_at, off_path }
pw:ready() -> bool -- observed == "ON"
power.REASONS      -- the record reasons below
```

**`on_state(new, old, why)`**: `new` and `old` are §6.1's internal names
(`power.WORDS` gives the Composer words); `why = { reason, proxy, events,
outside, start, dit }`. `why.proxy` is `"ON"` or `"OFF"` when §6.5 says to
tell the proxy now, never the same twice in a row within one runtime start
(the first after `pw:start` always goes). `why.events` lists the power events
of §3.7 due at this change (1, 2, 3, 4); at the first settled state after a
start or an address change they follow `awol.seen` (`EC` L12, L14). A call
with `new == old` only refreshes Status (`why.reason` `"will_wake"` or
`"off"`).

**`on_outcome(record)`**: one record per Control4 command (`cmd` `"on"` or
`"off"`, §4.15), with `record.event` = 5 or 6 when Power On Failed or Power
Off Failed fires; records with `from = "outside"` for changes made outside
Control4 (`outside`, `found_on`, `found_off`). A command folded into a
running one of the same kind shares its record. Reasons:

| Cmd | Result | Reasons |
| --- | --- | --- |
| on | landed | `ready` (woken), `already_on` |
| on | accepted | `input_not_confirmed` |
| on | failed (event 5) | `no_answer`, `input_failed`, `turned_off_again`, `not_answering`, `window`, `wake_not_sent` |
| on | refused | `no_mac`, `no_address`, `identity_held` (faults: event 5); `startup_guard`, `unknown_input`, `projector_off`, `dropped_at_start`, `expired` (rules: no event) |
| on | superseded | `superseded_by_off` |
| off | landed | `silence`, `already_off`, `stayed_off` |
| off | failed (event 6) | `still_answering`, `refusing`, `path_unusable`, `no_fresh_answer`, `never_ready`, `not_sent`, `not_answering` |
| off | refused | `identity_held`, `no_address` (faults: event 6); `dropped_at_start`, `expired` (a waiting Off that a restart or an update cut off, #124: no event) |
| off | superseded | `superseded_by_on` |

What the code does, as §6.1 records: a fresh answer is a **reply line** within
`FRESH_READ_MS`; a 4660 connect is not one, so with PJLink held or switched
off a standby off is never sent without one (the coordinator's decision), and
the path is never switched. Amended for #55 (2026-12-14): after the two reads
the Off waits, reading again every `OFF_PJLINK_RETRY_MS` (5 s) for
`OFF_PJLINK_WAIT_MS` (10 min) from the first failed pair, and goes at the first
fresh answer, in On or in Turning Off (a wait for 4660 it met); only past the
wait does it end failed `no_fresh_answer`, its detail naming `waited_ms` (edge
case P17). The wait for 4660 (`OFF_K01_WAIT_MS`) grew from 90 s to 300 s: the
house saw 4660 still refused 227 s after a wake, and pjsim's question (e) lost
13 % of such Offs at 90 s and none at 300 s. Both waits extend the Off's
deadline to cover themselves. Amended for #124: an `OFF` received during a
wait starts that wait's time again; an Off that ends at its deadline while it
waits names `cause` and `waited_ms` too; `state().off_waits` is true while it
waits (Status); and `awol.off_wait` (§3.11) lets the next start record an Off
that a restart cut off, which is never resumed. An `OFF` received
while waking stops the burst and gets its one record later: when the late
boot is put back off, or at `LATE_ADOPT_MS` (`stayed_off`). A late boot after
a failed wake applies the asked input with no second record. At start a
PJLink answer goes straight to ON with no settle wait. BOOTING with 4660 up
and PJLink never answering becomes ON when `BOOT_WINDOW_MS` ends
(`ready_4660`). A written off whose ports then refuse while `STANDBY_LOOKS` is
`silent` ends failed `refusing`, observed UNREACHABLE. An off that wrote
nothing is retried once. A resumed `ON` keeps its window from receipt and lands
`ready`; `no_fresh_answer`'s detail names `cause` (why the reads failed) and
`path`. The identity strings are read once per session (from
start-up, an address change or a silence to the next), at the first PJLink
answer, so a factory reset is caught when PJLink answers again.

- **Persists** `awol.intent` (when the On outlives the call that received it;
  deleted when the intent ends or an Off begins), `awol.off_wait` (while an Off
  waits),
  `awol.seen` (on each change of the observed power), `awol.wake_seen`.
- **Never**: sends Wake-on-LAN, an off or an input outside a sequence a
  Control4 command started; sends anything at start-up but reads; sends the
  4660 standby without a reply line in the last `FRESH_READ_MS`, or twice for
  one request; repeats an off whose bytes were written; acts on a datagram
  other than by reading; fights a change made outside Control4.

**Amended 2026-12-03 (V33, V38 to V43, V47; power-timing §10.3 and §10.4,
address-follow §12.3).** First, as step 0: `note`, the `contact_*` helpers and
the other evidence helpers move from `power_seq.lua` to `power_evidence.lua` (a
pure move, `power_spec.lua` unchanged and green). All new hold logic is in
`power_hold.lua` (§4.21) and the pure rule in `readiness.lua` (§4.20);
`power.lua` and `power_seq.lua` take only these lines:

- `power.lua`: `TIMERS` gains `"report"` (so `stop()` disarms it); `new_intent`
  reads `ctx.delays` once (`it.report_ms`, `it.input_ms`) and an `on` intent's
  span becomes `WAKE_WINDOW_MS + BOOT_WINDOW_MS + report_ms + INPUT_AFTER_READY_MS
  + input_ms + INPUT_WINDOW_ON_MS + INPUT_HOLD_MS` (at most about 483 s since V68's windows of 120 s, 604 s before, under
  `store.MAX_INTENT_S`); `set_state` decides the hold **before** it computes
  `tell`: on entering BOOTING it asks `hold_wanted` and arms; `tell == "ON"` is
  skipped while `self.hold` exists; on leaving BOOTING and ON it calls
  `hold_cancel`; `request_off` calls `hold_cancel("off")` at receipt; `state()`
  and `takes_input()` as §4.21. `on_state` itself is unchanged: the release is
  `on_state(obs, obs, { reason = "report_released", proxy = "ON", events = {} })`
  and a cancel from `request_off` is `{ reason = "report_cancelled", events = {}
  }`.
- `power:hint("address", "follow")` (the address module's call after a
  confirmed follow or an undo) resets identity and the contact record
  (`forget()`) and **keeps** `obs`, the intent and its deadline, `resolve`, the
  wake, the report hold, the stage marks and the Wake-on-LAN time base, and sends
  none of power events 1 to 4 and writes no `awol.seen` (V47, AF27); a dealer
  edit, a clear and a click keep v1's UNKNOWN.
- The calls to the address module, each nil-safe while the module is dormant:
  `address:outage(kind)` at the first silent contact of a possible outage (no
  Control4 `OFF` behind it); `silence_confirmed` and Off's failed fresh read run
  through `address:when_settled(fn)`; `address:wake_started()` and
  `wake_ended()` replace `identity:locate()` at the end of the wake window;
  `power:probe_now()` (the read G11 needs); `address:proven()` when a
  Wake-on-LAN burst starts. The four `identity_held` sites are unchanged
  (`held()` is unchanged).
- `power_seq.lua`: `came_up` marks `up` and resets the recorder (§4.20); `check_ready`
  and `ready_now` call `readiness.decide`; `contact_up` marks `pjlink`; `note()`
  feeds `tv_run` from `input_read` results (a code `31` to `34` extends the run,
  anything else resets it), marks `tvapp` at `TVAPP_CONFIRMS`, and **drops a
  result whose `host` is not the bound address and every result read at the
  bound address while `address:verified()` is false**; `silence_confirmed` and
  `forget()` reset `tv_run` and the recorder wherever they clear `first_up` (a
  stale run would make rule (a) true at the next boot's first read);
  `become_ready` marks `ready` (its `announced`, `evs` and `outside` logic is
  unchanged: events are at ready); `apply_on` defers a **landed** record to the
  release when `self.hold` exists (the intent keeps `landed_wait`; `hold_release`
  ends it), while accepted and failed end at once; `apply_steps` passes the
  power-on profile to `inputs:apply`; no call to `identity:locate`.
- `power.REASONS` gains `input_reverted` (cmd `on`, failed, event 5); the landed
  detail of an `ON` that waited names the delay.
- A hold's timer and the release's refresh read are **not** disarmed by
  `end_intent`: the hold belongs to the boot, not to the intent.

**What cancels what** (power-timing §10.3): `report` (the hold) is armed entering
BOOTING when PT3 holds and cancelled by the release, by the observed state
leaving BOOTING and ON, by a Control4 `OFF` received and by `stop()`; the
release's refresh read by its answer and the same causes (a token guards a late
callback); the pre-set wait, the settle, gap and hold-read timers of the input
sequence by `Inputs:cancel` (an `OFF`, an address change to UNKNOWN, silence, the
`ON`'s deadline), a newer `want` and `stop()`; `settle`, `boot`, `poll` as v1.

**Amended 2026-12-03 (V68): the confirming OK** (`power_confirm.lua`, called from the off sequence of
`power_seq.lua` and nowhere else). Only on the `standby` path (`POWER_OFF_PATH`), with `OFF_CONFIRM_OK`
true, and only after `power_off`'s `k01y`: it arms one timer of `OFF_CONFIRM_READ_MS`. At its end, if the
intent is still that off and no newer command (an `ON`) has arrived, it makes **one fresh `input_read`**
(`%1INPT ?`); an `ERR3` answer queues one `power_off_ok` job (route kind `key`, server `k01`, the existing
`key_enter` frame `k01sU004`), written at most once per request, never repeated, never retried, never on
PJLink; any other answer (an input number, `busy`, no answer, an error) ends the step and sends nothing. (`ERR3` means an Android screen is in front, the dialog or the home screen alike: the read narrows the risk of a blind OK and does not remove it, §6.6.)
The OK is part of the off request: no record of its own, no history entry, nothing counted by AC1 or AC10, no
restart of `OFF_WINDOW_MS`; the timer is disarmed by `stop()`, by a newer command and by the state leaving
SHUTTING_DOWN, by a change or a follow of the address, and by the off ending. The OK's own job carries a deadline of
`FRESH_READ_MS`, like the toggle. The off's record says whether the OK was sent (`ok` true in its detail, or `ok_why`,
V68 rule (e)); a refused, absent or `k01n` acknowledgement means no OK (`no_ack`). Why the read first: the same frame on any other Android
screen would press OK there, so it is sent only while the projector says an Android screen is in front (`ERR3`).

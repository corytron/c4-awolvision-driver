# v1 contract: wire contracts and state machines

> Part of the v1 contract; the entry point, the decision index and the file map are in [`v1-design.md`](v1-design.md). Section and decision numbers are the contract's; history is in [`archive/v1-design-history.md`](archive/v1-design-history.md).

## 5. Wire contracts

All projector facts in this section are FW from `08` unless marked.

### 5.1 The PJLink exchange (TCP 4352)

| Step | Action | Deadline | Outcomes |
| --- | --- | --- | --- |
| 1 | connect to the binding's address, port 4352 | `CONNECT_MS` (3 s) | `refused`, `unreachable`, `connect_timeout`, `error` |
| 2 | read the greeting line | `GREETING_MS` (3 s) | `busy` (accepted, no greeting: another client holds the one thread, UNIT; the server has no timeout, with or without a password, `08` R2.1), `greeting_closed`, `overflow` |
| 3 | the greeting decides, inside the same callback: `PJLINK 0 ` writes the line; `PJLINK 1 <8 lower-case hex>` writes `auth_prefix .. line` when a password is set, else closes as `auth_required`; `PJLINK ERRA` closes as `auth_rejected`; anything else closes as `not_pjlink` | — | as listed; nothing written in the last three |
| 4 | read one reply line | `REPLY_MS` (5 s); `KEY_REPLY_MS` (5 s) for `RCNC`, which replies after the key was injected | `replied`; `no_reply` (closed after the write with nothing: the firmware's answer to a line it does not know, UNIT); `reply_timeout`; `auth_rejected` (`PJLINK ERRA` after a wrong digest) |
| 5 | close | — | — |

A server that rests (§6.2) is not contacted: `resting`. An abandoned `busy`
connection is later accepted by the projector, which reads end-of-file and
goes back to `accept()` **without closing it** (`08` R2.1): each costs the
projector a socket. So after `PJLINK_BUSY_LIMIT` (2) busy outcomes in a row
PJLink rests `PJLINK_REST_MS`, doubling to `PJLINK_REST_MAX_MS`.

### 5.2 PJLink lines

Every line the driver can build (V23 lists what it cannot). "Reply (class)"
is the firmware's, fixed per command (`08` R2.2); the codec accepts any.

| Name | Line | Reply (class) | What it proves | Retry after the write |
| --- | --- | --- | --- | --- |
| `POWR_Q` | `%1POWR ?` | `%1POWR=1` (1), always | the PJLink app runs; **never** power | once |
| `INPT_SET` | `%1INPT 31`, `32`, `33`, `34` only | `%1INPT=OK` (1), sent **before** the switch | receipt only | by `inputs`, after a read-back |
| `INPT_Q` | `%1INPT ?` | `%1INPT=31`–`34` (an input), `=0` (another source), `=ERR3` (an Android screen in front) | the input LiveTV shows | once |
| `AVMT_SET` | `%1AVMT 11` (laser off), `%1AVMT 10` (laser on) | `%1AVMT=OK` (1), sent before the action | receipt | by `picture`, after a read-back |
| `AVMT_Q` | `%1AVMT ?` | `%1AVMT=<stored>` (1): the last code set over PJLink; `11` on a never-used unit | the stored value, not the laser | once |
| `AVMT_MUTE` | `%1AVMT 21` (mute), `%1AVMT 20` (unmute) | `%1AVMT=OK` (1), sent before the action | receipt; `AVMT ?` then answers the stored value, not the sound | by `volume` through `avmt`, once after a read-back that disagrees (audio frame only, V52); `31`, `30` and `SVOL` never |
| `RCNC` | `%2RCNC 0` … `8` | `%2RCNC=OK` (2), **ending CR CR**, after the key was injected; `=ERR2` for `9` | receipt (firm) | **never** |
| `NAME_Q`, `INF1_Q`, `INF2_Q`, `INFO_Q`, `CLSS_Q` | `%1NAME ?` … `%1CLSS ?` | text (1): the device name or `AWOL`, `AWOL VISION`, the stored product name (`LTV-3500Pro` on the unit, UNIT), `Tri-Chroma Laser`, `CLASS2` | identity strings | once |
| `SVER_Q` | `%2SVER ?` | `%2SVER=V1.00.1A.20250506.<dlp>.<mcu>` (2) | the firmware | once |
| `POWR_OFF_FULL` | `%1POWR 0` | `%1POWR=OK` (1), then a full Android shutdown | receipt | **never**; only when `POWER_OFF_PATH` = `shutdown` |
| `SRCH` (UDP) | `%2SRCH` + CR, broadcast to 4352 | `%2ACKN=<MAC>`, upper case, no terminator, to port 4352 | who answers, and their wired MAC | — |

The firmware sends `ERR3` only for `INPT ?` and `ERR2` only for `RCNC 9`;
`ERR1`–`ERR4` are still parsed: `ERR3` elsewhere is "not now", `ERR4` is
logged as a projector fault, `ERR1`/`ERR2` end the job failed.

### 5.3 The 4660 link and frames

| Step | Action | Deadline | Outcomes |
| --- | --- | --- | --- |
| open | connect to port 4660 with `nodelay` (no greeting, `08` R3.3); the accept loop sleeps 100 ms after each accept | `CONNECT_MS`; `PROBE_CONNECT_MS` (1.5 s) for a probe | `connected`; as §5.1 step 1 |
| send | one frame in one `Write`; nothing else until its reply or deadline | — | — |
| reply | one line: `k01y` (ack) or `k01n` (nak), CR | `K01_REPLY_MS` (3 s); `KEY_REPLY_MS` for keys | `replied`; `no_reply` (deadline: the link closes itself); `reply_closed` |
| close | after a timeout, an error, an address change, when the projector goes off, at stop | — | — |

v1's frames (each ends in CR; ids as `FP` §3.2):

| Id | Frame | Kind | Reply and order | Confirmed by |
| --- | --- | --- | --- | --- |
| `power_off` | ``k01s`000`` (`k01s`, 0x60, `000`) | toggle | `k01y` **first**, then Android's power key on its own thread (short press: sleep) | two silent contacts (§6.1) |
| `input_hdmi1`, `_hdmi2`, `_hdmi3`, `_av` | `k01sB014`, `k01sB024`, `k01sB034`, `k01sB001` | absolute | `k01y` after the source broadcast, before the switch | PJLink `INPT ?` |
| `key_up`, `_down`, `_left`, `_right`, `_enter` | `k01sU000`–`U004` (Android keys 19–22, 66 ENTER) | key | `k01y` while the key is still in flight | receipt only |
| `key_menu`, `key_back`, `key_settings` | `k01sU006`, `U007` (BACK), `U008` | key | as above | receipt only |
| `vol_up`, `vol_down` | `k01sP201`, `k01sP200` | key (steps) | `k01y` (acknowledgements FW-only until H30) | receipt only; **never** repeated (audio frame only, V52) |
| `mute_key` | `k01sU009` | toggle | `k01y` or `k01n` (FW-only until H31) | receipt only; at most once per request (audio frame only, V52) |

Matching is exact for these rows (`08` R3.1): `k01sU004` followed by LF
matches nothing, so the driver never adds an LF. 4660's ENTER (key 66) is
not PJLink's OK (DPAD_CENTER): the same in most screens, ASSUMED; G1 and G6
compare. **Amended 2026-12-03 (V68):** `key_enter` has a second use, the OK of the off's
confirmation (`power_off_ok`): once per off, only after `power_off`'s `k01y` and an `ERR3` read, because
on the unit (UNIT, H7) it acts on the projector's power-off dialog and would press OK on whatever Android
screen was in front if sent blind; the order `Power_Off`, then OK 1.5 s later on the same link, was
acknowledged both times and ended the countdown at once.

### 5.4 What `08` settled, and what is still pending

| Value | Now | Was | Still pending |
| --- | --- | --- | --- |
| 4660 query frames | none exist | expected seven | — (H1 may confirm a guess gets no reply) |
| 4660 volume set, mute on/off | stubs, no reply: never sent | absolute volume, discrete mute | — |
| 4660 volume steps and the mute key | built, dormant until the audio gate (V52); acknowledgements FW-only | never sent | H30, H31, K19 |
| UDP search cadence and caps | the ladder and caps of address-follow §6.1 and §7.1, enforced in `listener:search(owner)` | the identity check's one search | K16 (a hard dependency of every search), AFC1 |
| 4660 picture presets | no handler: never sent | ten presets | H22 for the SDR command (out of v1) |
| 4660 key 202 | no reply; ASSUMED no effect: never sent | possible discrete standby | G5 (optional) |
| 4660 matching | pure prefix for value rows; exact rows exact | strict | G6 ran 2026-12-03: a merged or split frame is ignored (UNIT); H5 is moot |
| PJLink reply class | per command (§5.2) | echoed | C4 confirms |
| PJLink reply end | CR; `RCNC` CR CR | CR assumed | C2 confirms |
| PJLink auth | MD5, lower-case seed, no timeout in practice | 30 s timeout | H14 (see Q7) |
| PJLink `INPT` with an unknown valid pair | `OK` and HDMI 1 | ERR2 | — |
| `AVMT ?` | last code set over PJLink, kept across reboots; `11` fresh | stored value | — (G4 and H16 ran 2026-12-03: `11` blanks, `10` restores, and the stored code survives an off and a wake, UNIT) |
| UDP search reply | port 4352, no terminator, upper case | unknown | — (C12 and AFC1 ran 2026-12-03: one `%2ACKN` with the wired MAC per search, UNIT) |
| Notifications | `LKUP` at every network-up, `POWR=1` once per process, `INPT` per broadcast, from ephemeral ports | after boot | — (G7 ran 2026-12-03: `%2POWR=1` and `%2LKUP=<MAC>` 25.6 s after each wake, `%2INPT=<n>` at each change, nothing at the off, UNIT) |
| Input notifications after PJLink is switched on in the menu | only after the next reboot | — | — |
| What the ports show in standby | silent: refused for about 5 s, then no ping, ARP or port for 3 minutes (UNIT, H7, 2026-12-03) | — | — |
| Whether the remote's standby and 4660's are the same | yes: the same power-off dialog (PJLink reads `ERR3` while it is up), a 23 s countdown, and an OK ends it at once (UNIT, H7, V68) | — | — |
| Wake-on-LAN from each off | wakes the unit from the remote's off, 4660 `Power_Off` and `%1POWR 0` alike (UNIT, nine wakes: ping at 17.6 to 20.6 s, PJLink at 41.2 to 42.6 s) | — | — |
| SVER's last two fields | — | — | C3 |

### 5.5 Wake-on-LAN

`C4:SendWOL(mac, port)` (API `32_serial_network_device/_22-SendWOL.md`): a
broadcast magic packet, no confirmation, local network only, "does not work
over WiFi". A round sends one packet per port of `WOL_PORTS` (9 and 7: the
card ignores the port, `03` §10.1; a firmware filter might not, ASSUMED).
`WOL_BURST` (3) rounds `WOL_BURST_GAP_MS` (500) apart, then one round every
`WOL_REPEAT_MS` (2000) until a server answers or `WAKE_WINDOW_MS` ends.
Confirmed only by a server answering. The 4660 app re-arms Ethernet
Wake-on-LAN at every boot and connectivity change (`08` R3.4). A packet to a
projector that is on is ignored (UNIT, C7, 2026-12-03: nothing happens). Never two bursts; a new burst
only for a new Control4 `ON` after a failed one.

### 5.6 UDP 4352

In (the listener, `LISTEN_UDP`, no delimiter): `%2LKUP=<MAC>` at every
network-up of the projector, `%2POWR=1` once per process life, `%2INPT=3x`
per input-change broadcast with no de-duplication, each + CR from an
ephemeral port to the remote IP's port 4352; `%2ACKN=<MAC>` with no
terminator, to port 4352, in answer to a search (`08` R2.4). Never
`%2POWR=0`. Each becomes a read, never a state (`EP` rule 12). A resume from
standby may send nothing (no new process, perhaps no network change: H7,
G7), so the probe, not a datagram, ends a wake.

Out: `%2SRCH` + CR by `C4:SendBroadcast(payload, 4352)` on Find Projector,
and at most once per `SRCH_MIN_GAP_MS` (5 min) for the identity check
(V16). The reply comes to the listener's port whatever the source port, so
OS 3.x's ephemeral source port (the argument is 4.0+, API `32/_18`) does not
matter.

**Amended 2026-12-03 (V46, V50).** The searches follow the ladder and the caps of
address-follow §6.1 and §7.1, enforced in `listener:search(owner)`; an `LKUP` or
`ACKN` from another address that carries the MAC in use, or that comes to an
armed device, is a **candidate**; K16 is a hard dependency of every search (if it
fails, the ladder and T2 to T5 are off and discovery rests on the passive
`%2LKUP`).

### 5.7 Idempotency and what counts as confirmed

| Command | Server | Kind | Confirmed by | After its bytes were written |
| --- | --- | --- | --- | --- |
| every query | PJLink | read | the reply | retried once, new connection (queue) |
| `INPT 3x`, 4660 input | both | absolute | `INPT ?` equals it after `INPUT_SETTLE_MS` | re-sent only after a read-back disagrees, ≤ `INPUT_TRIES` in `INPUT_WINDOW_MS` (`inputs`) |
| `AVMT 11`/`10` | PJLink | absolute | `AVMT ?` equals it (stored value) | re-sent once if the read-back disagrees (`picture`) |
| volume step (4660 `P201`, `P200`) | 4660 | key | `k01y` (accepted) | **never** repeated; a run or ramp is bounded (audio frame only, V52) |
| `AVMT 21`/`20` (mute) | PJLink | absolute | `AVMT ?` equals it: the stored value, accepted with `stored`, never landed | re-sent once if the read-back disagrees (`volume`, through `avmt`) |
| 4660 mute key `U009` | 4660 | toggle | `k01y` (accepted) | **never** |
| `RCNC n`; 4660 keys | both | key | `OK`/`k01y` (accepted) | **never** |
| 4660 `power_off` | 4660 | toggle | two silent contacts | **never** (a second press may turn it back on, `EP` P16); a new attempt only for a new Control4 `OFF`, after a fresh answer |
| `POWR 0` | PJLink | one-way | two silent contacts | never (the next Control4 `OFF` may send it again: harmless) |
| Wake-on-LAN | UDP | harmless when on | a server answering | repeated in the bounded burst |
| `%2SRCH` | UDP | read, network-wide | `ACKN` | rate-capped |

Fallback to the other server happens only when nothing was written (§4.7).
For a 4660 frame, a missing ACK never means "not executed": the ACK comes
before the effect, and a lost ACK may follow an executed command (`08`
R3.2).

---

## 6. State machines

### 6.1 Power

Observed states (internal name, Composer word): **UNKNOWN** (Unknown),
**OFF** (Off), **WAKING** (Waking), **BOOTING** (Starting), **ON** (On),
**SHUTTING_DOWN** (Turning Off), **UNREACHABLE** (Not Answering). The desired
state (`on`, `off`, none) and the **intent** (a running Control4 command with
its deadline) are kept apart from it (`EP` rule 2).

Evidence (§4.1): **answer**, **up**, **refused**, **silent**. "Silence
confirmed" means two `silent` contacts at least `CONFIRM_SILENCE_MS` apart
with no answer or up between; if H7 shows that standby refuses instead,
`STANDBY_LOOKS` = `refused` makes two `refused` contacts count the same.
"Ready" means a PJLink `answer` (or, while PJLink is unusable for a reason of
§6.2, a 4660 `answer`) and `BOOT_SETTLE_MS` since the first `up`.

| From | Event | Guard | To | Actions | Control4 is told |
| --- | --- | --- | --- | --- | --- |
| UNKNOWN | start (`pw:start`) | — | UNKNOWN | one `input_read`, one probe; no command | — |
| UNKNOWN | answer or up | — | ON when PJLink answered, with no settle wait; else BOOTING | `identity:check`; the identity strings at the first PJLink answer | proxy `ON` and `INPUT_CHANGED` once; events only if `awol.seen` said otherwise (`EC` L12, L14), and Turned On Outside Control4 only if no `awol.intent` was found at start |
| UNKNOWN | silence confirmed | — | OFF | — | proxy `OFF` once; event as above |
| UNKNOWN | Control4 `ON` or `OFF` | — | UNKNOWN | the intent waits for the first read, its deadline running; then as from the state found | — |
| UNKNOWN, OFF, BOOTING | refused on both servers beyond `BOOT_WINDOW_MS`, with `STANDBY_LOOKS` = `silent` | — | UNREACHABLE | backoff polling | Status, Attention |
| OFF | Control4 `ON` | address, MAC, identity not held, not V31's guard | WAKING | `wol:start`; a read every `POLL_TRANSITION_MS`, PJLink's `INPT ?` and the 4660 probe in turn (V68, item 5); deadline `WAKE_WINDOW_MS` | Status "Waking …" |
| OFF | Control4 `ON` | no MAC, no address, or held; or V31's guard | OFF | outcome refused with the reason | Power On Failed for a fault (`no_mac`, `no_address`, `identity_held`), none for the guard (`startup_guard`); Last Action |
| OFF | answer or up, no intent | — | BOOTING (outside) | `identity:check` | proxy `ON` |
| WAKING | answer or up, from either server (the first wins, V68) | — | BOOTING | `wol:stop`; `identity:check` | proxy `ON` |
| WAKING | `WAKE_WINDOW_MS` ends | — | OFF | `wol:stop`; outcome failed `no_answer`; a boot within `LATE_ADOPT_MS` is adopted: it applies the asked input with no second record | Power On Failed; Last Action with the likely causes (`EP` S2, N3, N7) |
| WAKING | Control4 `OFF` | — | OFF | `wol:stop`; the `ON` superseded; the `OFF`'s record comes later: when a boot within `LATE_ADOPT_MS` is put back off once ready (`silence`, `EC` R8), or at `LATE_ADOPT_MS` (`stayed_off`) | Last Action "On cancelled by Off" |
| BOOTING | ready | — | ON | with an intent: `picture:after_power_on`, then `inputs:apply`; with desired off: the off sequence | event Powered On (and Turned On Outside Control4 without an intent); `INPUT_CHANGED` after the read-back |
| BOOTING | `BOOT_WINDOW_MS` ends with 4660 up and PJLink never answering | — | ON (`ready_4660`) | as ready | as ready |
| BOOTING | silence confirmed | — | OFF | — | proxy `OFF` (turned off again, `EP` R3) |
| ON | Control4 `OFF` | a reply line within `FRESH_READ_MS` (else up to two `input_read`s first), identity not held | SHUTTING_DOWN | the off path (§6.6) | Status "Turning off …" |
| ON | Control4 `OFF` | the off path's server unusable | ON | outcome failed with the reason; no switch to the other path (a different meaning, `EP` rule 9) | Power Off Failed |
| ON | Control4 `OFF` | no reply line after the two reads (PJLink held, switched off, or asking a password) | ON | the Off waits up to `OFF_PJLINK_WAIT_MS`, reading every `OFF_PJLINK_RETRY_MS`, and goes at the first fresh answer (#55, P17); a second `OFF` starts the wait again, a restart drops the Off (#124); past it outcome failed `no_fresh_answer`; the standby toggle is never sent without a fresh answer, and the path is never switched to the shutdown (the coordinator's decision) | Power Off Failed |
| ON | silence confirmed, no intent | — | OFF | `transport:k01_close` | proxy `OFF`; events Powered Off, Turned Off Outside Control4 |
| ON | Control4 `ON` | — | ON | `inputs:apply` when an input came | — |
| SHUTTING_DOWN | the off failed with `written = false` | — | ON | one more attempt allowed (nothing reached the projector) | — |
| SHUTTING_DOWN | the off answered `nak`, `no_reply` or `reply_timeout` | — | SHUTTING_DOWN | watch for silence; **no** second off | — |
| SHUTTING_DOWN | the standby `Power_Off` acknowledged (`k01y`), `OFF_CONFIRM_OK` true (V68) | `OFF_CONFIRM_READ_MS` passed, the intent still that off, no newer command, one fresh `INPT ?` answers `ERR3` | SHUTTING_DOWN | one `k01sU004` on the 4660 link (`power_off_ok`), once per off, never repeated, never retried, never on PJLink; part of the same request: no record of its own, `OFF_WINDOW_MS` not restarted; any other answer sends nothing and the countdown finishes the off | — |
| SHUTTING_DOWN | silence confirmed, `OFF_MIN_HOLD_MS` passed | — | OFF | `transport:k01_close` | proxy `OFF`; event Powered Off; outcome landed |
| SHUTTING_DOWN | `OFF_WINDOW_MS` ends, still answering | — | ON | outcome failed; **no** retry | Power Off Failed: "still answering 60 s after the off; not repeated" |
| SHUTTING_DOWN | Control4 `ON` | — | SHUTTING_DOWN | desired on; at OFF the wake sequence starts (`EC` R7) | Status "Turning off; will wake again" |
| SHUTTING_DOWN | Control4 `OFF` | — | SHUTTING_DOWN | joins the running off: no second record and **nothing written again**, even when the first off's acknowledgement is late (the standby is a toggle) | — |
| SHUTTING_DOWN | refused contacts after a written off, with `STANDBY_LOOKS` = `silent` | — | UNREACHABLE | outcome failed `refusing` | Power Off Failed |
| UNREACHABLE | answer or up | — | ON or BOOTING | `identity:check` | as from OFF |
| UNREACHABLE | silence confirmed | — | OFF | — | proxy `OFF` |
| UNREACHABLE | Control4 `ON` | address, MAC, identity not held, not V31's guard | WAKING | as from OFF: `wol:start`; a read every `POLL_TRANSITION_MS` (PJLink and the probe in turn); deadline `WAKE_WINDOW_MS` (Not Answering is a port that refuses or flaps, not proof that the projector is awake, so the wake is the right thing to try) | Status "Waking …"; a refusal as from OFF when there is no MAC, no address, the identity is held or the guard applies |
| UNREACHABLE | Control4 `OFF` | — | UNREACHABLE | nothing is sent: outcome **failed** `not_answering` ("the projector is not answering") with the likely causes; **not** "already off", because a port that refuses is no evidence of off and telling Control4 the projector is off when it may be showing a picture would break "notify the truth only" (AC7, D1); polling continues and confirmed silence still ends in OFF with the proxy `OFF` | Power Off Failed; Last Action |
| any | identity mismatch | — | (kept) | the queue refuses state-changing jobs | Attention; Needs Attention |
| any | address cleared | — | UNKNOWN | queue cleared with its reason; binding offline | Status "No address" |

An `ON` sequence lands when the projector is ready and, if an input was
asked, the input is confirmed; **Power On Failed** fires when either part
fails. A sequence interrupted by an update resumes at late init with
`DIT_UPDATING` until its deadline (V20); one interrupted by a Director start
is dropped with Last Action (`dropped_at_start`). After an update or a
Director start during WAKING or BOOTING, **Powered On fires when the
projector becomes ready**: `awol.seen` holds `off` for both states (§3.11);
Turned On Outside Control4 joins it only when no `awol.intent` was found at
start (none persisted means no Control4 `ON` was running).

**Polling** (§6.4 values): **amended 2026-12-03 (V68, item 5):** in UNKNOWN, OFF,
WAKING and UNREACHABLE each poll alternates PJLink's `INPT ?` (while PJLink is
usable and not refusing) and the 4660 probe, "up" or an answer from either
ending the state; the rest as written. OFF, one read every
`POLL_OFF_MS`; WAKING, BOOTING, SHUTTING_DOWN, every `POLL_TRANSITION_MS` (in
BOOTING and SHUTTING_DOWN a probe while the link is closed, a PJLink `input_read` once it is open); ON,
one `input_read` every `POLL_ON_MS`, and when PJLink is not usable a 4660
probe instead (the link open and a connect accepted is all 4660 can tell);
UNREACHABLE, from `POLL_BACKOFF_MS` doubling to `POLL_BACKOFF_MAX_MS`; a
hint polls at once (rate-capped).

**Amended 2026-12-03 (V33, V38 to V42, V47; power-timing §10.4).** The rows
below replace "WAKING answer or up", "OFF answer or up, no intent", "UNREACHABLE
answer or up", "BOOTING ready" and "BOOTING `BOOT_WINDOW_MS` ends…" **only where
they name what Control4 is told**; the rest of the table stands. Ready is the
rule of §4.20.

| From | Event | Guard | To | Actions | Control4 is told |
| --- | --- | --- | --- | --- | --- |
| WAKING (or OFF, UNREACHABLE with a Control4 `on` intent) | answer or up | a Control4 `on` intent and `Power On Delay (s)` above 0 (PT3) | BOOTING | marks `up`; `wol:stop`; `identity:check`; the `report` timer armed for the delay | Status "Projector starting; Control4 told it is on at hh:mm:ss"; **no proxy `ON` yet**; Power State `Starting` and `IS_ON` 1 as v1 |
| WAKING, OFF, UNREACHABLE | answer or up | delay 0, no intent, an outside boot, a late adoption, or `told` already `ON` | BOOTING | as v1 | proxy `ON` and `IS_ON` 1 now, as v1 |
| UNKNOWN | answer or up | — | ON (found) when PJLink answered, else BOOTING | as v1; no report timer (PT3) | proxy `ON` at once; Powered On at ready for a BOOTING found |
| BOOTING | the first PJLink reply | — | BOOTING | mark `pjlink` | — |
| BOOTING | `INPT ?` `31` to `34`, `TVAPP_CONFIRMS` times in a row | — | BOOTING, or ON when `TVAPP_EVIDENCE` | mark `tvapp`; with evidence, ready (`evidence`) | as ready |
| BOOTING | `BOOT_SETTLE_MS` since the first contact | a PJLink answer since then | ON (ready, `settle`) | mark `ready` | Powered On (and Turned On Outside Control4); **not** the proxy `ON` while a hold is pending |
| BOOTING | PJLink unusable, 4660 up, `BOOT_SETTLE_MS` since the first up; or `BOOT_WINDOW_MS` ends with 4660 up and PJLink never answering | — | ON (ready, `k01_settle` or `ready_4660`) | mark `ready` | as above |
| BOOTING or ON | the `report` timer ends | a contact within `FRESH_READ_MS` (else one refresh read first); observed BOOTING or ON; the last command not an `OFF` | (same) | mark `told`; `on_state(obs, obs, { reason = "report_released", proxy = "ON" })`; a landed `ON` record waiting for it ends | proxy `ON`, then `INPUT_CHANGED` if one waited |
| BOOTING or ON | the observed state leaves BOOTING and ON; a Control4 `OFF` received; stop | a hold pending | as v1 | `report` and its refresh read cancelled (TR2) | nothing about on |
| ON | ready, an `ON` with an input | — | ON | `picture:after_power_on`, then `inputs:apply("power")` with the profile of §4.10 | — |

An `ON` ends **landed** at the last of ready, the input step and the release;
**accepted** and **failed** (`input_reverted` included) at once. After a
cancelled hold the proxy `OFF` follows v1's dedupe on `told` (V40). A follow
that keeps WAKING or BOOTING keeps the hold, the stage marks and the
Wake-on-LAN time base (V47); a dealer edit, a clear or a click sends the state to
UNKNOWN and cancels a hold.

### 6.2 Server health

| Server | State | Entered by | Left by | Usable |
| --- | --- | --- | --- | --- |
| both | `unknown` | start, address change | any outcome | yes |
| both | `ok` | an `answer` | any failure below | yes |
| PJLink | `busy` | one `busy` | an answer | yes (`busy` once more starts the rest) |
| PJLink | (occupied) | one of the driver's own exchanges has waited `GREETING_SLOW_MS` for its greeting | that exchange's end | no (`pjlink_slow`); the state shown stays as it was |
| PJLink | `resting` | `PJLINK_BUSY_LIMIT` busy in a row; rest `PJLINK_REST_MS`, doubling to `PJLINK_REST_MAX_MS` | the rest's end (then one try) | no |
| PJLink | `off` | refused while 4660 answers, beyond `BOOT_WINDOW_MS` (`EP` S1) | an answer; one try every `PJLINK_OFF_RETRY_MS` | no |
| PJLink | `auth_required` / `auth_rejected` | the greeting asks, no password / `ERRA` | `password_changed()` | no |
| PJLink | `not_pjlink` | a greeting that is not PJLink's | address change | no |
| both | `refused` / `silent` | that outcome | any answer | yes (the power machine decides what it means) |
| 4660 | `mute` | `K01_MUTE_LIMIT` (3) `no_reply` in a row to v1's frames, which always answer, over at least `K01_MUTE_SPAN_MS` (`EP` P12) | an answer; one frame is let through every `K01_MUTE_RETRY_MS`, without which mute could never end | no (except that frame) |

Outcomes that leave health as it is: on PJLink `greeting_closed`,
`no_reply`, `reply_timeout`, `reply_closed`, `overflow`, `error`,
`cancelled`; on 4660 `connected` (it only marks 4660 up), `reply_closed`,
`overflow`, `error`, `cancelled` (a `no_reply` counts toward `mute`); and
`resting` or `unusable`, which were not attempted. Each health state carries
its reason key: `not_contacted`, `answered`, `pjlink_held`, `pjlink_off`,
`pjlink_password_required`, `pjlink_password_rejected`, `not_pjlink`,
`refused`, `unreachable`, `k01_mute`.

**Amended 2026-12-03 (V46, V53).** `tr:pjlink_at` keeps a small per-host table
of busy rests (cleared after `VERIFY_MS`) that never touches the table above.
The `no_reply` of the new 4660 frames (volume steps, the mute key) is counted
apart and does not feed `K01_MUTE_LIMIT` while
`K01_AUDIO_COUNTS_TOWARD_MUTE` is false (ARA4).

**Busy and hung told apart**: PJLink `busy` while 4660 answers is another
client (`EP` T1); PJLink `busy` and 4660 `mute` together, three times over
more than a minute, is a hung Android (`EP` P12): Attention "the projector's
software is not responding".

### 6.3 Command lifecycle

`received` → `refused` (with the reason) | `queued` → `superseded` |
`expired` | `in flight` → `receipt` (a reply) or `failed` (no route, `nak`,
`ERR1`/`ERR2`, a write with no reply) → for absolute commands `confirming`
(the read-back) → `landed` | `failed`; for keys the receipt ends as
`accepted`. Power commands are the sequences of §6.1. Each end produces one
outcome record (§4.15).

### 6.4 Constants and switches (`config.lua`)

| Name | Default | Tuned or settled by |
| --- | --- | --- |
| `CONNECT_MS` | 3000 | K14, C14 |
| `PROBE_CONNECT_MS` | 1500 | HOUSE (`bridge/sweep.lua`: 1.5 s on this LAN) |
| `GREETING_MS` | 3000 | measured 2026-12-03 (B2: an idle unit greets in 0.01 s; B1: 13.0 s and 27.5 s while the stock driver held the thread) |
| `GREETING_SLOW_MS` | 500 | measured 2026-12-03 (as `GREETING_MS`) |
| `REPLY_MS` | 5000 | C14 |
| `KEY_REPLY_MS` | 5000 | G1 (`FP` `ui_busy`) |
| `K01_REPLY_MS` | 3000 | G6 |
| `PJLINK_BUSY_LIMIT`, `PJLINK_REST_MS`, `PJLINK_REST_MAX_MS` | 2, 30000, 300000 | `EP` §7 |
| `PJLINK_OFF_RETRY_MS` | 300000 | `EP` S1 |
| `K01_MUTE_LIMIT`, `K01_MUTE_SPAN_MS`, `K01_MUTE_RETRY_MS` | 3, 60000, 60000 | `EP` P12 |
| `POLL_ON_MS`, `POLL_OFF_MS`, `POLL_TRANSITION_MS` | 30000, 60000, 2000 | `EP` §7; H7 (unchanged by the session, V68) |
| `POLL_BACKOFF_MS`, `POLL_BACKOFF_MAX_MS` | 60000, 300000 | `EP` P12 |
| `CONFIRM_SILENCE_MS` | 5000 | measured 2026-12-03 (H7: refused for about 5 s, then silent; kept) |
| `STANDBY_LOOKS` | `silent` (or `refused`) | measured 2026-12-03 (H7: no ping, ARP or port from about 5 s after the off, for 3 minutes) |
| `FRESH_READ_MS` | 3000 | `EP` §7 |
| `WOL_PORTS` | `{ 9, 7 }` | measured 2026-12-03 (H7: this burst woke the unit from all three offs; a dev build may use the live fake's port, `FP` §7.2) |
| `WOL_BURST`, `WOL_BURST_GAP_MS`, `WOL_REPEAT_MS` | 3, 500, 2000 | `EP` §7 |
| `WAKE_WINDOW_MS`, `BOOT_WINDOW_MS` | 120000, 120000 | measured 2026-12-03 (H7, PTH2: PJLink answered 41.2 to 42.6 s after the wake in nine wakes and a ping 17.6 to 20.6 s; 180000 before the session; DOC said about 90 s to controllable, `01` §3) |
| `BOOT_SETTLE_MS` | 1000 | **measured 2026-12-03, set by V68** (it was 5000: the four earliest-set boots landed at L = 0 s; V41's rule would have kept 5000). Rule and sources: H7, H15 (SPEC: about 10 s unreliable after power-on, `03` §3.5; the read-back covers the rest) and PTH2 by the rule of V41 (counted from the first contact; raised only under outcome (ii)) |
| `LATE_ADOPT_MS` | 300000 | — |
| `INPUT_SETTLE_MS`, `INPUT_TRIES`, `INPUT_WINDOW_MS` | 2000, 3, 30000 | H15, G2; `INPUT_SETTLE_MS` measured 2026-12-03 (the read-back agreed at 2.1 to 2.3 s), the others unchanged |
| `OFF_MIN_HOLD_MS`, `OFF_WINDOW_MS` | 5000, 60000 | measured 2026-12-03 (H7: the unit is off about 6 s after the key with the OK, 23 s without; both kept) |
| `OFF_CONFIRM_OK`, `OFF_CONFIRM_READ_MS` | true, 1000 | H7 and the owner's own idea, measured 2026-12-03 (V68: `Power_Off` then OK ended the dialog's countdown, the ports closed 5.6 s after the key; the OK goes only after one fresh `INPT ?` answers `ERR3`). **The switch is measured; the 1000 is not:** the session pressed the OK 1.5 s after the key, and the driver reads at 1 s after the acknowledgement and presses a moment later (about 1.0 to 1.1 s), a delay nobody tried; composer-checklist step 49 compares the two on the controller |
| `KEY_REPEAT_MS`, `KEY_HOLD_MAX_MS` | 250, 10000 | G1 |
| `HINTS_PER_MIN`, `LISTEN_RETRY_MS`, `SRCH_MIN_GAP_MS` | 10, 3600000, 300000 | K9, C12 (`SRCH_MIN_GAP_MS` keeps v1's meaning: the identity check's own search, on top of `listener:search`'s gap, V46) |
| `IDENTITY_REPORT_MS` | 3000 | C12, H2 (the reply has no delay, `08` R2.4) |
| `STARTUP_REPLAY_MS` | 30000 | K10 (parked) |
| `DEBUG_HOURS` | 8 | house convention |
| `HISTORY_MAX` | 50 | — (the surface's record history, §4.15) (address records are outside it, V37) |
| `POWER_OFF_PATH` | `standby` (or `shutdown`) | measured 2026-12-03 (H7, §6.6, V68: the standby with the confirming OK; `shutdown` stays selectable) |
| `K01_KEEP` | true | measured 2026-12-03 (H21: a kept link stays open 5 minutes idle and an unmatched line on it changes nothing; V6) |
| `CLOSE_FROM_TIMER` | false | K14 |
| `LISTEN_UDP` | true | K9, G7 (V18) and `SHARE_UDP` below (V49) |
| `UNBLANK_ON_POWER_ON` | true | H16 (measured 2026-12-03: the stored blank survives an off), owner Q3 (**answered yes, about 09:25 EST, V68, §13.1a**: a picture left blanked is shown again at a Control4 power-on; his reply 9 of the first list had been a reading) |
| `GUARD_STARTUP_ON` | true | owner Q5 (his answer 4), K10 (V31) (the owner's, V45; K10 may retire it, with him told first) |
| `ROUTES` | §4.5 | V7's checks plus the four audio routes of §4.5 |
| `TVAPP_EVIDENCE`, `TVAPP_CONFIRMS` | false, 2 | PTH2 (V41; measured 2026-12-03: no boot needed the evidence, false kept) |
| `INPUT_AFTER_READY_MS` | 0 | PTH2, measured 2026-12-03 (V68; it was 1000) |
| `INPUT_TRIES_ON`, `INPUT_WINDOW_ON_MS` | 12, 60000 from the first set | PTH2, kept (power-timing §7.4: W = 2.3 s, at most 45 s) |
| `INPUT_RETRY_GAP_MS` | 5000, above the time a switch from the home screen takes | H15, PTH2, kept (T = 2.3 s, at most 4 s) |
| `INPUT_HOLD_MS` | 3000 (0 = off) | PTH2, kept (R = 0: no revert in 15 s after any landing); Q17 does not arise |
| `REPORT_DELAY_MAX_S`, `INPUT_DELAY_MAX_S` | 120, 60 | the XML ranges, frozen at the first install; **PTK1** (its longest N is 90, so a maximum above what passed would be unmeasured) and **PTH2** (the measured boot and landing times: is 60 s of input delay ever too little?) may still change them before it, and the settling PR re-confirms them (V39); **re-confirmed 2026-12-03 (V68)**: PTH2's boots (PJLink at 41 to 43 s, an input landed in 2.3 s) give no reason to change either, PTK1 may still change the first |
| `ADDRESS_ADOPT`, `ADDRESS_FOLLOW` | false, false | K3b, K3d, K3e, K16 (V46) |
| `MEASURED_OS` | `{}`, then `{ "3.4.3" }` after K3b on both probe shapes | K3b (V48) |
| `SHARE_UDP` | false | K8, K9a, AFK1 (V49) |
| `REVERT_MS` | 0 (at most 30000 if K3e shows a revert) | K3e |
| `WRITE_SURVIVES` | true | K3c, K3r |
| `DISCOVER_LADDER_MS`, `DISCOVER_REPEAT_MS` | `{ 5000, 60000, 120000, 300000, 600000 }`, 900000 | address-follow §6.1 |
| `SEARCH_WINDOW_MS` | 5000 | AFC1 |
| `FOLLOW_WAKE_SEARCH_MS` | `{ 30000, 100000 }` | AFH1 |
| `FOLLOW_SEARCH_GAP_MS`, `SEARCHES_PER_HOUR`, `LKUP_ANY_PER_MIN` | 60000, 12, 6 | AF11 |
| `SUBNET_PREFIX`, `ADOPT_MODELS` | 24, `{ "LTV-3500Pro" }` | AF20, AQ1 |
| `VERIFY_MS`, `VERIFY_RETRY_MS`, `VERIFY_PER_HOUR` | 120000, `{ 10000, 30000, 90000 }`, 6 windows | AF11 |
| `CANDIDATES_MAX`, `LISTED_MAX` | 3, 8 | AF11 |
| `ARP_LAG_MS` | 1000 (1.5 times the lag K3b measures; above 4000 means outcome (d): no automatic move) | K3b |
| `CONFIRM_MS`, `CONFIRM_READS_MS`, `WRITE_READBACK_MS` | 10000, `{ 0, 1000, 3000, 6000 }`, 2000 | K3b |
| `REJECT_MS`, `OFFER_MS`, `CANDIDATE_KEEP_MS` | 600000, 600000, 120000 | AF11, AF14 |
| `SETTLE_MAX_MS`, `QUIET_MAX_MS`, `EDIT_SETTLE_MS`, `SYNC_MS` | 30000, 10000, 2000, 30000 | AF2, AF26 |
| `ADDRESS_HISTORY_MAX` | 10 | — |
| `FOLLOW_MAX_PER_HOUR`, `FOLLOW_MAX_PER_DAY` | 3, 6 | AF11 |
| `FORWARD_PER_MIN`, `WHO_WAIT_MS`, `SUB_REFRESH_MS` | 60, 3000, 300000 | K8, AFK1 |
| `HUB_RETRY_MS` | `{ 2000, 10000, 60000 }` | K9b |
| `AUDIO_FRAME` | false (mirrors the XML's `has_audio`; the ledger spec pairs them) | the gate (V51); K13, K19 and H31 have not run and the house receiver owns volume, so false in the first beta (V68) |
| `AUDIO_DISCRETE_MUTE` | true (false if K19 picks toggle only) | K19 |
| `VOL_REPEAT_MS` | 250 (proposed; H30 sets it, never below 200 with the slider) | H30 |
| `VOL_BURST_MS` | 1000 (proposed; above the slider's default 750 ms) | K19 |
| `VOL_HOLD_MAX_MS`, `VOL_HOLD_MAX_STEPS` | 2000, 8 (provisional) | K19 |
| `K01_AUDIO_COUNTS_TOWARD_MUTE` | false | H30, H31 |

**Amended 2026-12-03 (V38 to V46, V51).** Every new row above is a `-- pending`
line of `config.lua` with its check, and `config.lua` stays immutable (a runtime
"off" is module state). An `ON` intent's span is WAKE + BOOT + the report delay +
`INPUT_AFTER_READY_MS` + the input delay + `INPUT_WINDOW_ON_MS` + `INPUT_HOLD_MS`,
at most about 604 s, under `store.MAX_INTENT_S` (3600). There is no `SIGNAL_*`
constant (PT9). `INPUT_TRIES`, `INPUT_WINDOW_MS`, `INPUT_SETTLE_MS`,
`WAKE_WINDOW_MS`, `BOOT_WINDOW_MS`, `POLL_*` and `FRESH_READ_MS` are unchanged;
`LISTEN_UDP`, `HINTS_PER_MIN`, `LISTEN_RETRY_MS`, `STARTUP_REPLAY_MS`,
`POWER_OFF_PATH` (`standby`, H7), `K01_KEEP` and all the deadlines are unchanged
and recorded. The values the hardware session sets, in one pull request:
`ARP_LAG_MS` and `WRITE_READBACK_MS` (K3b), the audio throttle and ramp numbers
(H30, K19), the input and settle constants (PTH2), `POWER_OFF_PATH` (H7) and the
key list (G1). **Done on 2026-12-03 (V68):** the input and settle constants, the wake and boot windows and
`POWER_OFF_PATH`, in the settling pull request (issue #30); **still waiting:** `ARP_LAG_MS` and
`WRITE_READBACK_MS` (K3b), the audio throttle and ramp numbers (H30 in part, K19) and the key list (G1 in part).

**Amended 2026-12-03 (V68).** The rows marked "measured 2026-12-03" above are
the session's; every other `-- pending` line of `config.lua` keeps its check. An `ON` intent's span is now
WAKE + BOOT + the report delay + `INPUT_AFTER_READY_MS` (0) + the input delay + `INPUT_WINDOW_ON_MS` +
`INPUT_HOLD_MS`, at most about 483 s (120 + 120 + 120 + 0 + 60 + 60 + 3), under `store.MAX_INTENT_S`. The two
new rows are the confirming OK's switch and read delay (V68, §4.8); `ROUTES` gains `power_off_ok`.

### 6.5 What Control4 is told, and when

| Message | Sent when | Never |
| --- | --- | --- |
| proxy `ON` | first answer or up after OFF, UNKNOWN or UNREACHABLE (V21; owner Q1), **plus `Power On Delay (s)` when a Control4 `ON` woke the projector (V38)**; at once for a found projector, an outside boot and a late adoption; the first after each runtime start always goes | at the Wake-on-LAN; twice in a row within one runtime start |
| proxy `OFF` | silence confirmed (departure D1); the first after each runtime start always goes | at the off's receipt; twice in a row within one runtime start |
| `INPUT_CHANGED {INPUT = video id}` | a read-back shows an input of §3.4 different from the last sent; once at start; after the `ON` of the same boot (V38, TR4) | on `OK` alone; for Android or "other" |
| `MUTE_CHANGED`, `VOLUME_LEVEL_CHANGED` | `MUTE_CHANGED { output, MUTE }` only after a discrete mute written and read back equal, with `AUDIO_FRAME` true (V52); `VOLUME_LEVEL_CHANGED` never | after the mute key or an outside change |
| `SetBindingStatus(6001)` | `online` after an answer; `offline` when silence is confirmed or the address is cleared | — |
| events | §3.7; 1 to 4 through `why.events`, 5 and 6 through `record.event`, 7 to 10 from the surface | at start unless `awol.seen` differs (`EC` L12); Turned On Outside Control4 at start only without an `awol.intent` found |

### 6.6 The off path: what H7 decides

H7 runs the standby matrix for (a) the remote's power key, (b) 4660
`Power_Off`, (c) PJLink `%1POWR 0`: what the ports show for 3 minutes, then
whether a Wake-on-LAN burst wakes the projector and how long until the ports
answer. H7a looks for a window where the ports answer while the screen is
dark.

| H7 finds | `POWER_OFF_PATH` | `Power Off Method` (V24) | Note |
| --- | --- | --- | --- |
| Wake-on-LAN undoes (b), no dark window | `standby` | shipped only if it undoes (c) too, default `Standby (like the remote)` | fast resume; the toggle guarded by `FRESH_READ_MS` |
| Wake-on-LAN undoes (b), and a dark window exists | `shutdown` if it undoes (c); else `standby` only if H8 shows the key in the window does not light the picture | not shipped | the toggle hazard (`EP` P16) |
| Wake-on-LAN undoes (c) only | `shutdown` | not shipped | AWOL's own pattern (`02`) |
| Wake-on-LAN undoes neither | `standby` (the off works) | not shipped | network power-on is impossible: Power On Failed says so; owner question Q4 (his answer 8: never IR; decided then) |
| (b) is not the same state as (a) | the path whose off Wake-on-LAN undoes; the remote's own off is reported as it is | — | `08` R1.4 assumed them equal |

The choice is a `config.lua` value set before the first install; it is not a
release-1 frame item (it changes no XML) unless the property ships.

**Settled 2026-12-03 (H7, V68).** The matrix ran for all three offs. (a) The remote's power key, (b) 4660
`Power_Off` and (c) `%1POWR 0` each end silent on the network (about 5 s of refused ports, then no ping, ARP
or port for 3 minutes), and Wake-on-LAN woke the unit from each (nine wakes). No dark-but-awake window was
seen: while a power-off dialog is up PJLink answers `ERR3` and the dialog is on the screen. So the first row
of the table applies and `POWER_OFF_PATH` is `standby`. (b) is the remote's own off: it raises the same
power-off dialog, which counts down and turns the unit off 23 s after the key. **The driver confirms the dialog
with one OK** (V68), after which the unit is off about 6 s after the key (ports closed 5.6 s after it in the
test). (c) is an immediate off with no dialog (ports closed 0.3 s after the reply); it stays selectable
(`POWER_OFF_PATH` = `shutdown`) but is not the default: after the first such boot the picture came up
squashed with Zoom Auto (the signal still read 3840 by 2160; re-selecting Auto fixed it), a second one was
normal. The condition for the `Power Off Method` property is met (it undoes both), and V68 does not add it
(V24). The same OK, sent while no dialog is up, would press OK on whatever Android screen is in front: so it
is sent only after a fresh read answers `ERR3`. **That read narrows the risk and does not remove it:** `ERR3`
says an Android screen is in front, and the session saw the same `ERR3` on the dialog and on the Android home
screen, so an `ERR3` does not prove the dialog is up. The residual case is a Control4 Off sent while someone
has the Android home screen in front, where the OK lands on whatever the home screen has selected; it is
accepted (an Off from the home screen is rare, the key is sent once, and nothing else is sent), and
composer-checklist step 49 says what to look at.

---

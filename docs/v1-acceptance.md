# v1 contract: purpose and acceptance criteria

> Part of the v1 contract; the entry point, the decision index and the file map are in [`v1-design.md`](v1-design.md). Section and decision numbers are the contract's; history is in [`archive/v1-design-history.md`](archive/v1-design-history.md).

## 1. Purpose, acceptance criteria, non-goals

### 1.1 Purpose

AWOL's own driver drops commands: a press often lands only on the second try,
power included, with no pattern (owner, `CLAUDE.md`). The cause is on the
wire: Director holds a socket to a PJLink server that serves one line per
connection on one thread with no timeout, so a press goes into a dead socket
or waits behind a held thread (`00`, `02` "Why commands are dropped", `04`
§2.1; UNIT for the 30 s holds). v1 is a driver whose **every command lands
the first time, every time, and which knows whether it did**, for every
configuration the projector allows, with the house (projector behind a Denon
receiver's main output, one HDMI input, the receiver owning audio and
switching, OS 3.4.3) as the configuration it is tested in.

### 1.2 What "lands" means

Every Control4 command ends in exactly one **outcome**, kept as one outcome
record (§4.15): in the surface's history, in one log line, and in Last
Action.

| Outcome | Meaning | Event |
| --- | --- | --- |
| **landed** | a read of the projector shows the effect, within the command's window | Powered On / Powered Off / Input Changed as they apply |
| **accepted** | the projector acknowledged it, and either no read exists that could show the effect (a key) or the read that would show it could not be made (an input or a blank while PJLink cannot be read); the text says which | none |
| **failed** | the window ended without the read showing the effect, or nothing could be sent; the text names what was seen and the likely cause | Power On Failed, Power Off Failed or Command Failed |
| **refused** | not sent, with the reason. A **fault** (no MAC, no address, the identity held, another device or AWOL line at the address) fires the command's failure event; a **rule** (V31's guard, an input the projector lacks, a key while the projector is off or starting, a key while another is in flight, a command the projector does not support, a parameter outside its LIST) fires none | as said |
| **superseded** | a later Control4 command replaced it before it was sent (the last command wins) | none |

What counts as the read for each command is §5.7's table. A receipt (`OK`,
`k01y`, a clean close) is never reported as landed (`EP` rule 3).

**Which commands make a record.** Every programming command of §3.10, every
Composer action of §3.6 and every proxy command that acts or is refused
(§4.16) makes exactly one. A command folded into a running one of the same
kind shares its record (`EC` R1): `ON` and `SET_INPUT` in either order, each
possibly twice, while the projector is off or turning off, make one `on`
record naming the input; `SET_INPUT` while on makes one `input` record; a
second `OFF` while turning off joins the running one and writes nothing
again. A held key (`START_x` … `STOP_x`) makes one `key` record when the hold
ends, with the number of presses; a plain press makes one. **Informational**
proxy commands make none: `GET_DEFAULT_INPUT`, `DISCONNECT_OUTPUT`, a `STOP_`
of a key with nothing held, and `PASSTHROUGH` itself (ASSUMED, §4.16; the command it carries is
counted). Changes seen outside Control4 make records with `from = "outside"`
(§4.8); they are not command outcomes and AC1 does not count them.
**Amended 2026-12-03 (V37):** a run of same-direction volume steps, each within
`VOL_BURST_MS` of the last, shares one record, written when the run ends and
carrying its step count ("Volume: 7 steps up accepted"); a bounded volume ramp
(`START_VOL_*`) is one record the same way (ARA1). What an automatic address
act does (an adoption, a follow, an undo, a dealer's edit that forgets an
adopted MAC) is an **address record**: it goes to Last Action and to a ring of
its own, is not a command outcome, fires no event and counts neither in AC1's
tally nor in the 50-record history (§4.15). A click on the action **Use This
Address** is an action and makes its one record like every action.

**Windows** (the latest an outcome may come; specs use these):

| Command | Window |
| --- | --- |
| `ON`, with or without an input | `WAKE_WINDOW_MS` + `BOOT_WINDOW_MS` + the Power On Delay + `INPUT_AFTER_READY_MS` + the Input Switch Delay + `INPUT_WINDOW_ON_MS` + `INPUT_HOLD_MS` from receipt, the two delays being the values read at receipt (at most about 483 s with the settled windows of 120 s and the maxima, 604 s before the session measured them, under `store.MAX_INTENT_S`; V38, V42, V68). **Amended 2026-12-03:** an `ON` that waited for the report ends at the release, a failed or an accepted one at once |
| `OFF` | `OFF_WINDOW_MS` after the off is written (the confirming OK of V68 is part of it and does not restart it); an `OFF` received while waking ends when the late boot is put back off, or `LATE_ADOPT_MS` after receipt (`stayed_off`) |
| `SET_INPUT` while on | `INPUT_WINDOW_MS` |
| Picture Blank | its exchanges (a read for Toggle, the set, its read-back, one re-send and its read-back), each at most `CONNECT_MS` + `GREETING_MS` + `REPLY_MS`, plus its wait in the queue |
| a key | `CONNECT_MS` + `GREETING_MS` + `KEY_REPLY_MS`, plus its wait in the queue |
| a volume step or run (audio frame only) | the step's exchange; a run ends `VOL_BURST_MS` after its last step; a ramp at `VOL_HOLD_MAX_MS`, `VOL_HOLD_MAX_STEPS`, a stop, an `OFF` or a failure |
| mute (audio frame only) | as Picture Blank: its exchanges (the set, its read-back, one re-send and its read-back), plus its wait for the AVMT lane |
| a held key | `KEY_HOLD_MAX_MS` after the hold began, plus one key's window |
| a refusal | the next 1 ms timer |
| Test Connection | its exchanges |
| Find Projector | 5 s after the search |
| Use This Address | its three reads, the write and its read-back (§4.22) |

### 1.3 Acceptance criteria

Each is a test (§11) or a hardware record (§11.5).

| # | Criterion | How it is tested |
| --- | --- | --- |
| AC1 | One Control4 command, one outcome record, within its window (§1.2); never silence. | Specs over every command of §3.10, every action of §3.6 and every acting proxy command of §4.16, reading the surface's history (§4.15) before and after: exactly one new record each, sequence numbers without a gap. **Amended (V37):** one record per command, or per volume run (ARA1); address records are not commands and stay outside the tally and outside the 50-record history; the sequence numbers of command records still have no gap. |
| AC2 | **The owner's complaint, as cases.** From standby, after an idle gap of 0 s, 31 s, 5 min and 1 h (fake time), one `ON` with one `SET_INPUT` lands on the first press: the projector boots and the input is confirmed by read-back. The same for one `OFF` from on, one `SET_INPUT` while on, one key while on. | `complaint_spec.lua` against the Lua fake (`FP` §7.5), profile `ltv3500pro`; the fake's log counts exactly one wake sequence, one standby, one input line, one key. **Amended (V37):** the case also runs with `Power On Delay (s)` at 15 s (PTA1). |
| AC3 | **The held thread.** With `FP` fault `holder` (30 s holds, back to back, as the unit showed): once the driver's own PJLink exchange has waited `GREETING_SLOW_MS` for its greeting, the first queued input or key (but Home) starts on 4660 at once, beside it, never tries PJLink, and ends accepted (an input says it could not be confirmed: every read-back needs PJLink, `08` R1.1); a PJLink-only command (laser blank, Home) and the driver's reads wait and end with "PJLink held by another system" within their window. The driver abandons a PJLink connection only on a `busy` outcome, one per such outcome, never more than `PJLINK_BUSY_LIMIT` in a row before a rest; a try the holder happens to let through is served normally and counts as an answer. | Spec with the fault on; the fake log shows every driver connection on 4352 either carrying its line or ending in a `busy` outcome, never two of the driver's own connections to 4352 at once, and no third abandoned one without a rest between. |
| AC4 | **Never twice.** A key and the 4660 standby are injected at most once per Control4 request, even when the reply is late (`reply_delay` 8 s) or lost (`lose_reply`). | Fake log counts. |
| AC5 | **4660 never merges two commands.** | Fake log: no `unmatched` chunk from the driver in any spec. |
| AC6 | **Nothing commands the projector unbidden**: zero state-changing lines from the driver at add, start-up, Director restart, update, address change, identity change and delete; at most the bounded resume of an `ON` interrupted by an update (V20). | Specs per lifecycle path, asserting the fake's executed actions are empty. **Amended (V37):** an adoption or a follow writes the **Network page's address**, never a line to the projector; every read it sends is one the house rule allows (AFA4); adoption and follow write no projector line, and the dealer's `Use This Address` click writes none either. |
| AC7 | **Notify the truth only**: every `ON`, `OFF` and `INPUT_CHANGED` sent to the proxy follows a read that shows it; v1 sends no `MUTE_CHANGED` or `VOLUME_LEVEL_CHANGED` (no channel reads them back, `08` R1.5). | Spec helper that pairs each notification with the evidence record before it. **Amended (V37):** a proxy `ON` that waited for the delay pairs with evidence at least the delay earlier **and** a contact within `FRESH_READ_MS` before it (PTA2); `MUTE_CHANGED` follows only a discrete mute that was written and read back equal (ARA2); `VOLUME_LEVEL_CHANGED` is never sent. |
| AC8 | **Survives restart and update**: after `DIT_UPDATING` in the middle of a wake, the `ON` resumes until its deadline; after `DIT_STARTUP`, nothing is sent and the proxy is told what a read shows. | Specs. |
| AC9 | **On the house**: in the cutover sitting (§9.2, step C4) three cycles of a source pick and Room Off, with random gaps, need no second press, and Last Action shows each landed; after each cycle WS pastes the device's `Power-On Timing`, Last Action and Power State rows into the issue, which is free evidence from the real receiver chain for PTH2's rule (V41). | Hardware record in the issue, the three timing rows included. |
| AC10 | **Afterwards**: the driver counts, in Last Action history and the log, every outcome other than landed or accepted. A long-horizon soak is not a release gate (`CLAUDE.md` "No long test waits"); `docs/status.md` reports the count after the first weeks. | Status note. |

**Criteria added 2026-12-03** (V37). PTA1 to PTA7 are `power-timing-design.md`
§10.6, AFA1 to AFA6 are `address-follow-design.md` §12.1, adopted as written;
ARA1 to ARA4 are defined here. The audio criteria run with `AUDIO_FRAME` true;
with it false the refusals of §4.16 still pass.

| # | Criterion | How it is tested |
| --- | --- | --- |
| PTA1 | **The delay.** With `Power On Delay (s)` N and a Control4 `ON` that wakes the projector, the proxy `ON` follows the first contact by at least N s, and never when silence is confirmed, a Control4 `OFF`, a stop or a state change out of BOOTING and ON comes first. Power State, `POWER_STATE`, `IS_ON`, Powered On, Turned On Outside Control4, Current Input and Status's state words are identical to N = 0 at every step. With N = 0, no Control4 `ON`, a found projector, an outside boot or a late adoption the proxy `ON` is v1's. | Specs with the Lua fake, N in {0, 5, 120} and each cancelling cause; a refresh during a hold changes no row. |
| PTA2 | **Truth only, as amended.** Every proxy `ON` sent after a hold pairs with evidence at least N s earlier, a contact within `FRESH_READ_MS` before it and no confirmed silence between; every other `ON` pairs with its own evidence, as AC7; the `ON` precedes any `INPUT_CHANGED` of the boot; a cancelled hold sends no `ON` and drops a held `INPUT_CHANGED`; Powered Off never fires for a boot whose Powered On did not. | The AC7 helper, extended; power cases for PJLink busy, off and password-protected, and a slow read. |
| PTA3 | **Readiness.** With the defaults ready is v1's: a PJLink answer and 5 s since the first contact, found at once, and 4660's rule while PJLink is unusable (`ready_4660` included). With `TVAPP_EVIDENCE` on, `31` to `34` twice ends BOOTING at the second read, never before a PJLink answer, and `ERR3` or `0` resets the run. The recorder and the run are cleared wherever `first_up` is. | `readiness_spec.lua` (pure) and `power_spec.lua`. |
| PTA4 | **The input after a boot.** With a late TV app and lost sets the `ON` lands within the window by repeats; no set precedes the step's start + margin + `Input Switch Delay (s)`; none is sent when the fresh read already shows the input; a set follows a disagreeing read (rechecked after the wait); a repeat follows a disagreeing read and at least the gap after the previous set; the hold read never sends; a reverted hold read ends the `ON` failed `input_reverted`; failed and accepted end at once. | `inputs_spec.lua`, `power_spec.lua`, `complaint_spec.lua` with the fake's `timing.<kind>.picture_s` late and `input.from_android` = `ignored`. |
| PTA5 | **The PJLink thread.** In a boot never two of the driver's own exchanges at once; none before something answered; at most one `INPT ?` per `POLL_TRANSITION_MS` before ready (the four identity reads and the unblank pair aside); after ready only `POLL_ON_MS` polls; at most one refresh read at a release; no `IRES` line in the fake's log. | Fake log counts. |
| PTA6 | **The row and the frame.** `Power-On Timing` names every stage reached with its time from the Wake-on-LAN (or the first contact) and reads the none text after every late init; the ledger holds the new writable properties with types, ranges and defaults. | `texts_spec.lua`, `surface_spec.lua`, `awol_ltv3500_driver_spec.lua`, `ledger_spec.lua`. |
| PTA7 | **One writer of the input.** While a Control4 `ON` runs and its input step has not finished a `SET_INPUT` folds into it (one record) and starts no sequence; afterwards it is a lone one with V11's profile. | `proxy_spec.lua`, `power_spec.lua`. |
| AFA1 | A device with no address and one eligible projector on the segment, the only device of this driver in the project, ends addressed and identified with no click and no write while an address is present or pending. | `lifecycle_spec.lua`, `address_spec.lua` (fake runtime switches). |
| AFA2 | After the fake's `address` event a device ends at the new address with no click: within `CONFIRM_MS` + `SETTLE_MAX_MS` (40 s of fake time) of the fake's `%2LKUP`, and within that plus `SEARCH_WINDOW_MS` without one; every command lands (the wake included). | `complaint_spec.lua`, `projector_e2e.lua`. |
| AFA3 | An address changed by hand is never overwritten: in every case of FW4 to FW6 and CT10 to CT13 the address on the page after the sequence is the dealer's, **including an edit that raised no callback**. | `address_spec.lua`, `lifecycle_spec.lua`. |
| AFA4 | No state-changing line of any kind and no PJLink digest goes to an address whose identity is not checked and confirmed; a read at a candidate is one of `CLSS ?`, `SVER ?`, `INF2 ?` with no digest. | The fake's log shows nothing else. |
| AFA5 | A command that arrives between the move and the follow lands (FW29): no Power On Failed or Power Off Failed, no `identity_held` refusal, no state-changing line before the confirmation. | `complaint_spec.lua`, `power_spec.lua`. |
| AFA6 | A follow raises no Attention item, no Needs Attention event and none of power events 1 to 4, and writes no `awol.seen` (AF27). | `power_spec.lua`, `complaint_spec.lua`. |
| ARA1 | **One record per volume run or mute; ramps end by their bounds.** A run of same-direction steps within `VOL_BURST_MS` makes one record with its count; a `START_VOL_*` ramp ends at the first of `VOL_HOLD_MAX_MS`, `VOL_HOLD_MAX_STEPS`, a `STOP_VOL_*`, an `OFF` or a failure; a step is never repeated after a lost reply. | `volume_spec.lua`, `lifecycle_spec.lua`, with the fake's `lose_reply` and `reply_delay`. |
| ARA2 | **`MUTE_CHANGED` only after a discrete mute written and read back equal**, never after the toggle key or a change made outside Control4; `VOLUME_LEVEL_CHANGED` never. | The AC7 helper; `proxy_spec.lua`, `volume_spec.lua`. |
| ARA3 | **Mute and blank never interleave** (one AVMT sequence at a time, no queue-key coalescing between them), and a Toggle of the laser from an unknown stored state refuses `blank_unknown`. | `avmt_spec.lua`, `picture_spec.lua`: a mute inside a blank's set-to-read-back window and a blank inside a mute's, each ending with both records right. |
| ARA4 | **The new 4660 frames' `no_reply` never marks the server mute** (`K01_AUDIO_COUNTS_TOWARD_MUTE` false until H30 and H31 record every acknowledgement). | `transport_spec.lua`. |

### 1.4 Non-goals (v1)

- No HDMI-CEC reliance; no internet; no cloud endpoint, update check or
  lookup (`CLAUDE.md`).
- No Android apps, mini-app inputs (`RF_MINI_APP`) or app launch (`AV` A43);
  the Android home is reachable only as the Home key.
- No IR (owner, 2026-12-03: the goal is never to use IR; the only emitter near
  the projector is on a satellite EA3 controller; if H7 shows network power-on
  impossible it is decided then, `AV` A42; a connection can be added later
  with no reboot).
- No other AWOL line: an Aetherion or Valerion at the address is refused
  (`EP` A4, Q6); other LTV models that share the firmware (LTV-2500,
  LTV-3000 Pro) are driven the same way, not claimed as tested.
- **Amended 2026-12-03 (V46):** the address is found and followed under
  `address-follow-design.md`. Still out: no scan or unicast sweep, no adoption
  among several candidates or several devices, no overlay address, no
  automatic address write on controller software that was not measured (AF22,
  AF24, AF1); no IRES read in the driver (PT9); no re-select on a missing
  signal (PT10); no hold on the driver's own truth rows (PT1).
- No room driving: the driver never selects sources or turns rooms off (`AV`
  A18; `EC` R11).
- None of 4660's settings commands: locks, restore defaults, language, clock,
  setup wizard (`EP` §7). No `POWR 1` ever.
- **Amended 2026-12-03 (V51, V52):** volume steps and mute are built dormant
  and declared only if the audio gate passes. Never a volume level and never a
  read-back of volume or mute: no channel reads either back, absolute volume
  and discrete mute over 4660 are empty stubs, PJLink `SVOL` never replies, and
  PJLink's audio mute shares one stored value with the laser blank (`08` R1.2,
  R1.5, R2.2, R2.3).
- No picture presets in v1: the 4660 preset rows have no handler, and the
  one working picture-mode command answers `k01n` even when it works (`08`
  R1.2). No laser-level control either (the 4660 "power light" row is
  unexplored, `08` "Still unknown").
- No PJLink SHA-256 authentication: the firmware has MD5 only (`EP` S3, FW).
- No lamp hours or error status: the projector reports neither (`00`).
- **Amended 2026-12-03 (V49):** the hub that shares the UDP 4352 listener
  between the devices of this driver is built dormant (`SHARE_UDP` false) and
  ships on only after K8, K9a and AFK1 pass; until then the second device polls.
- No PJLink compliance claim, no logo, no certification claim (`AV` A90).

---

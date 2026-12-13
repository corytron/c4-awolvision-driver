# v1 contract: testing (11.1 to 11.4)

> Part of the v1 contract; the entry point, the decision index and the file map are in [`v1-design.md`](v1-design.md). Section and decision numbers are the contract's; history is in [`archive/v1-design-history.md`](archive/v1-design-history.md).

## 11. Testing

### 11.1 What the fake runtime gains

The fake projector's hook (`FP` §7.5, agent F5, `fake.set_net_transport`)
already covers `C4:SendWOL` (API `32/_22`), `C4:SendBroadcast` (`32/_18`),
UDP `C4:CreateServer`, `C4:DestroyServer` and the delivery of
`OnServerDataIn` (`33/_2`, `_3`, `_5`). This driver chooses route C, so the
hook must also carry **the `C4:CreateTCPClient()` object** (API
`14_lua_tcp_client/`): `Connect`, `OnConnect`, `OnError` (code 111 for a
refused port, HOUSE), `OnDisconnect`, `OnRead`, `ReadUntil` with a string and
with a function, `ReadUpTo`, `Write` (one call, one write), `Option`, `Close`
(cancelling a pending connect raises `OnError`, `_2-Close.md`). The
coordinator adds these with F5's hook, together with record-and-answer fakes
for:

| Call | SDK file | Fake |
| --- | --- | --- |
| `C4:GetDeviceMAC(binding)` | `32_serial_network_device/_7-GetDeviceMAC.md` | answers a spec-set MAC per binding, or nil |
| `C4:GetBindingAddress(binding)` | `_2-GetBindingAddress.md` | the spec's address; nil before late init |
| `C4:SetBindingStatus(binding, status)` | `_17-SetBindingStatus.md` | recorded |
| `C4:SetBindingAddress(binding, ip)` | `_16-SetBindingAddress.md` | recorded (unused in v1) |
| `C4:GetControllerNetworkAddress()` | `_5-GetControllerNetworkAddress.md` | `10.0.2.10` |
| `C4:Hash(digest, data, options)`, `C4:GetSupportedDigests()` | `6_encryption/_9-Hash.md`, `_8-GetSupportedDigests.md` | MD5 through `common/md5.lua`; a switch removes MD5 from the list |

`FireEventByID`, `AddVariable`, `SetVariable`, `UpdateProperty`, the
persistence calls, `SendToProxy`, timers and `GetBoundProviderDevice` exist
already.

Facts of the tooling the specs rely on: the fake runtime does not fake
`os.time` or `os.date` (the end-to-end harness does), so every module takes
seconds from `ctx.epoch` and the driver calls `os.time` nowhere else; the
network hook delivers socket and datagram callbacks asynchronously, on the
next `c4.advance`, timers first; error codes other than 111 are the fake's
assumption until K14 records the controller's. The end-to-end specs' `holder`
set-ups use holds of three poll intervals back to back and assert PJLink's
resting state before the command under test.

**Amended 2026-12-03 (V63; address-follow §12.7, power-timing §10.8,
av-compliance §5.5).** `tests/helpers/fake_c4.lua` goes **first** in its
writer's order, because the address specs cannot run without it; address-side
agents write against the API below and report which cases they could not run
until it lands.

| Fake | Addition |
| --- | --- |
| Lua runtime (`fake_c4.lua`) | switches on the binding behaviour: `c4.binding_write` = `sticks`, `memory_only` (reverts at `fake.restart`), `ignored` or `late(ms)`; `c4.binding_write_callback` (own writes raise `OnNetworkBindingChanged` never, once, late or false-then-true); `c4.binding_edit_callback` (a dealer's edit: none, one, false-then-true); `c4.binding_write_unaddressed`; `c4.binding_clear_empty`; `c4.composer_revert` (a stale copy puts the old value back after a delay). **ARP by address, not by binding**: `fake.arp(address, mac)`, an entry created by a connect to that address and expiring, `GetDeviceMAC(binding)` answering the binding's current address (nil without an entry), with `c4.arp_mode` = `tracks`, `lags(ms)`, **`stale`** or `device_keyed`. **A controller-wide UDP-server table** that works with no transport attached, with a `reuse` switch for K9a. **`fake.run(ms)`** advancing time and pumping `SendToDevice` together; an asynchronous-delivery mode (`fake.delay(ms)`) for `SendToDevice` and `OnNetworkBindingChanged`; a message-loss mode; a mode that drops empty parameters as Director does. `GetDevices` and `GetDevicesByC4iName` with the protocol-keyed `proxies` shape for own and sibling devices, a nil/empty/failed switch, and `c4.os_version` for `GetVersionInfo` |
| Lua fake projector (`fake_projector.lua`) | the `address` event sends the network-up notifications from the **new** address (`%2LKUP`, and `%2POWR=1` only the first time) after `down_s`, with switches `udp.lkup_on_address_change` (default true, ASSUMED until AFH1) and `udp.srch_filtered`; a **network of several projectors** keyed by host with one transport (`fake_projector.network({ pj1, pj2 })`); a **dual-homed** projector (one MAC, two hosts, a per-host ARP MAC); profile `other_brand` (a standard Class 2 projector: `CLSS ?` = `2`, an `ACKN` after a seeded random 0 to 10 s, `udp.srch_delay_ms` a range) and an `imitator`; `pj:inject_datagram(from_host, data)` for forged `LKUP` and `ACKN`; hosts not routed stay silent. Power timing: `input.boot_stale_source` (default off, ASSUMED; PTH2 decides); a late TV app is a `timing.<kind>.picture_s` override and lost sets are `input.from_android` = `ignored` (both exist). Audio: `mute.shared`, `avmt10.unmutes`, `volume.reachable_while_muted`, `k01.ack_volume`, each a profile switch whose default a hardware check sets |
| Python fake (`tools/fakepj/`) | the same switches, events and profiles with exactly the same names; `POST /event address` takes `{ host, down_s, notify }`; a second projector in one session; dual-homed; `other_brand`; the search filter; forged datagrams through the control interface; AFC1 in `conformance.py` (a broadcast `%2SRCH`, 12 s of replies) |
| Shared scenarios (`tests/fixtures/projector_scenarios.json`) | `address-change-lkup`, `address-change-silent-old`, `search-two-units`, `search-filtered`, `other-brand-search`, `forged-lkup`, `dual-homed`, `flapping`, `stale-arp`; a boot with a late `picture_s` and sets lost, then landed; `default_source` = home (ERR3 for good, settle); `default_source` = another input; `boot_stale_source` with evidence on (the loop recovers); a `foreground` event within 3 s of a landing (the hold read sees it); a hold read agreeing; the audio scenarios (a mute and a blank interleaved, the key and `AVMT` as one state or two). The Lua and Python twins must agree on each; after both finish the coordinator reruns the scenario specs and sends one fix brief |

`fake-projector-design.md` is amended with them and retires G9.

### 11.2 The fake projector

Specs use `tests/helpers/fake_projector.lua` (`FP` §7.5) attached to the fake
runtime, with the profiles of `FP` §1.8 as `08` corrected them: `ltv3500pro`
for nearly everything; `fixed` to show the driver is not tied to one
connection model; `other_model` and `other_line` for `EP` A4. Faults (`FP`
§5) drive the hard cases: `holder`, `wedged`, `greeting_delay`,
`reply_delay`, `lose_reply`, `reset_mid_reply`, `boot_silent`, `boot_hang`,
`slow_boot`, `hung`, `refuse`, `blackhole`, `ui_busy`, `k01_close`,
`udp_drop`, `wol_ignore`; events `firmware_update`, `factory_reset`,
`connectivity_change`, `replace_unit`, `address`, `mains_off`. End to end,
`tests/e2e/projector_e2e.lua` runs the driver's own flows against the Python
fake through `tests/helpers/real_net.lua` (`FP` §7.6). No other fake is
written.

**Amended 2026-12-03 (V63):** the profiles and switches of §11.1's table are added to the profile list above (`other_brand`, `imitator`, dual-homed and multi-projector networks; `input.boot_stale_source`, `udp.lkup_on_address_change`, `udp.srch_filtered`, `mute.shared`, `avmt10.unmutes`, `volume.reachable_while_muted`, `k01.ack_volume`), in both twins; an unknown behaviour is a switch with a default that a hardware check sets, never a hard-coded guess.

### 11.3 Specs, per module

| Spec | Cases that matter |
| --- | --- |
| `common_tcp_tx_spec.lua` | every outcome of §4.1 with a stub client; the line ends (CR, LF, CR LF, CR CR); empty lines skipped; overflow; `on_line` writes inside the callback; deadlines close the client, and a pending connect is kept and closed again at its later callback or backstop (#110); `done` once, from a timer; `invalidate()` silences late callbacks; the link: one send at a time, closes itself after a timeout and on unsolicited bytes |
| `common_md5_spec.lua` | RFC 1321's vectors; the PJLink specification's vector (`03` §3.3.1, `JBMIAProjectorLink`, `498e4a67`); the placeholder password |
| `pjlink_spec.lua` | every line of §5.2 byte for byte; V23's refusals (`POWR 1`, `POWR 10`, `SVOL`, `INPT 35`, a line without `%`); every reply form of `08` R2.2 with its class; `PJLINK 0 ` with the space; `PJLINK 1` with a lower-case seed; `ERRA`; leading NULs; datagrams with and without CR, upper-case MACs, two items in one datagram |
| `k01_spec.lua` | the v1 frames byte for byte (``k01s`000`` with 0x60); no query rows; never-send ids refused; `k01y`/`k01n` |
| `transport_spec.lua` | greeting → line in one callback; `busy` and the rest doubling; auth required, rejected, cleared by `password_changed`; `not_pjlink`; `no_reply`; the 4660 link opened by a probe and kept; reopened after a timeout; closed on `k01_close`; health states of §6.2 |
| `queue_spec.lua` | one in flight per server and across both, and AC3's exception (`pjlink_slow`: a user input or key on 4660 beside the stuck read, PJLink-only and poll jobs waiting); priorities; coalescing and `superseded`; one key in flight; fallback only when `written = false` (`holder` fault: input via 4660; a key on PJLink that timed out after the write never goes to 4660); query retried once; deadlines; held identity refuses; unsupported marking and its reset on a new `sver` |
| `power_spec.lua` | every row of §6.1; the owner's complaint (AC2) at each idle gap; `ON` before and after `SET_INPUT`, each twice (`EC` R1); `ON`/`OFF` seconds apart (R8); `OFF` while waking; `ON` while turning off; a failed wake and a late boot within `LATE_ADOPT_MS`; both off paths; **the toggle hazard**: `lose_reply` and `reply_delay` on `power_off` never produce a second one, and `OFF_WINDOW_MS` ends in Power Off Failed; no standby without a fresh answer; outside on and off; `boot_silent`, `boot_hang`, `slow_boot`; `STANDBY_LOOKS` both ways; start silent for each `dit`; the update resume and the Director-start drop; V31's guard |
| `wol_spec.lua` | burst pacing, ports 9 and 7, the cap, never without a MAC, stop |
| `inputs_spec.lua` | the table both ways; `INPT ?` `0` and `ERR3`; landed, retried, failed; accepted not confirmed under `holder`; a newer `want` restarts; no input chosen by a poll |
| `keys_spec.lua` | the proxy map; one in flight, extras dropped; holds paced by replies and stopped by `STOP_` or the cap; a late reply (`reply_delay`) ends the hold and is not repeated; `ui_busy`; refused while not ON |
| `picture_spec.lua` | On, Off, Toggle with read-backs; a fresh unit's stored `11`; `UNBLANK_ON_POWER_ON` |
| `identity_spec.lua` | learned, same, unverified, mismatch; the `ACKN` second source; no listener means mismatch holds; override wins; history and Use Previous Projector; Wi-Fi (ARP another MAC, `ACKN` the wired one); `sver` change |
| `listener_spec.lua` | the bind and its failure; the hourly retry; filtering by address and MAC; the flood cap; the search; datagrams without a terminator |
| `store_spec.lua` | schema 1; an unknown higher schema read and never rewritten; malformed values ignored, never deleted; writes only on change |
| `texts_spec.lua` | every text of §10 exactly |
| `surface_spec.lua`, `proxy_spec.lua`, `actions_spec.lua` | variables in order and seeded; rows and variables written only on change; events by id; `TestCondition`; every proxy command of §4.16; notifications only after evidence (AC7); Find Projector, Use This Projector, Use Previous Projector, Test Connection reads only |
| `ledger_spec.lua` (with `tests/fixtures/ledger.lua`) | the frozen frame of §3 against `driver.xml`: proxy, connection ids and classes, capabilities, event ids and names, variable order, conditional and command names and LIST items, writable properties and types (the Hue project's ledger, `HOUSE` `tests/fixtures/ledger.lua`, as the pattern) |
| `complaint_spec.lua` | AC1–AC6 end to end through `driver.lua` and the Lua fake, counting outcomes in `surface:history()` (§4.15) |
| `lifecycle_spec.lua` | add, update in the middle of a wake, Director start, controller boot, delete, address change, address cleared, restore with an empty store (`EC` L1–L18) |
| `tests/e2e/projector_e2e.lua` | a wake, an input, a key, a blank, an off and a `holder` round against the Python fake over real TCP |

**Specs added or amended 2026-12-03** (V37, V63; power-timing §10.7,
address-follow §12.6, av-compliance §5.5):

| Spec | Cases that matter |
| --- | --- |
| `readiness_spec.lua` (new) | `decide` for every branch and boundary: evidence at the second `31` to `34`, a reset by `ERR3` or `0`, the settle from the first contact, 4660's rule with PJLink busy, resting, off and password, `BOOT_WINDOW_MS`, `TVAPP_EVIDENCE` false (default); the recorder's first-mark-wins, reset and clear |
| `delays_spec.lua` (new) | `''`, `'abc'`, negative, `'7.9'`, `'7,9'`, `nil`, over-range, exactly the maximum; both functions |
| `power_spec.lua` | the changed rows of §6.1, and the two UNREACHABLE rows (`ON` wakes as from OFF, which a spec already has; `OFF` fails `not_answering` with nothing sent, which is new); the hold: delay 0, shorter and longer than ready, silence, a Control4 `OFF` at receipt, a second `ON`, a `SET_INPUT` (PT12), an update and a Director start during it, an address follow in BOOTING (kept) and a clear (cancelled), the contact-age rule with PJLink usable, busy, off and password-protected (a new 4660 connection, never the kept-link probe), a 4660-only boot; no hold for a found projector, an outside boot, a late adoption or `told` already `ON`; Power State, `IS_ON` and Powered On identical to delay 0 at each step and under a refresh; Powered Off after a cancelled hold; the landed record waiting for the release while accepted and failed do not; the intent deadline from the delays read at receipt; a stale `tv_run` and recorder (boot, off, boot); `default_source` = home and a late TV app; `hint("address", "follow")` keeps WAKING, BOOTING, ON and SHUTTING_DOWN and sends none of events 1 to 4, a dealer edit still resets to UNKNOWN; `outage` only without a Control4 `OFF`; `silence_confirmed` and Off's failed fresh read waiting on `when_settled`; a late result from the old address dropped |
| `inputs_spec.lua` | the two profiles; the fresh read first; the wait on the verify path and the set path; the recheck; the gap; the window governing; the tries cap; the hold read as observation (`reverted`, nothing sent); `lost` during boot then landed; failed after the window; accepted when PJLink cannot be read; the timers cancelled by `cancel`, `stop` and a newer `want`, and a `want` replacement inheriting the profile |
| `proxy_spec.lua`, `surface_spec.lua` | `ON` held and released; `INPUT_CHANGED` held, sent after `ON`, dropped on cancel and on leaving BOOTING and ON; `takes_input`; `SET_INPUT` key spellings and none; `CONNECT_OUTPUT` logged only; `Surface:power` unchanged with observed ON and the proxy still held; the timing row written as stages arrive; address records outside the tally and the history; volume and mute routing under `AUDIO_FRAME` both ways |
| `address_spec.lua`, `follower_spec.lua`, `finder_spec.lua`, `hub_spec.lua` (new) | address-follow §12.6: every row of §5.2 and §5.3 against the fake runtime's K3 switches, an edit that raises no callback, every driver write updating `known`, pending set, persisted, mirrored and read back from the row, the gates G1 to G11 each failing alone, the caps and `flapping`, undo of a follow and an adoption, the restart during an adoption, the confirmation with ARP modes `tracks`, `lags`, `stale`, `nil` and `device_keyed`, the ladder, every class, the decision, forged and flooded datagrams, election, forwarding, two hubs, a sibling enumeration that is nil, empty or lacks this device |
| `identity_spec.lua`, `listener_spec.lua`, `transport_spec.lua`, `queue_spec.lua` | `adopt` tentative and strict, `settle_adopted`, `drop_adopted`, `check` parked while settling, `locate` gone; candidates for an armed device, `forwarded`, a subscriber (`receiving` true, `bound` false), `search(owner)` refusing `gap` and `hour`; `pjlink_at` (no digest, no health change, one at a time per host, `auth_required` for `PJLINK 1`), the digest gate, `result.host`, the separate counter of ARA4; `quiet`, a state-changing job parked while settling and released, never refused |
| `volume_spec.lua`, `avmt_spec.lua` (new), `picture_spec.lua`, `pjlink_spec.lua`, `k01_spec.lua` | ARA1 to ARA4; a mute inside a blank's set-to-read-back window and a blank inside a mute's; last known blank across a 2x code, `blank_unknown`, the conditional unblank; `AVMT 21` and `20` byte for byte, `31`, `30` and `SVOL` refused; `vol_up`, `vol_down`, `mute_key` and their shapes, the `P` stubs refused |
| `texts_spec.lua`, `actions_spec.lua`, `store_spec.lua` | every text of §10.6 exactly, every placeholder with a field, an unknown placeholder rendering `?`; `Use This Address` in every outcome; `awol.address` shapes |
| `rows_spec.lua` (new) | the address Status states, every Attention item with its clear condition and Control Ports' role and hub, against doubles of `address:info()`, `listener:status()` and `hub:role()` (§10.6), with v1's rows unchanged |
| `ledger_spec.lua`, `awol_ltv3500_driver_spec.lua` | the new rows of §3.2, §3.3, §3.5 and §3.6 with types, ranges and defaults (the type match `^([%u_]+)`); `AUDIO_FRAME` equal to the XML's `has_audio`; the pinned proxy row with the three image attributes; the closures read `Properties` at receipt, empty and non-numeric tables, `first_rows()` resetting the timing row at every late init |
| `complaint_spec.lua`, `lifecycle_spec.lua`, `tests/e2e/projector_e2e.lua` | AC2 once more with the delay at 15 s; PTA1 to PTA7, AFA1 to AFA6 and ARA1 to ARA4 end to end; CT1 to CT17; the AC1 table and the AC7 helper updated for `MUTE_CHANGED` under `AUDIO_FRAME` true while the refusals still pass under false; a wake with a late TV app and lost sets, a follow and an adoption over real TCP against the Python fake |
| `tools/tests/test_make_icons.py` (new) | icons-design §8.4 (as rewritten for the renderer): decoded pixels and structure, `driver.xml` naming exactly the shipped files, no film name, nothing in CI importing the renderer |

### 11.4 Dev-loop checks

On the house controller, a `--dev` build of the real driver in a scratch
room (never the stock device's room), addressed to the VM's live fake
(`FP` §7.2: `tools/fakepj.py serve --live --bind 192.0.2.7 --notify
10.0.2.10:4352 --wol-port 8096`, with `WOL_PORTS` set to `{ 8096 }` through
`tools/devctl.py set` in the dev build only). MAC Address Override is set to
the fake's MAC, so the ARP mismatch path (ARP: the VM's MAC; `ACKN`: the
fake's) is exercised. Runs: a source pick and Room Off on the scratch room;
`holder` on and off; a factory reset event; a Director restart. The session
ends with Use Previous Projector (or the override cleared), the address
cleared and the scratch device deleted, before the release build returns
(`FP` §7.2). No packet goes to the
projector in this check, but the live fake answers searches, so it runs
with the room free.

**Amended 2026-12-03 (V46, V55; address-follow §13.7); one rule for when it
runs and what the device is (second pass).** This check runs **after the settling
pull request**: the hardware session first (the probes measure everything that
freezes the frame, V64), then the settling PR, then this check with a `--dev`
build of the settled frame, then the first beta. So the first device of the real
driver is created under the frame the beta and the house will carry (the proxy,
the connections, the capabilities, the `<config>` elements and the icon pair): no
frame ever changes under a device (a proxy or a connection cannot, FUND
`14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`; a capability
asks for the owner's System Manager reboot), and no first install asks for a
reboot. The device is a **scratch device**: it lives in the scratch room against
the VM's fake with `MAC Address Override` set to the fake's MAC, **is deleted at
the end of every sitting** (after the closing steps below) and **never becomes the
house device**, unlike the Hue project's; the house device is the first beta's,
added at §9.2 C1. Until the settling PR the coordinator verifies through the
specs, the fake runtime and `tools/e2e_projector.sh`, not through the dev loop. A
build whose frame differs from the one a surviving device was created under is
never installed over it: the device is deleted first. **Dev builds ship
`ADDRESS_ADOPT`, `ADDRESS_FOLLOW` and `SHARE_UDP` off, so a new device never
searches on its own**: a fresh device's property table is empty at its first init
and a search would start within seconds, which no Windows session can beat. The
check sets `MAC Address Override` to the fake's MAC first, then turns the flags
on through the Lua command window; then, with the live fake and a second address
on the VM (an alias): an armed device adopts the fake; the fake's `address` event
moves it to the alias and the device follows; an address changed by hand is not
overwritten when the fake moves again; a cleared address stays empty; two devices
share the port. **The real projector answers a search too**; with the override
set it is never adopted (DS5), the room is free, and the check ends as above.

**Note, 2026-12-06 ([`follow-enable-design.md`](follow-enable-design.md) §3 R-d and
§6.2 G-2, #77): this check cannot run on this house.** The house device holds UDP
4352 (`docs/status.md`), so a scratch device of a `--dev` build beside it cannot hear a
search answer or the fake's announcement (`address.lua`'s `can_hear`), is never the
project's only device of this driver, so it never adopts (AF5), and its ARP check
reads the VM's MAC, not the fake's, so no follow to the fake can be confirmed. What
the check was for is covered otherwise: Director's half by the probes of Round 1
(K3a to K3e and K3g on `awol_probe_net` and `awol_probe_projector`, K8 route 1, K16;
that file's §3), the driver's half by Round 3, a real address change of the house
projector on the house device itself
([`composer-checklist.md`](composer-checklist.md) steps 82 to 85). Adoption is not
shown live on this controller: its evidence is K3d, K8, K16, the specs and the e2e.
The checklist's steps 43 to 47 are marked so. Two of this section's premises no
longer hold from beta 6: `config.lua` ships `ADDRESS_ADOPT` and `ADDRESS_FOLLOW` true
(set by Round 1, 2026-12-06), so a `--dev` build carries them on too and the Lua command window
is not needed to turn them on; and a live fake must never carry the house
projector's MAC while a build with following on is installed, since its
announcement would reach the house device as a forged move (G-17, the rule in
[`fake-projector-design.md`](fake-projector-design.md) §7.2). On a controller with no
other device of this driver the check needs its first premise back before it runs: a
`--dev` build whose flags stay off until the window turns them on (the build has no
such switch today). Without it, a new scratch device may adopt the one LTV-3500 Pro
that answers before `MAC Address Override` can be set.

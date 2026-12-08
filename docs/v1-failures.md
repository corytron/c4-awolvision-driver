# v1 contract: failures, Control4 guidelines, migration

> Part of the v1 contract; the entry point, the decision index and the file map are in [`v1-design.md`](v1-design.md). Section and decision numbers are the contract's; history is in [`archive/v1-design-history.md`](archive/v1-design-history.md).

## 7. Failure and lifecycle behaviour

Every case of the two edge-case notes, by id (§7.1 and §7.2; the cases of
2026-12-03 are indexed in §7.4): A = automatic, O = offered (a click),
F = forbidden without a click. "Where" names the section that implements it.

### 7.1 The projector and the network (`EP`)

| Case | Decision | Where |
| --- | --- | --- |
| A1 new address | A: report; Wake-on-LAN still goes by MAC; after a wake that gets no answer, one search; an `ACKN` with the stored MAC from another address puts "the projector now answers at 10.0.2.161: type it in Connections ▸ Network" in Attention. **Amended 2026-12-03 (V46): A: follow it** under address-follow AF1 to AF14 (the stored projector announces itself or a search finds it; three reads and an ARP table equal to the stored MAC check it; nothing the dealer did stands in the way; measured controller software only); the `moved` Attention item is rewritten and means announced, not verified, held back (§10.6). F: moving it without those checks, or on software K3 has not measured (AF22, AF24) | §4.13, §4.14, §10.3 |
| A2 another device at the address | A: hold every state-changing command, report; reads only | §4.13 (mismatch) |
| A3 same model replaced | A: hold, report. O: Use This Projector | §3.6, §4.13 |
| A4 another AWOL model or line | A: the LTV family (`CLSS ?` = `CLASS2`, `SVER` starting `V1.00.`) is offered Use This Projector; another line is refused with Status (Q9). F: LTV-only commands to it | §4.13, §10.1 |
| A5 two projectors | A: each device keys on its own MAC; the first device binds UDP 4352 and, when `SHARE_UDP` is on (V49), forwards to the others, otherwise the second polls | V18, V49 |
| A6 Ethernet to Wi-Fi | A: ARP shows another MAC while `ACKN` still reports the wired one (the firmware always reports the wired MAC, `08` R2.4): verdict same, Attention "the projector seems to be on Wi-Fi: Wake-on-LAN is not confirmed there". F: replacing the wake MAC | §4.13, §10.3 |
| A7 MAC mismatch | A: hold, each source shown in the MAC Address row. O: Use This Projector | §4.13 |
| A8 first contact | A: learn at the dealer's address. O: MAC Address Override | §4.13 |
| A9 renamed | A: shown in the Projector row. F: keying on it, renaming the device | §10.4 |
| S1 PJLink switched off | A: PJLink health `off`; input and the eight shared keys go to 4660 (same meaning); laser blank, Home and every read-back are lost, so inputs end accepted, not confirmed; Attention names the menu path; one PJLink try every 5 min. The input notifications return only after the projector's next reboot (`08` R2.4) | §6.2, §10.3 |
| S2 Wake-on-LAN off in the menu | A: the burst ends at its window; Power On Failed; Attention. (The 4660 app re-arms Ethernet Wake-on-LAN at each boot, `08` R3.4; H12.) F: endless packets | §6.1 |
| S3 PJLink password | A: MD5 with the property; one `ERRA` stops PJLink until the property changes; 4660 carries what it can. F: advising a factory reset; logging the password or a digest | V22, §6.2 |
| S4 remote IP empty or elsewhere | A: polling is the baseline; when two input changes seen by polls came with no `%2INPT=` datagram while the listener is bound, Attention "instant updates off: set the projector's PJLink remote IP to 10.0.2.10". F: trusting datagrams | §4.14, §10.3 |
| S5 firmware update resets settings | A: the reset switches PJLink off, so it shows in two steps. First S1's signature (PJLink refuses while 4660 answers, beyond `BOOT_WINDOW_MS`): Status `On (PJLink switched off)`, Attention's PJLink item, inputs accepted but not confirmed, laser blank and Home failing with that reason. Then, once the owner switches PJLink on and it answers, the identity strings of that session show `SVER` changed or the name back to `AWOL`: the settings-reset item, Needs Attention, `awol.unsupported` cleared. F: re-applying settings | §4.8, §4.13, §10.3 |
| S6 firmware changes behaviour | A: unsupported marking; same-meaning fallback only. O: none in v1. F: switching the off path by itself | §4.7 |
| S7 factory reset | as S5 without the version change | as S5 |
| P1 on | A: one `input_read` every 30 s | §6.1 |
| P2 remote's standby | A: silence confirmed: OFF, Powered Off, Turned Off Outside Control4. F: waking it again; driving the room | §6.1 |
| P3 full shutdown by another system | as P2; a later failed wake names it among the causes | §10.2 |
| P4 mains cut and back | A: report what is seen (P2, then P8 if it boots). F: waking or switching it off to match Director | §6.1 |
| P5 booting | A: commands wait with deadlines; keys refused ("the projector is starting") | §4.11, §6.1 |
| P6 turning off | A: SHUTTING_DOWN until silence; an `ON` waits for OFF, then wakes | §6.1 |
| P7 Wake-on-LAN while on | A: allowed only when the observed state is stale (harmless: UNIT, C7, 2026-12-03, a wake while on changes nothing). F: a toggle to power on | §5.5 |
| P8 turned on outside Control4 | A: BOOTING (outside), Powered On and Turned On Outside Control4. F: selecting an input, turning a room on or the projector off | §6.1 |
| P9 turned off outside | as P2 | §6.1 |
| P10 auto-off | as P2; the manual advises switching such timers off | §10.5 |
| P11 overheating or a fault | as P2. F: waking it again by itself | §6.1 |
| P12 Android hung | A: PJLink `busy` with 4660 `mute`: Attention, backoff. F: connection storms | §6.2 |
| P13 no MAC | A: `ON` refused with the reason, Attention. O: MAC Address Override | §6.1, §10.3 |
| P14 off while waking | A: the last command wins; the off once the projector is ready | §6.1 |
| P15 on while turning off | A: the wake after OFF | §6.1 |
| P16 dark-but-awake window | A: none seen (H7, 2026-12-03: the off dialog is visible while the ports answer, §6.6); the standby only after a fresh answer. F: the 4660 power key without one | §6.6 |
| T1 another client holds PJLink | A: past `GREETING_SLOW_MS` the first queued input or key (but Home) goes to 4660 beside the waiting exchange (`pjlink_slow`); `busy` after `GREETING_MS`; rest 30 s growing to 5 min; Control Ports and Attention name the likely holders. F: waiting with the connection open; two of the driver's own connections to 4352 | §4.6, §4.7, §5.1, §6.2 |
| T2 the driver wedges PJLink | A: prevented (the line is written in the greeting's callback); if it happens anyway it looks like T1 and is reported the same way, with the restart advice | §4.2, §10.3 |
| T3 commands while Android is busy | A: `KEY_REPLY_MS`; one key in flight; extras dropped with a reason. F: keys pressed by the driver itself | §4.11 |
| T4 `INPT ?` = `ERR3` | A: "Android home or app", never an error, never a trigger | §4.10 |
| T5 `INPT` `OK` before the switch | A: confirmed by read-back | §4.10 |
| T6 two frames in one 4660 segment | A: one frame in flight, `nodelay`, the link closes after any timeout | §4.2, §5.3 |
| T7 no reply to unknown commands | A: unsupported marking after two | §4.7 |
| T8 late reply after a retry | A: keys and offs never retried; a link closes after a timeout | §5.7 |
| T9 the 30 s holds are a client's | H4 and K11 measure | §11.5 |
| T10 non-standard answers | A: tolerant parsing per `08` R2 | §4.3 |
| T11 a kept 4660 connection half-open | A: closed on any error or timeout and reopened | §4.2 |
| T12 both servers at once | A: one queue; one exchange in flight per server and normally one across both, the only exception AC3's (an input or key on 4660 beside a PJLink exchange stuck before its greeting) | §4.7 |
| N1 link drop while on | as P2 and P8, with the identity check after; labelled "not answering" and "answering again" | §6.1, §10.2 |
| N2 ARP expires | A: the MAC is persisted; Wake-on-LAN is a broadcast. F: unicast wake only | §3.11, §5.5 |
| N3 another broadcast domain | A: ARP has no entry after a read: verdict unverified; after a failed wake, Attention "another network segment" | §4.13, §10.3 |
| N4 controller reboot, Director restart, update | A: start silent; read and report. F: re-sending the last state | V20 |
| N5 DHCP lease changes | as A1, A2 | — |
| N6 clocks | F: setting the projector's clock (never-send) | V23 |
| N7 a path that drops the link in standby | as S2 | — |
| N8 broadcast cost | A: bursts and searches capped | §5.5, §5.6 |
| R1 the receiver switches outputs or goes off | A: a different input on a poll: Input Changed. F: power or input commands | §6.1 |
| R2 boots to the Android home | A: inside a Control4 `ON` the input sequence fixes it (**amended 2026-12-03, V42:** up to 12 sets in 60 s from the first set, 5 s apart; a lone `SET_INPUT` keeps 3 tries in 30 s). O: the manual's Default Source step. F: selecting an input outside a sequence | §4.10, §10.5 |
| R3 the remote pressed during a sequence | A: the sequence stops at its first confirmation or its window | §6.1 |
| R4 the stick in the HDMI bay (CEC) | as P8, R1 | — |
| R5 CEC from the projector | O: the manual says CEC off; nothing in the driver | §10.5 |
| R6 laser blank across standby | A: `UNBLANK_ON_POWER_ON` inside a Control4 `ON`; the Picture row says "set", never "observed" (H16: the stored blank survives an off, 2026-12-03) | §4.12 |

### 7.2 Control4 (`EC`)

| Case | Decision | Where |
| --- | --- | --- |
| L1 first add | A: variables at init; rows at late init; with no address the device is **armed** and searches (**amended 2026-12-03, V46:** it adopts the one eligible LTV-3500 Pro when it is the project's only device, and offers otherwise). F: choosing a projector by any other means, any command | §4.18, §10.1 |
| L2 update in place | A: `OnDriverDestroyed` closes every socket and the listener, `tcp_tx.invalidate()`; late init reads once, resumes an interrupted `ON` until its deadline. F: re-sending the last command | V20, §4.18 |
| L3 update adding things | A | §3 |
| L4 capability change | O: only with the reboot named in the deploy brief; avoided by freezing §3.2 | §3.2 |
| L5 proxy or connection change, id renumbering | F, forever | §3 |
| L6 PUC Lua and LuaJIT switch | F: `jit="1"` for good | §3.1 |
| L7 device deleted | A: close and stop. F: any command, a standby above all | §4.18 |
| L8 deleted and added again | O: address it, learn again; the manual says never delete to fix | §10.5 |
| L9 a second projector | A: each device alone; the listener is the first device's, or the hub's with `SHARE_UDP` (V49) | V18 |
| L10 two devices for one projector | A: detection only if K8 shows other devices' addresses; otherwise the manual warns | §11.5 (K8) (AF3's sibling lookups read `C4:GetDevices`; an empty or failed answer is unknown, never "none") |
| L11 added while unreachable | A: slow polling; the MAC at the first answer. O: override. F: a guessed MAC | §4.13 |
| L12 Director restart | A: variables from `awol.seen`; one read; proxy told once; events only for a difference. F: commands at start; an `ON` replay waking the projector (V31) | §6.1, V31 |
| L13 controller reboot | as L12; the persisted MAC makes the first `ON` work | §3.11 |
| L14 controller power loss, projector on | A: Turned On Outside Control4 when `awol.seen` said off, the cause in Last Action (EC Q4). F: switching it off or on | §6.1 |
| L15 project restored | A: the MAC from the MAC Address row when the store came back empty | §3.11 |
| L16 restored on a new controller | A: `GetControllerNetworkAddress()` against `awol.controller`: Attention "set the projector's PJLink remote IP to <new>" | §10.3 |
| L17 OS upgrade to 4.x | A: log the version; nothing in v1 depends on 4.x | V3 |
| L18 dev build to release | A: dev-only rows leave; nothing else depends on them | `SC` §8 |
| N1 address typed | A: one read, identity, MAC, binding status. F: commands before the identity read | §6.1 |
| N2 an address property too | F: a second editable address; a read-only mirror instead | §3.5 |
| N3, N4 address changed | A: `k01_close`, cancel the in-flight exchange, keep the desired state, identity check at the new address before anything. F: queued commands to an unverified address; a follow's own confirmation comes first and state-changing jobs wait for it (AF26, AF27) | §4.18 |
| N5 address cleared | A: stop, clear the queue with its reason, keep the MAC, binding offline; no event. F: Wake-on-LAN without an address; **amended 2026-12-03 (V46, AF4):** a cleared address is the permanent stop: nothing searches or writes until the dealer types an address, or clicks Find Projector and then Use This Address | §4.18 |
| N6 a hostname | A: accepted; `Connect` resolves it (`_3-Connect.md`); `GetDeviceMAC` with a hostname is UNKNOWN (K3) | §4.2 |
| N7 Director connects 6001 by itself | per K1: 6001 declares 4660 only | V4 |
| N8 callback order | A: hints only; every step has its own deadline | §4.2 |
| N9 the connection indicator | A: `SetBindingStatus` (K2) | §6.5 |
| N10 connection events | A: suppressed in the XML | §3.3 |
| N11 another device answers | A: nothing sent. O: Use This Projector | §4.13 |
| N12 the driver moves the address | **A under AF1 to AF14 (V46)**: only after three reads and an ARP confirmation, on measured software. F: on an announcement alone | AF1 to AF14 |
| R1 a source picked | A: §4.19's flow; duplicates fold | §4.19 |
| R2 receiver and projector in either order | A: no dependency on the receiver | — |
| R3 the driver does not answer in time | A: every command ends in an outcome; failures are reported | §1.2 |
| R4 another source in the same room | A: `SET_INPUT` with a read-back; switch only if needed | §4.10 |
| R5 Room Off | A: `OFF` → the off path; `DISCONNECT_OUTPUT` logged only | §4.16 |
| R6 Room Off while waking | A: the off once ready, within `LATE_ADOPT_MS` | §6.1 |
| R7 a source during the shutdown | A: wake after OFF | §6.1 |
| R8 `ON` and `OFF` seconds apart | A: the last command wins; a boot already started is put back off. F: ignoring either | §6.1 |
| R9 Room Off already off | A: if a read answers, the off; else nothing; proxy `OFF` | §6.1 |
| R10 `ON` already on | A: no Wake-on-LAN; the input | §6.1 |
| R11 the remote used | A: own rows, variables, events; truthful proxy messages. F: driving rooms | §6.5 |
| R12 the endpoint of two rooms | A: obey each command. F: pathing logic in the driver | — |
| R13 linked rooms | A: nothing | — |
| R14 a command during a transition | A: queued under the desired state; refused only at its deadline | §6.1 |
| R15 `GET_DEFAULT_INPUT` | A: logged | §4.16 |
| R16 an unknown input id | A: refused with Last Action | §4.16 |
| R17 the receiver rebound | A: the Inputs row from `GetBoundProviderDevice` at late init and at each power-on | §4.18 |
| R18 moved to another room | A: nothing depends on the room | — |
| R19 renamed | F: renaming | — |
| P1–P5 events, variables, conditionals, commands, properties | frozen as §3.5–§3.10; a ledger spec guards them | §11.3 |
| P6 actions | free | §3.6 |
| P7 the proxy's own items | fixed with the proxy (K12) | V2 |
| P8 commands that bypass pathing | none in v1 but keys and blank, whose descriptions say they act on the projector directly | §3.10 |
| P9 a device deleted while programming names it | the manual: never delete to fix | §10.5 |
| P10 the size of v1's set | small: §3.7–§3.10 | V25 |
| M1 both drivers live | A: PJLink `busy` names AWOL's driver among the likely holders; detection of the other device only if K8 allows. F: touching the stock device | §6.2, §9 |
| M2–M4, M7–M9 cutover, going back | O: the Windows session's steps | §9 |
| M5 programming that names the stock device | O: the Windows session re-aims it. F: migration tooling in the driver | §9 |
| M6 `<replaces>` | F, forever | §9 |
| M10 the stock driver updated by Control4 | not possible | — |
| T1 what survives a restart | §3.11; never a desired state to re-apply | §3.11 |
| T2 timers after `OnDriverDestroyed` | `stopped` flags and `tcp_tx.invalidate()` | §4.1 |
| T3 an interrupted Wake-on-LAN | resumed after an update until its deadline; dropped after a Director start | V20 |
| T4, T5 other store shapes | migrate known, ignore unknown, never delete | §4.15 |
| T6 a read right after a write | values kept in memory | §4.15 |
| T7 Debug Mode's automatic Off | deadline persisted, re-armed at late init | V28 |
| T8 polling after a restart | rebuilt at late init | §4.18 |
| T9 variables after a restart | seeded from `awol.seen` | §3.8 |
| X1 where the driver runs | the primary controller | — |
| X2 notifications go to one address | as S4 and L16 | §10.3 |
| X3 another driver holds UDP 4352 | A: polling; Status names it; one bind try an hour; with the hub a second device receives through the first (V49). F: taking the port | V18 |
| X4 two devices of this driver | A: the second polls, or receives through the hub when `SHARE_UDP` is on (V49) | V18 |
| X5 Wake-on-LAN from the primary only | A: a failed wake names the likely causes | §10.2 |
| X6 two Control4 systems on one LAN | per-exchange connections keep both working; the manual warns | §10.5 |
| X7 remote access | nothing special | — |
| X8 IR on a secondary controller | later (V29 note) | — |

### 7.4 The cases of 2026-12-03

The three contracts that act over the life of the system enumerated their own
lifecycle cases on both sides, each decided automatic (A), offered (O) or
forbidden without a click (F), as `CLAUDE.md` asks before any automation. They
are **not repeated here**; each is decided in its document, and the rows of
§7.1 and §7.2 above name where one of them changes a row.

| Document | Cases | What they cover |
| --- | --- | --- |
| `power-timing-design.md` §8 | PE1 to PE28 | an empty or non-numeric delay property, a delay changed during a boot, an update that adds the properties, silence or a Room Off during a hold, a Director start, an update or an address change during a hold, a delay longer or shorter than the boot, an outside boot, a late boot, PJLink off, held or password-protected, Default Source on the home screen, another input or `Last Time`, no picture, an input that flips after the landing, a lost set, firmware and factory resets, two devices, a restore, the two boot kinds |
| `address-follow-design.md` §4.1 | DS1 to DS21 | a device with no address: discovery, the one eligible candidate, several, a password, another model, another brand, a forged answer, a projector in standby, a Wi-Fi projector |
| `address-follow-design.md` §4.2 | FW1 to FW30 | a device with an address: a moved projector, a dealer's edit, the old address typed back, a wake across a move, a command in the gap, flapping, the caps |
| `address-follow-design.md` §4.3 | CT1 to CT17 | Control4's side: add, update, restart, restore, delete and add again, the stale copy of a project, a write that does not stick, clearing |
| `address-follow-design.md` §4.4, §9 | MD1 to MD10, FM1 to FM15 | several devices of this driver and the one UDP port; the failure modes |

`edge-cases-projector.md` and `edge-cases-control4.md` carry a top block, amended
class and question tables, and a full new section each (EP §12, EC §14), which
decide or index every case the contracts changed or added (the top block of each
lists the rows). Cases that came with the amendments and have no row in §7.1 or
§7.2 are indexed there and carried here as follows: EP P17, P18, R7 and AU1 to
AU8 (`edge-cases-projector.md` §12.3 and §12.4): P17 and P18 in the UNREACHABLE
rows of §6.1, R7 in PT9 and PT10 (V44), AU1 to AU8 in `av-compliance-review.md`
§5 (V51 to V53).

---

## 8. Control4 guidelines

Each item of [`c4-av-guidelines.md`](c4-av-guidelines.md) A1–A92: how v1
meets it, or why not. **Amended 2026-12-03 (V54): five departures** after the
fold, D1, D2, D3 (narrowed), D4 and AF-D1, for that file's "Departures"
section; the rows below are corrected where the amendments change them, and A91
and A92 are added:

- **D1 (A4, A21): `OFF` follows confirmed silence.** The projector cannot say
  it is off: nothing answers in standby, and nothing tells standby from
  unplugged. The driver sends `OFF` after two silent contacts, the most
  likely truth; Status reads §10.1's `Off since <time>`.
- **D2 (A3, A72): an `ON` right after a Director start does not wake a
  sleeping projector** (V31, owner question Q5), so a power cut at night
  never switches it on. The owner's decision; written down with its reason. **Kept 2026-12-03 (V45):** the owner said yes (his answer 4, to "ignore an `ON` in the first 30 s after a controller restart while off?"); the manual says why in plain words, and K10 may retire it, with him told first. **Not a limit of the projector, so it stands only as his choice** (his answer 4: "yes"), which the contract records as a departure from `CLAUDE.md`'s rule; he was not asked to call it an exception; its reason rests on a Director behaviour nobody has measured (K10, parked). Keep or drop (Q20) is answered by the same reply: keep it.
- **D3 (A27, and A12, A26, A28 only if the audio gate fails), narrowed
  2026-12-03 (V51, V54): no discrete volume and no volume level or state
  reported.** The level half is forced: no channel reads volume or mute back;
  4660's absolute volume and mute on/off are stubs that never reply; PJLink's
  `SVOL` never replies; PJLink's audio mute shares one stored value with the laser
  blank (`08` R1.2, R1.5, R2.2, R2.3). The audio half (volume steps and mute, which
  the projector's 36 W speakers allow) is **avoidable**: it is built dormant and
  declared in the audio frame if H30, H31, K19 and K13 pass (§3.12); if the gate
  fails the fallback frame ships and the whole of v1's D3 stands (`has_audio` and
  every volume and mute capability False, the commands refused with a trace, V15).
- **D4 (A57, A58): the icon's style is not Control4's.** The SDK asks for icons in
  Control4's house look; this driver's icon is a render of the projector itself, a
  faceted low-poly figurine in its real grey (V35, V55, `icons-design.md` §9). It meets the
  template's rules in subject and function (the device's own shape and colours, simplified,
  centred, a soft shadow, no text or logo, not a photo) and departs only in its faceted,
  figurine style. **Not a limit of the projector, so it stands only as his choice** (the look:
  "go with round 2 icons", 13:05 EST, §13.1; the pixel-art likeness of the film's prop that
  this entry once described, and the copyright risk he took for it, went with the pixel art, V58),
  which the contract records as a departure from `CLAUDE.md`'s rule; he was not asked to call it
  an exception.
- **AF-D1 (A77): no `NetConnect` after `SetBindingAddress`.** The SDK page
  recommends it without condition; the driver holds no Director connection on 6001
  (V4), so it omits the call. Whether that costs anything is measured by K3b and
  K3g; "it matters" withdraws the departure and amends V4 (V34, AF8).

**How each departure meets "fully AV compliant"** (his answer 17, read as closing
every avoidable departure; second pass). `CLAUDE.md` allows a departure only where
the projector cannot do what Control4 expects, so each one either is forced by the
projector or is his choice, recorded as a departure:

| Departure | Forced by the projector? | Why it stands beside "fully AV compliant" | Status |
| --- | --- | --- | --- |
| D1, `OFF` follows confirmed silence | yes: nothing on the unit says it is off | inside the rule | kept |
| D2, the 30 s start-up guard | **no** | his choice (answer 4, "yes"), recorded by the contract as a departure, and he was not asked to call it an exception; the reason is an unmeasured Director replay (K10, parked); `c4-av-guidelines.md` §7 records it, with his words, so the rule and the table agree | kept (his answer 4); K10 may retire it, with him told first |
| D3, level half | yes: no channel reads or sets a level | inside the rule | kept |
| D3, audio half | no, avoidable | not a departure unless the audio gate fails: built dormant and declared only if H30, H31, K19 and K13 pass (V51) | gated |
| D4, the icon's style | **no** | his choice of the look (round 2 of the renders, 13:05 EST, §13.1), recorded as a departure in `c4-av-guidelines.md` §7; narrowed to the faceted style | kept |
| AF-D1, no `NetConnect` after `SetBindingAddress` | yes: a socket Director holds on 4352 blocks every client of the one-thread server | inside the rule while K3g does not show the omission matters; withdrawn, with V4 amended, if it does | conditional on K3g |

| Id | How v1 meets it |
| --- | --- |
| A1 | one proxy, `tv`, binding 5001, pending K12 (V2) |
| A2 | proxy commands, programming commands and actions reach the same modules and one queue (§4.7, §4.17) |
| A3 | `ON` = Wake-on-LAN, readiness, input; `OFF` = the off path of §6.6 (V8, V9), the standby confirmed with one OK on the projector's dialog (V68) |
| A4 | `ON` at the first answer, `OFF` at confirmed silence (D1), never at a receipt (§6.5). **Amended (V38):** the proxy `ON` may lag by `Power On Delay (s)` for a Control4 `ON`, never lead, and is cancelled when the evidence goes. |
| A5 | Waking, Starting and Turning Off on the Power State row, variable and conditional; Powered On at ready (§3.7–§3.9). **Amended (V38, V54):** the delay of the notification is the owner's request and the possible `<power_delay>` (PTK2), no longer a reading of the dealer-selectable clause of PP `116` (that clause concerns drivers that select other devices). |
| A6 | fixed table §3.4; video and audio ids of one port are one input (§4.10). **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** in 2.0 from beta 5 the HDMI rows' old audio ids are aliases |
| A7 | `INPUT_CHANGED` after a read-back only; none for Android or an unconfirmed input (§6.5). **Amended (V38):** and after the `ON` of the same boot (TR4). |
| A8 | desired state with deadlines; `SET_INPUT` during boot applied at ready; `ON` during the off after OFF (§6.1). **Amended (V42):** the deadline now includes both delays and the longer input window. |
| A9 | unsupported commands change nothing, log, and leave Last Action (§4.16) |
| A10 | any name accepted; the plain d-pad names handled; unknown ones logged (§4.16); `PASSTHROUGH` is ASSUMED (no display page names it) and observed by K4 |
| A11 | held keys: one press after each reply, until `STOP_` or `KEY_HOLD_MAX_MS` (§4.11) |
| A12 | **Amended 2026-12-03 (V51, V52):** up/down volume over 4660 steps in the audio frame, bounded runs, one record per run; D3 stands only if the gate fails |
| A13 | **Amended (V52):** `MUTE_CHANGED` only after a discrete mute written and read back equal; `VOLUME_LEVEL_CHANGED` never (no level exists, `08` R1.5) |
| A14 | discrete inputs; `PULSE_INPUT` and `TV_VIDEO` refused with a trace |
| A15 | `GET_DEFAULT_INPUT` logged; `SET_DEFAULT_INPUT` refused; the projector's Default Source never written |
| A16 | `DISCONNECT_OUTPUT` logged, no power change |
| A17 | not applicable (no tuner, no tone) |
| A18 | outside changes update the driver's own surfaces and events; rooms never driven (§6.5) |
| A19 | the proxy is told the truth after outside changes; K5 shows whether the device row follows |
| A20 | `C4:SendToProxy(5001, …)` with parameter tables, empty when none (§4.16) |
| A21 | reachability on Status, Power State, `IS_ON`, Attention and the binding status (D1) |
| A22 | the queue works in any order; specs cover `ON` before and after `SET_INPUT` and duplicates (§11.3) |
| A23 | **Amended (V51, V53):** nothing is declared that was not shown to work, except where adding later costs a reboot: the audio frame ships only if the gate passes, else the fallback frame; the eARC output 4001 is declared now, its class pending K13. The wording "a control whose effect the driver can never confirm is not offered" is this checklist's own, not Control4's (av-compliance §5.3) |
| A24 | capabilities frozen before the first device (§3.2) |
| A25 | `has_discrete_input_select` True |
| A26 | **Amended (V51):** `has_audio` False in the fallback frame, True in the audio frame; D3 stands only if the gate fails |
| A27 | departure D3, level half (forced): `has_discrete_volume_control` False, nothing sets or reads a level |
| A28 | **Amended (V51, V54):** the up/down and toggle flags True in the audio frame, False in the fallback; discrete mute IS on the tv capability pages (PP `30_tv_capabilities/_7-HASDISCRETEMUTECONTROL.md`) and the missing tv pages are `has_up_down_volume_control` and `has_toggle_mute_control`, which corrects the checklist's A28 and its §4.2 item 17 |
| A29 | **Amended (V51):** `throttled_vol_ms_rate` the value H30 measures (never below 200), else undeclared |
| A30 | not applicable: all False |
| A31 | counts equal §3.3's connections. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** in 2.0 from beta 5, 1 audio consumer (3003) |
| A32 | `has_toad_input_select` False, `has_feedback` not declared |
| A33 | no `<transports>` unless K12 and G1 (V30) |
| A34 | 5001, type 2, class `TV` (K12 for `projector`) |
| A35 | ids in their ranges; real inputs 1000–1003 and 3000–3003. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** in 2.0 from beta 5, 1000–1003 and 3003 |
| A36 | HDMI 1–3 and AV In, classes `HDMI` and `COMPOSITE` |
| A37 | audio inputs paired by name, pending K13 on both frames. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** in 2.0 from beta 5 only AV In's 3003; an HDMI input carries its sound and takes none |
| A38 | **Amended (V53):** first audio output 4000 (optical); the eARC output 4001 declared now, class pending K13; the receiver's side of its return path is ASSUMED, K20 |
| A39 | 7000 with `VIDEO_SELECTION`, `AUDIO_SELECTION`, `AUDIO_VOLUME` |
| A40 | 6001 TCP, flags False, the driver opens and closes its own connections (V4, K1) |
| A41 | `suppress_connection_events` True |
| A42 | no IR (owner, 2026-12-03: never, unless H7 shows network power-on impossible and it is decided then; the satellite EA3 is the only candidate emitter); a connection can be added later |
| A43 | no mini-app inputs in v1 |
| A44 | not applicable |
| A45 | header per `SC` §2.1; PJLink named as a protocol only |
| A46 | proxy name "AWOL LTV-3500 Pro", short and unlike the stock "AWOL Projector" |
| A47 | `lua_gen`, `IP`, `DriverWorks`, `Audio/Video`, frozen |
| A48 | read-only rows read-only; editable rows with tooltips (§3.5) The three new writable rows carry tooltips (§3.5). |
| A49 | Driver Version; the OS check writes there (V3) |
| A50 | Debug Mode Off/On, 8 hours (V28) |
| A51 | Status texts of §10.1; `SetBindingStatus(6001)`. **Amended (V38):** Status also says when Control4 will be told, as a clock time, while a hold is pending. |
| A52 | the password property is visible to anyone who prints properties; the manual says so; never logged (V22) |
| A53 | whole seconds and milliseconds as integers; the driver's own `UpdateProperty` never relied on to call `OnPropertyChanged` |
| A54 | set-up actions only, all with `sort_order` (§3.6) |
| A55 | the Documentation tab of §10.5. **Amended (V66):** rewritten once for all four contracts. |
| A56 | debug lines only with Debug Mode; errors always |
| A57 | **Designed (V55):** the pair declared in the header and on the proxy, in the first build of the real driver installed anywhere; D4 for the look |
| A58 | **Designed (V35, V55):** a render of the projector itself, a faceted figurine in its real grey (icons-design §7.1), simplified, centred, a soft shadow, no text or logo; the Navigator set is specified and shipped only if K17 finds a use; no OS 4 vector; D4 narrowed to the style |
| A59 | **Designed, pending K3, K8, AFK1, K16 (V46):** the Network page stays the one place; the driver finds and follows under AF1 to AF28, and Find Projector lists and classifies what answers |
| A60 | K12 lists the proxy's own events; the driver's (§3.7) do not repeat them |
| A61 | events with fixed ids from 1, `NAME` in descriptions, `sort_order` |
| A62 | §3.7: power and progress, input, attention, outside changes |
| A63 | §3.8 in fixed order, BOOL as "1"/"0", set only after init |
| A64 | §3.9 static lists; the manual warns that Loops on Power State run long |
| A65 | §3.10, stable names, `sort_order`, descriptions with `NAME` and `PARAM1` |
| A66 | not applicable (no lamp hours or errors anywhere) |
| A67 | the same words in rows, events, variables, conditionals and the manual |
| A68 | the poll is the heartbeat; silence confirmed twice before off |
| A69 | one exchange in flight per server, normally one in all (§4.7's one exception); one poll every 30 s on; faster only in transitions |
| A70 | timers and asynchronous callbacks only; the boot is a state, never a wait |
| A71 | variables in `OnDriverInit`, everything else at late init (§4.18) |
| A72 | start-up reads, never acts (V20); D2 |
| A73 | `OnDriverDestroyed` closes sockets, the link and the listener |
| A74 | settings and the MAC persisted; the last state only to seed variables and decide events, never re-applied |
| A75 | kept commands expire with a reason; Status, events, the binding say so |
| A76 | `C4:SendWOL` with the learned MAC; confirmed by an answer |
| A77 | **Designed, pending K3, K8, AFK1, K16 (V46):** `OnNetworkBindingChanged` handled and `SetBindingAddress` used under AF8 (departure AF-D1). **This is this project's reading of the SDK, not Control4 text** (AF23): neither page says `SetBindingAddress` is "the way" to follow a move |
| A78 | every physical connection in release 1, eARC included: 4001 is declared now because adding it later moves `audio_provider_count` and costs a reboot (V53, §3.3) |
| A79 | ids fixed in §3; the ledger spec guards them |
| A80 | writable properties frozen in name and type and range. |
| A81 | `jit="1"` for good |
| A82 | `<version>` from the build; changelog in the manual |
| A83 | 3.3.0 and the run-time check (V3) |
| A84 | other AWOL lines refused; a separate driver later |
| A85 | the manual says update in place, same file name |
| A86 | not applicable (no `<replaces>`) |
| A87 | not applicable (not in the online database) |
| A88 | not applicable (no SDDP); Find Projector instead The search is now automatic (V46). |
| A89 | not applicable (certification) |
| A90 | no certification or affiliation claim; NOTICE's lines kept |
| A91 | **New (V36):** the documented notification for each command received: `MUTE_CHANGED` after a discrete mute written and read back equal (V52); never `VOLUME_LEVEL_CHANGED` |
| A92 | **New (V45):** a source command alone (`SET_INPUT`) while the display is not ready keeps the wake; no hold; K4 gains the scratch-room case that could justify a change |

---

## 9. Migration from AWOL's driver

### 9.1 Rules

- By hand, through the Windows session (WS), with the owner's standing
  approval written into every brief so WS acts without asking again; the
  room free for every step that switches the projector.
- **The stock device is disarmed before ours is tested**: while its
  Director-kept socket holds the PJLink thread (UNIT: 30 s holds), every test
  of ours on 4352 measures the stock driver, not ours (`EC` M1, M7).
- No `<replaces>` (`EC` M6, `AV` A86); the driver never touches the stock
  device (`EC` rule 8); no migration report or tool in the driver (`EC` M5).
- Every step has a way back that takes a minute.

### 9.2 The cutover sitting

After a beta of v1 is installed (the device added, not yet in a room's path):

| Step | Who | What | Way back |
| --- | --- | --- | --- |
| C0 | WS | Project backup; Copy All of every script naming the stock device; screenshots of its Connections (room 7000, the receiver's HDMI output, audio out 4000) and properties, kept on the Windows machine only | — |
| C1 | WS, the VM | Our device added; **amended 2026-12-03 (V46):** the driver finds the address by itself when it is the project's only device and the stock device is not holding the PJLink port, and with the stock device armed, or several devices, the dealer types it on the Network page (faster); Test Connection; MAC learned (the projector on once); its inputs unbound; not an endpoint | delete our device |
| C2 | WS, room free | Disarm the stock device: clear its 6001 address, its `IP Address` and `MAC Address` properties (values kept in WS's local record). **The gap starts** | restore the three values (Set) |
| C3 | WS | Disconnect the receiver's output from the stock HDMI input; bind it to ours (the input H23 named); set Example Room's Video End Point to our device (K6 says whether Composer moved it already) | the reverse |
| C4 | WS; the owner's eyes once | In Example Room: pick a source (picture on the receiver's input), Room Off (standby), pick again, three times with random gaps: AC9; **after each cycle WS reads the device's `Power-On Timing`, Last Action and Power State rows and pastes them into the issue** (they hold no address or MAC; PTH2's rule takes them as extra samples, V41). **The gap ends** | C3's and C2's way back |
| C5 | WS | Old lines disabled, new lines added on our events where the owner had any; File ▸ Refresh Navigators | re-enable; names back |
| C6 | a later sitting | Delete the old lines, then the stock device; backup | load C0's backup |

**Step ids.** C0 to C6 here are the cutover's steps. §11.5's hardware session has
its own C0 to C14 (there C0 is PTH1, C4 is H15, H23 and H24, C13 is the dress
rehearsal), and other documents cite both lists. A reference to either says which:
"cutover C4" is this table's, "session C4" is §11.5's, and where a sentence gives
only a section ("§9.2 C4", "§11.5's C13") the section names the list.

### 9.3 The way back after a release

Restore the stock device's three values, its HDMI binding and the room's
end point; re-enable the old lines; clear our device's address (with no
address it sends nothing, `EC` N5) or delete it. Before 1.0 the prerelease
notes already promise this (`.github/prerelease-notes.md`: the way back is
AWOL's own driver).

### 9.4 What the manual says

A chapter "Replacing AWOL's driver": why both cannot run at once (the one
PJLink thread), the order above in dealer words, the way back, that
`<replaces>` is not used on purpose, and that deleting and re-adding our
device loses its bindings and programming (`EC` L8).

---

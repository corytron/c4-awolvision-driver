# v1 contract: the Composer surface

> Part of the v1 contract; the entry point, the decision index and the file map are in [`v1-design.md`](v1-design.md). Section and decision numbers are the contract's; history is in [`archive/v1-design-history.md`](archive/v1-design-history.md).

## 10. Composer surface

Times are the controller's local `hh:mm`. Texts are `texts.lua`'s; specs
compare them exactly. Addresses and MACs below are placeholders. **Amended
2026-12-03 (V66):** §10.6 holds the texts the amendments add or change; where a
row there names a row here it replaces it. The new texts live in
`texts_timing.lua`, `texts_address.lua` and `texts_audio.lua`; every placeholder
has a field in `FIELDS` and the texts spec walks every template to prove it.

### 10.1 Status (one line; the first that applies)

| When | Text |
| --- | --- |
| OS older than 3.3.0 | `Needs controller OS 3.3.0 or later` (also in Driver Version) |
| no address | `No address: identify the projector under Connections ▸ Network` (**replaced 2026-12-03 by the rows of §10.6**, which separate armed, stopped and the switch Off) |
| identity held | `10.0.2.160 answers as another device: no command is sent (reads continue)` |
| another AWOL line | `Another AWOL projector line answers at 10.0.2.160: this driver controls the LTV series` |
| UNKNOWN | `Reading the projector at 10.0.2.160…` |
| WAKING | `Waking the projector (35 s)` |
| BOOTING | `Projector starting (12 s)` |
| ON | `On, HDMI 1` · `On, Android home or app` · `On, other source` · `On, input not read` |
| SHUTTING_DOWN | `Turning off (8 s)` · with a pending `ON`: `Turning off; will wake again` · the Off waiting for PJLink or 4660 (#124): `Turning off; projector not ready` |
| ON, a Control4 Off waiting for PJLink (#124) | `On, HDMI 1; Off awaits PJLink`, in place of the degradation below |
| OFF | `Off since 21:14` (after a failed wake too: the failure is in Last Action and Attention) |
| UNREACHABLE | `Not answering as a projector at 10.0.2.160 since 14:02` |
| a degradation while on | the state, then ` (PJLink busy)`, ` (PJLink switched off)`, ` (PJLink password needed)` |

### 10.2 Last Action

`hh:mm <what>: <outcome>[ in <n> s][ (<detail>)]`, every record with its
time, actions included. Durations: tenths under 10 s (`2.1 s`, `7 s`), whole
seconds from 10 s (`41 s`) (`texts.seconds`). The outcomes and their standard
details:

| Record | Text |
| --- | --- |
| on, landed | `21:02 On: landed in 41 s (HDMI 1 confirmed)` · without an input: `21:02 On: landed in 41 s` |
| on, already on | `21:02 On: already on` · with an input: `21:02 On: already on (HDMI 1 confirmed)` |
| on, accepted | `21:02 On: accepted in 41 s (HDMI 1 not confirmed: PJLink held by another system)` |
| on, failed (no answer) | `21:02 On: failed: no answer 120 s after Wake-on-LAN (Wake-on-LAN off in the projector's menu, power, cable, another network segment, or it was shut down fully)` |
| on, failed (input) | `21:02 On: the projector is on, HDMI 1 not confirmed after 3 tries (Android home in front?)` · `… (the projector shows another source)` · `21:02 On: the projector is on, HDMI 1 failed: <phrase>` |
| on, failed (other) | `21:02 On: failed: <phrase>` |
| on, refused | `21:02 On: not sent: the projector's MAC is not known yet` · `…: no address` · `…: another device answers at the address` |
| on, guarded | `21:02 On at Director start: not acted on (a restart must not switch the projector on)` |
| on, dropped | `21:00 On: dropped (interrupted by a Director start)` |
| on, superseded | `21:02 On cancelled by Off` |
| off, landed | `21:06 Off: landed in 38 s` · with the confirming OK pressed (V68) the detail says so, and the off lands sooner: `21:06 Off: landed in 20 s (OK pressed on the projector's power-off screen)`; an off whose OK was not pressed has no such detail (the reason is `ok_why` in the record). The time is the confirmation of silence, not the moment the unit went dark: about 6 s after the command with the OK, 23 s without it, plus the refused connections that follow (about 5 s, not silence) and `CONFIRM_SILENCE_MS`; on the shared fake with the unit's timings the record reads 20 s with the OK and 38 s without |
| off, already off | `21:06 Off: already off` |
| off, failed | `21:06 Off: failed: still answering 60 s after the standby; not repeated (a second press could turn it back on)` · `21:06 Off: failed: still answering 60 s after the shutdown; not repeated` |
| off, no fresh answer | `21:06 Off: failed: the projector gave no answer to confirm it is on (PJLink held by another system); the standby was not sent` · `…; the shutdown was not sent` |
| off, failed (other), refused | `21:06 Off: failed: <phrase>` · `21:06 Off: not sent: <phrase>` |
| off, superseded | `21:06 Off cancelled by On` |
| input, landed | `21:05 HDMI 1: landed in 2.1 s` |
| input, accepted | `21:05 HDMI 1: accepted by the projector, not confirmed (PJLink held by another system)` |
| input, failed | `21:05 HDMI 1: failed: not confirmed after 3 tries (Android home in front?)` · `21:05 HDMI 1: failed: <phrase>` |
| input, refused | `21:05 Not switched: no input 1005 on this projector` · `21:05 Not switched: the command named no input` · `21:05 HDMI 1: not sent: <phrase>` |
| input, superseded | `21:05 HDMI 1: cancelled (a later input replaced it)` |
| blank, landed | `21:07 Picture blank On: landed (the projector stores On)` |
| blank, Toggle | `21:07 Picture blank Toggle: landed (the projector stores On)` · `21:07 Picture blank Toggle: failed (the stored value could not be read)` |
| blank, accepted | `21:07 Picture blank On: accepted, not confirmed (PJLink held by another system)` |
| blank, failed | `21:07 Picture blank On: failed (the projector stores Off after one re-send)` · `21:07 Picture blank On: failed (the projector does not answer on the network)` (while off) · `21:07 Picture blank On: failed (PJLink held by another system)` |
| blank, refused, superseded | `21:07 Picture blank On: not sent (<phrase>)` · `21:07 Picture blank On: cancelled (a later command replaced it)` |
| key, accepted | `21:08 Key OK: accepted` |
| key, dropped or refused | `21:08 Key Up: dropped (another key was still in flight)` · `21:08 Key Up: not sent (the projector is off)` · `21:08 Key OK: not sent (the projector is starting)` |
| key, late | `21:08 Key OK: no answer in 5 s: it may have been pressed; not repeated` |
| key, failed | `21:08 Key Home: failed (PJLink held by another system)` |
| key, held | `21:08 Key Up held: 6 presses accepted (released)` · `21:08 Key Up held: 1 press accepted (released)` · `… (stopped at the hold limit)` · `… (another key was pressed)` |
| key, superseded | `21:08 Key Up: cancelled (a later key replaced it)` |
| unsupported | `21:09 Not supported by the projector: PULSE_ASPECT_RATIO` · `21:09 Not supported by the projector: the room's receiver or soundbar controls volume` · `21:09 Not supported: choose an input` |
| outside | `19:02 Turned on outside Control4` · `19:02 Turned on outside Control4 (found on at the start, after being off)` · `19:02 Turned on outside Control4 (answering again)` · `21:14 Turned off outside Control4 (remote, timer or power)` · `21:14 Turned off outside Control4 (found off at the start, after being on)` · `21:14 Turned off outside Control4 (not answering: remote, timer, power or network)` |
| start | `21:00 Director started; projector off` · `21:00 Updated to build 41; projector on, HDMI 1` · `21:00 Updated to build 41; projector off (an interrupted On resumes)` · `21:00 Added; projector not read yet` · `21:00 Started; projector not answering` |
| Test Connection | `21:10 Test Connection: PJLink answers (0.1 s), 4660 answers, MAC …:53:01 (same), firmware V1.00.1A.20250506`; the PJLink part may read `PJLink busy (another system)`, `PJLink not tried (resting after busy answers)`, `PJLink asks for a password`, `PJLink password refused`, `PJLink not answering as PJLink`, `PJLink refused`, `PJLink not answering`, `PJLink switched off`, `PJLink not tried`, `PJLink not usable now`; the 4660 part `4660 refused`, `4660 not answering`, `4660 not tried`, `4660 not responding`, `4660 not usable now`; the MAC part `MAC not known`, or a verdict `(learned)`, `(not verified: no ARP entry)`, `(another device)`, `(not checked)` |
| other actions | `21:10 Find Projector: 1 answer` · `21:10 Find Projector: 2 answers` · `21:10 Find Projector: no answers in 5 s` · `21:10 Use This Projector: now …:53:02 (was …:53:01; Use Previous Projector undoes it)` · `21:10 Use This Projector: still …:53:01 (the same projector answers)` · `21:10 Use Previous Projector: now …:53:01 (was …:53:02)` · `21:10 <action>: not done (<phrase>)` |
| Debug Mode | `05:00 Debug Mode turned itself off after 8 hours` |

`<phrase>` is the reason's phrase from `texts_reasons.lua` (for example
`pjlink_held` "PJLink held by another system", `pjlink_slow` "PJLink held by
another system (no greeting yet)", `unreachable` "the projector does not answer
on the network", `no_reply` "no answer from the projector"); a record with no
known phrase ends "(no detail)".
### 10.3 Attention (one item per line, joined by ` · `; `None` when empty)

| Item | Text | Clears when |
| --- | --- | --- |
| PJLink switched off | `PJLink is switched off on the projector: switch it on in Settings ▸ General ▸ PJLink (laser blank, Home and every read-back need it)` | PJLink answers |
| password needed | `The projector asks for a PJLink password: enter it in PJLink Password` | the property changes and PJLink answers |
| password refused | `The PJLink password was refused: correct PJLink Password, or clear the password in the projector's PJLink menu` | as above |
| PJLink held | `The projector's PJLink port is held by another system (AWOL's driver, Home Assistant or a scanner?); commands use its second port meanwhile` | PJLink answers twice |
| hung | `The projector's software is not responding; AWOL's manual says to unplug it for a minute` | an answer |
| another device | `Another device answers at 10.0.2.160 (MAC …:53:02, not …:53:01): if the projector was replaced, Use This Projector; else correct the address` | a click, or the right device answers |
| moved | `The projector now answers at 10.0.2.161: type that address in Connections ▸ Network (and reserve it in the router)` | the address changes. **Rewritten 2026-12-03 (§10.6):** it now means announced, not verified, held back. |
| settings reset | `The projector's settings look reset (firmware V1.00.1A.20250506 → <new>): switch PJLink on, set its PJLink remote IP to 10.0.2.10, check Wake-on-LAN, Default Source and CEC` | PJLink answers and a datagram arrives, or a click on Test Connection |
| wake failed | `Wake-on-LAN got no answer: check Settings ▸ Network ▸ WOL, the projector's power and its cable` | a wake succeeds |
| no MAC | `Switch the projector on once with its remote so the driver learns its MAC, or type its wired MAC in MAC Address Override` | a MAC |
| other segment | `The projector is on another network segment: Wake-on-LAN cannot reach it unless the router relays it` | ARP has an entry |
| Wi-Fi | `The projector seems to be on Wi-Fi: Wake-on-LAN is not confirmed there; use its wired network` | ARP shows the wired MAC |
| notifications | `Instant updates off: set the projector's PJLink remote IP to 10.0.2.10` | a datagram arrives |
| UDP port taken | `Instant updates off: another driver holds UDP 4352 on this controller` | the bind succeeds. **Changed 2026-12-03 (§10.6).** |
| controller moved | `This controller is now 10.0.2.10: set the projector's PJLink remote IP to it` | a datagram arrives |
| an item this driver does not describe | `Something needs attention that this driver does not describe: see the Lua log` | its cause clears |

### 10.4 The other rows

| Row | Examples |
| --- | --- |
| Power State | the words of §3.5 |
| Current Input | `HDMI 1 (since 21:05)` · `Android home or app (since 21:07)` · `Other source` · `Unknown` |
| Picture | `Shown (set 21:02)` · `Shown` · `Blanked by Control4 at 21:02` · `Stored by the projector as blanked; not set by this driver` · `Not read` |
| Control Ports | `PJLink: answering · 4660: answering · UDP 4352: listening (last 21:02)` · PJLink or 4660 `not tried yet`, `busy (another system, 28 s)` (PJLink), `switched off`, `password needed`, `password refused`, `answers, but not as PJLink`, `refused`, `not answering`, `not responding` (4660) · UDP 4352 `held by another driver`, `switched off (polling only)`, `not listening`, `off` |
| Projector | `LTV-3500Pro, firmware V1.00.1A.20250506, name AWOL` · `Not read yet` |
| Projector Address | `10.0.2.160` (**amended 2026-12-03, §10.6:** the flags of AF28 follow the address) |
| MAC Address | `00:00:5e:00:53:01 (learned 2026-12-03 from the controller's ARP table)` · `… (learned 2026-12-03 from the projector's own report)` · `… (accepted 2026-12-03 with Use This Projector)` · `… (typed in MAC Address Override)` · `… (from the saved project)` · `Not known yet` · on a mismatch: `stored …:53:01 · ARP …:53:02 · projector reports …:53:02` (`none`, `nothing` when absent) |
| Found Projectors | `10.0.2.160 00:00:5e:00:53:01 (this projector) · 10.0.2.162 00:00:5e:00:53:02` · `No answers in 5 s` |
| Inputs | `HDMI 1: AV Receiver · HDMI 2: nothing bound · HDMI 3: nothing bound · AV In: nothing bound` |
| Driver Version | `41` · `41-dev` · `41: needs controller OS 3.3.0 or later` |

### 10.5 Debug Mode and the Documentation tab

**Debug Mode** `Off` (default) or `On`; On logs debug lines (every exchange
with its outcome and times, never the password or a digest, MACs shortened)
and turns itself Off after `DEBUG_HOURS`, with Last Action `Debug Mode
turned itself off after 8 hours`.

**The Documentation tab** (`src/awol_ltv3500/www/documentation.html`,
rendered with `CHANGELOG.md` at the bottom by `tools/build.sh`):

1. What the driver does, and what it does not (picture presets, apps; volume
   and mute only if the audio frame ships); an independent driver, not AWOL's; it
   speaks the PJLink protocol.
2. Setting up the projector: wired Ethernet; Settings ▸ Network ▸ WOL on;
   Settings ▸ General ▸ PJLink on, its remote IP set to the controller, no
   password unless wanted; **Default Source set to the input the room uses**, so
   the projector comes up on it and the driver usually has no input to send;
   CEC off; sleep and auto-off timers off (Control4 owns power); a DHCP
   reservation, recommended and no longer required (the driver finds and follows
   the projector).
3. Adding it in Composer: the Network page, Test Connection, learning the MAC;
   the driver looks for the projector by itself when it is the project's only
   device, and typing the address is the other way (the faster one beside an
   armed stock device or with several devices); Find Projector, Use This Address
   and the switch Find And Follow Address; clearing the address stops the
   search.
4. Wiring examples: behind a receiver (the house), sources on the projector
   with a soundbar on its outputs (**only if audio ships:** the step "set the
   room's Audio End Point back to the soundbar if Composer chose the projector").
5. Replacing AWOL's driver (§9.4).
6. What "landed" means, Last Action and Attention.
7. Properties (the two delays among them), actions, events, variables,
   conditionals, commands; a **Sequencing** paragraph (what the two delays hold
   and do not hold; Powered On and Input Changed as hooks; how to read
   Power-On Timing; `PENDING PTK1, PTK2` until the checks have run); a note that a
   Loop on Power State can run for minutes.
8. Troubleshooting: each Attention item and what to do.
9. Limits: power state from reachability only; laser blank shown as set; keys
   accepted, not confirmed; one UDP listener per controller, shared between the
   devices of this driver; discovery on the controller's own /24 only; a
   projector is found only while it is on with PJLink switched on; automatic
   finding and following only on controller software that has been checked; a
   house with more than one projector (power on every one, or type the
   address); why an `ON` right after a Director start does not wake the
   projector, in plain words; "Off" means not answering.
10. The changelog.

**Amended 2026-12-03 (V66):** `documentation.html` is rewritten **once** for all
four contracts: the five places that went stale (a fixed address, the "moved"
Attention row, "the address is not followed", the `ON` at the first answer pending
Q1, the icon pending Q11), the two properties, the Sequencing paragraph, the
Default Source step, the address sections and the limits above. (V58's permission to name the film prop the icon resembled is withdrawn with the pixel art: the manual
names no film.)

### 10.6 Texts added or changed on 2026-12-03

Sources: power-timing §6 and §10.5, address-follow §12.5, av-compliance §5.4 and
§5.5. Each row replaces or extends the row of §10.1 to §10.4 it names. Every
`{placeholder}` has a field in `FIELDS` (`was`, `why`, `n`, `time`, `typed` are
new) and a placeholder without a field renders `?` instead of raising.

**Status** (§10.1; the first row that applies; these replace the single `no
address` row and add the others):

| When | Text |
| --- | --- |
| no address, armed, nothing found yet | `No address yet: looking for the projector on the network` |
| armed, the last search found none | `No address yet: no projector answered at 21:02 (it answers only while on, with PJLink switched on); searching again at 21:17` |
| armed, a candidate could not be checked | `No address yet: a projector answered at 10.0.2.160 but could not be checked (PJLink busy); trying again at 21:05` |
| armed, a candidate checked too often | `No address yet: a projector at 10.0.2.160 was checked too often this hour; next try at 22:05` |
| armed, a candidate asks for a password | `No address yet: a projector at 10.0.2.162 asks for a PJLink password and was not checked: type the address of this device's projector` |
| armed, several eligible | `No address: 2 projectors answered; type the address of this one (see Found Projectors)` |
| armed, the only one found is claimed | `No address: the only projector found is controlled by device 1204 (Example Room)` |
| armed, one eligible, not adopted by itself | `No address: a projector answered at 10.0.2.160 (LTV-3500Pro) but this driver does not pick it by itself ({why}); click Use This Address, or type the address`; `{why}` is `other devices of this driver exist`, `automatic address finding is off on this controller software (4.0.1) until it has been checked here`, or `another projector asked for a password` |
| armed, the one found is not eligible | `No address: a projector answered at 10.0.2.162 but is not an LTV-3500 Pro (LTV-2500); type its address to use it` · `…is outside this controller's network; type its address under Connections ▸ Network` |
| armed, nothing can be heard | `No address: type the projector's address under Connections ▸ Network (searching needs UDP 4352, which another driver holds)` |
| stopped, or the switch Off, no address | `No address: identify the projector under Connections ▸ Network` |
| a follow under way | `Moving to 10.0.2.161: checking that it is the same projector` |
| not answering, address changed and pending | `Not answering as a projector at 10.0.2.160 since 14:02 (the address was changed at 21:02; not moved automatically)` |
| BOOTING, a hold pending | `Projector starting (12 s); Control4 told it is on at 21:02:18` |
| ON, a hold pending | `On, Android home or app; Control4 told it is on at 21:02:18` |

**Last Action** (§10.2). The first five rows are **address records** (`cmd =
"address"`, written by `surface:address_outcome`; not command outcomes, outside AC1
and AC10, no event). The Use This Address row is an **action's** record (`cmd =
"action"`, counted like every action):

| Record | Text |
| --- | --- |
| adopted | `21:02 Found the projector at 10.0.2.160 (MAC …:53:01; it was the only one that answered) and set the address` |
| followed | `21:02 Followed the projector from 10.0.2.160 to 10.0.2.161 (MAC …:53:01)` |
| undone | `21:02 Not followed to 10.0.2.161: the controller's ARP table does not show the projector there; the address is 10.0.2.160 again` |
| dealer's edit | `21:02 Address changed to 10.0.2.162 (not moved automatically until the projector answers there)` |
| adopted MAC forgotten | `21:02 Address changed to 10.0.2.161: the projector found earlier (MAC …:53:01) had not been used yet, so it was forgotten` |
| Use This Address (an action) | `21:02 Use This Address: now 10.0.2.161 (was 10.0.2.160)` · `21:02 Use This Address: not done (nothing to use: run Find Projector)` · `…(the projector found is another unit: type its address and use Use This Projector)` · `…(device 1204 uses that address)` · `…(that answer is older than 10 min: run Find Projector again)` · `…(the address could not be written on this controller)` |

Power-on records:

| Record | Text |
| --- | --- |
| on, landed, after a delay | `21:02 On: landed in 48 s (HDMI 2 confirmed; Control4 told after the 20 s Power On Delay)` |
| on, input reverted | `21:02 On: the projector is on, HDMI 2 did not stay: it switched to Android home or app (not switched back; its Default Source, or someone's remote?)` |
| on, input failed | as §10.2; the count reads the sets made (up to 12) |

Audio records (only with `AUDIO_FRAME` true; the wording is `texts_audio.lua`'s,
the content is the review's):

| Record | Text |
| --- | --- |
| volume run | `21:07 Volume: 7 steps up accepted` · `21:07 Volume: 1 step down accepted` (a ramp the same, with its count) |
| mute, discrete | `21:02 Mute on: accepted (the projector stored it; the sound is not read)` · `21:02 Mute off: accepted (the projector stored it; the sound is not read)` |
| mute, toggle | `21:02 Mute toggle: accepted, not confirmed` |
| level, tone | `21:09 Not supported: the projector sets volume in steps only` |
| Toggle of the laser from an unknown state | `21:07 Picture blank Toggle: not sent (the laser state is not known: choose Blank On or Off)` |

**Attention** (§10.3; `moved` is rewritten, six items are new or changed):

| Item | Text | Clears when |
| --- | --- | --- |
| `moved` | `The projector announced itself at {address}, not at {was}: {why}. Click Use This Address, or type it in Connections ▸ Network (and reserve it in the router)`; `{why}` is `Find And Follow Address is Off`, `automatic following is off on this controller software`, `the address was changed to {typed} at {time}`, `it is outside this network's /24` or `it has moved {n} times in an hour` | the address changes, or the projector answers at the bound address again |
| `several_found` | `{n} projectors answered the search: type the address of this device's under Connections ▸ Network, or its wired MAC in MAC Address Override` | an address is set, or one answer remains |
| `flapping` | `The projector moved {n} times in an hour: not following until {time}. Reserve an address for it in the router, or click Use This Address` | the guard clears, or a click |
| `follow_failed` | `{address} answered as a projector but the controller's ARP table does not show it there (MAC {seen}): not followed` | `REJECT_MS` passes, or the address changes |
| `other_unit` | `Another LTV answers at {address} (MAC {seen}, not {stored}): if it replaces this projector, type its address and click Use This Projector` | it stops answering, or the MAC in use changes |
| `wifi_offer` | `A projector answers at {address} from a different network interface (MAC {seen}); Wake-on-LAN is not confirmed there. If it is this projector, click Use This Address` | it stops answering, or the address changes |
| `udp_taken` (changed) | `Instant updates and automatic address finding are off: another driver holds UDP 4352 on this controller` | the bind succeeds, or the device is receiving through the hub |

**The other rows** (§10.4):

| Row | Text |
| --- | --- |
| Projector Address | `10.0.2.160` · `10.0.2.160 (not moved automatically)` (a pending address) · `none` (armed) · `none (stopped)` |
| Found Projectors | `10.0.2.160 00:00:5e:00:53:01 (this projector) · 10.0.2.162 00:00:5e:00:53:02 (LTV-3500Pro, not used) · 10.0.2.161 … (used by device 1204) · 10.0.2.170 … (not an AWOL LTV)`; the classes are this projector, used by device N, LTV-3500Pro not used, another unit, another LTV model, not an AWOL LTV, outside this network, PJLink busy, password set, not answering on TCP; `No answers in 5 s` as v1 |
| Control Ports (the UDP part) | `UDP 4352: listening (hub for 2 devices; last 21:02)` · `UDP 4352: via device 1204 (last 21:02)` · `UDP 4352: held by another driver` |
| Power-On Timing | `No power-on seen since the driver started` (the none text, written at every late init) · `21:02 from Wake-on-LAN: port answers 8 s · PJLink 9 s · ready 13 s · HDMI 2 landed 16 s · Control4 told 18 s · TV app 19 s` (only the stages reached; a stage that did not come says so: `TV app not seen`, `HDMI 2 not confirmed`, `HDMI 2 landed 16 s, then Android home or app (not switched back)`) · a boot the driver did not start: `19:02 from the first answer (turned on outside Control4): PJLink 1 s · ready 6 s · Control4 told 1 s`, with no input stage; rewritten as each stage is reached |

---

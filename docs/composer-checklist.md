# Composer checklist

What only Composer, a Navigator, a Control4 remote or the projector itself
can show, as steps for the owner and the Windows session
([`composer-remote.md`](composer-remote.md)); each step is also a brief for
that session. A **Done** line under a step says when it was checked on the
house and what it showed, in the words of that day; **Open** means it has
not been checked yet. Step numbers never change once written, because
issues and Discussions cite them. What runs on the house and what is open
overall is [`status.md`](status.md); the engineering record behind each
result is [`design.md`](design.md).

**Written from the v1 contract (2026-12-02, #10).** Section A holds the
steps every driver needs; sections B to H are the projector's, with the
property names, action names and exact texts of the contract
([`v1-design.md`](v1-design.md), sections 3 and 10) and of the
Documentation tab
([`documentation.html`](../src/awol_ltv3500/www/documentation.html)).
No build of v1 has been installed yet, so every step is **Open**. A step
marked **pending** expects the contract's default and names the hardware
or Composer check that may change it
([`v1-design.md`](archive/v1-design-history.md#115-the-hardware-session-of-2026-12-03)).

**Amended 2026-12-03** for the amendments of the contract (power-on timing,
#24; address finding and following, #25; audio, built dormant, #26; the
device icon, #27): steps 3, 4, 6, 7, 8, 12, 20, 26 and 32 gain what the
amendments change, and **section I** (steps 38 to 48) holds the new ones. No step
number moved. Steps that need the VM's fake projector say so; the others
are for the house's projector, with the room free.

**Settling pass, 2026-12-03 (v1 V68).** The hardware session of that day ran from the VM, not in
Composer ([`v1-design.md`](archive/v1-design-history.md#115-the-hardware-session-of-2026-12-03), "Results"): it measured the
projector's timings and settled some expectations marked pending below. No step has been run in Composer, no
build is installed and every step is still **Open**. What changed in the steps: 3 and 42 (the icon is a grey
figure of the projector itself), 12 (the measured times), 13 (the off is confirmed with one OK: the projector is dark about 6 s after the key, Control4 reports it at about 20 s),
17 and 18 (H23 and G1 in part), 25 (2 minutes), 40 and 41 (PTH2 ran), and a new step 49 (the confirming OK).

**Amended 2026-12-04 for release 2.0** ([`projector-driver-design.md`](projector-driver-design.md), #42, #43, #40). From 2.0 the driver is a new
package, `awol_ltv3500.c4z`, "AWOL Vision LTV-3500 Pro Projector (community)", on the `projector` proxy; 1.0's
`awol_projector.c4z` (`tv`) gets no further build, and a 1.0 device moves by a cutover, never by an update.
Steps 1, 3 and 42 name the new package, and **section J** (steps 50 to 63) holds the house cutover from the
1.0 device (the contract's §7, C0 to C9) and the beta's checks B1 to B4 (its §9), which replace K12 and K17
for this package. No step number moved.

**Amended 2026-12-04 for 2.0 beta 2** ([`projector-driver-design.md`](projector-driver-design.md) §10, #47, #48, #50).
Section J ran on 2026-12-04 (Discussion #49): B1 and B3 passed, B4 could not run. Its steps 51 and 54 now quote
the texts beta 2 writes, which name a 1.0 device by its package and no longer depend on Director reporting its
address. Step 15 says what an Off during a power-on shows (#47), step 17 that the `Inputs` row follows a change of
connections (#48), and the new **section K** (steps 64 to 68) is beta 2's update in place and its checks.

**Amended 2026-12-05 for 2.0 beta 3** ([`projector-driver-design.md`](projector-driver-design.md) §11, #55, #52).
Beta 3 shortens every read-only row to fit Composer's field (G3). Steps 4, 5, 23, 47, 51, 54, 56 and 59 now quote
beta 3's texts word for word (`Control Ports` ends `UDP: listening`, `UDP: left to <id>` or `UDP: held (family?)`;
a 1.0 device is `1.0 device <id>`), with the earlier wording beside them where a sitting may meet it; the other
steps still quote the texts of the day they were written, and where they differ the driver's texts
(`src/awol_ltv3500/projector/texts*.lua`) and the manual's tables are right. The new **section L** (step 69) runs
K14's variant on the controller, which #55 waits on (G1).

**Amended 2026-12-05 for 2.0 beta 4** ([`projector-driver-design.md`](projector-driver-design.md) §12, #61, #55).
Beta 4 shortens every property value to 40 characters, to fit a Composer window 1280 px wide (H4), and renames
three properties of the 2.0 device: `MAC Address Override` is `MAC Override`, `Find And Follow Address` is `Follow
Address`, `Input Switch Delay (s)` is `Input Delay (s)` (H5; a 1.0 device keeps its own labels, so step 50 records
those). Steps 51, 54, 56 and 59 now quote beta 4's texts and labels, with beta 3's beside them; the other steps
still quote the texts of the day they were written, and the driver's texts and the manual's tables are right. The
new **section M** (steps 70 to 73) is beta 4's update in place: the rows at 1280 px, the carried values and the log
lines.

**Amended 2026-12-06 for 2.0 beta 5** ([`hdmi-audio-design.md`](hdmi-audio-design.md), #68, the owner's decision). Beta 5 removes the
device's three HDMI audio inputs (3000 to 3002: an HDMI input carries the picture and the sound) and lowers
`audio_consumer_count` from 4 to 1, so its install is an update in place that changes `<capabilities>` and needs
the owner's reboot from System Manager. The new **section N** (steps 75 to 77) reads the device's Connections
before and after it.

**Amended 2026-12-06 for release 2.0** (#75). The owner: "lets drop #55 and 66 and ship it". #55 is closed as
not planned, so **step 69 (K14's variant) is optional**: no release waits on it, and #55's cause stays assumed
until someone runs it. The steps of sections J, M and N that the house's rounds read now carry **Done** lines,
from the Discussions that reported them (#49, #67, #69, #73, #74), in their words; a step those rounds did not
read stays **Open**. No step number moved.

**Amended 2026-12-06 for 2.0 beta 6** ([`follow-enable-design.md`](follow-enable-design.md), #77, the owner's "Turn it
on, then ship"). Beta 6 switches automatic address finding and following on, on controller OS 3.4.3, which
Round 1's probe checks measured on 2026-12-06 (every check passed: the contract's §4.2 row 1, Discussion #80), with
no frame change: an update in place and no reboot. The new **section O** (steps 78 to 85) is its
install (Round 2) and the owner's test of a real address change (Round 3), as the contract's §5 writes them. Steps
43 to 47 (the dev-loop check) **cannot run on this house** (the contract's R-d): Round 3 on the house device stands
in for them. No step number moved.

## Before you start

- **Release builds.** A release reaches the house from GitHub
  ([`release-checklist.md`](release-checklist.md#deploy-to-the-house)):
  `tools/deploy.py start` writes the brief, and the Windows session
  downloads the package of the release from its GitHub URL (checksum
  checked) and installs it (step 1). A development build goes on the house
  only when the developer asks for a test (its `Driver Version` ends in
  `-dev`), and a release replaces it afterwards.
- **Capability changes need a reboot.** If an install makes Composer ask
  "Restart Director?", answer Yes, but it does not restart Director: the
  device keeps its old capabilities until you reboot the controller from
  System Manager (Tools > System Manager; it runs elevated, so only you can
  operate it). Then choose File » Refresh Navigators. Builds that change
  only Lua or connections take effect at once. Composer has no "Restart
  Director" command of its own.
- **Logs.** A device's Lua output is in its **Lua** tab in Composer. When a
  step asks for it, set that device's `Debug Mode` to On first and back to
  Off afterwards. A release build ships nothing to the VM; a development
  build ships its log to the dev server ([`dev-loop.md`](dev-loop.md)).
- **The projector is the house's.** A step that switches it (power, input,
  a key, blanking the picture) runs only when you have said the room is
  free, and ends with the projector as it was found.
- A quoted property or result text is the exact text to expect; `<…>`
  stands for a value that varies, or for a text the v1 contract has not
  written yet. Where a step does not quote, paste what you see.

The house on 2026-12-02 ([`status.md`](status.md)): the projector on AWOL's
own Control4 driver, and nothing of this driver installed. Since 2026-12-03 it
runs release 1.0, build 40, one device of `awol_projector.c4z` (Discussion
#41), and AWOL's device stays in the project, switched off.

## A. Install and update

1. Driver » "Add or Update Driver or Agent…", select the release's package
   (`awol_ltv3500.c4z` from 2.0 on; 1.0's was `awol_projector.c4z`, another
   driver, never applied to a device of the other: section J), Open. For an
   update, expect "Update Succeeded: Drivers or agents were successfully
   updated: awol_ltv3500.c4z" (the text Composer
   Pro 3.4.2 shows for the owner's other drivers), and within a minute every
   device of this driver showing the new `Driver Version`; what Composer
   shows for the first install is recorded at the first install. A
   right-click "Update Driver" is only for reloading the same version
   ("Versions are equal. Do you want to overwrite…?").
   - **Open.**
2. The update is **in place**. Never delete and re-add the device: a
   re-added device has a new device id and an empty store, and its
   connections and every programming line that names it are gone. Expect
   the device's properties to read as before the update, `Debug Mode`
   unchanged.
   - **If Composer asked "Restart Director?"**: reboot the controller as
     described under "Before you start", wait until Composer has Director
     again, choose File » Refresh Navigators, then check this step again.
   - **Open.**

## B. Adding the projector

Before the cutover (section H) these steps run with AWOL's device disarmed
for the sitting (step 33), or they measure AWOL's driver rather than this
one: while AWOL's device holds the PJLink port, expect `PJLink: busy …` in
`Control Ports` and the "PJLink held" item in `Attention`.

3. **Find and add the device.** In System Design, Items ▸ Search,
   `LTV-3500`. Expect **AWOL Vision LTV-3500 Pro (community)**,
   manufacturer AWOL Vision, model "LTV-3500 Pro (community driver, local
   network)", listed apart from AWOL's own "AWOL Projector". Double-click it
   into the room (Example Room in the cutover, step 32). Expect the device
   named "AWOL LTV-3500 Pro" and showing its own icon, a grey figure of the projector (step 42);
   `Status` `No address yet: looking for the projector on the network` when
   no address was ever set on the device and `Find And Follow Address` is
   `On` (step 43), otherwise `No address: identify the projector under
   Connections ▸ Network`; `Power State` `Unknown`; no `[ERROR]` in its Lua
   tab; nothing that changes the projector sent (the Lua output with Debug
   Mode On shows at most a search and identity reads, which are reads
   only). At the cutover (step 32) the address is typed all the same: the
   driver may already have searched before it is typed, and that search and
   its identity reads do reach the house projector; a typed address always
   wins, and a MAC the driver adopted that no command relied on is
   forgotten (address-follow AF4); and with AWOL's device armed the
   driver's own checks are slow (v1 section 9.2 C1). Read the room's end
   points at once and record whether Composer made the new device the Video
   End Point (K6); set them back if it did. *(2026-12-04: from 2.0 expect
   **AWOL Vision LTV-3500 Pro Projector (community)**, a projector-type
   device, listed apart from 1.0's "AWOL Vision LTV-3500 Pro (community)";
   how Composer lists, tags and draws it is step 60, B1. K12 did not run.)*
   - **Open.**
4. **Type the address.** Connections ▸ Network: the device's "Projector
   Network" row. Record Composer's exact wording for entering an address
   (the Documentation tab's section 3 is corrected to it). Enter
   `10.0.2.160` (or, for a device that looked by itself, read what it set:
   `Last Action` `<hh:mm> Projector found at 10.0.2.160 (…:53:01): address
   set`, step 43; beta 2 read `Found the projector at …`). Expect
   within seconds `Status` `Reading the projector at
   10.0.2.160…`, then the state (`On, HDMI <n>` or `Off since <hh:mm>`);
   `Projector Address` `10.0.2.160`; `Projector` `LTV-3500Pro, firmware
   V1.00.1A.20250506, name <the projector's name>`; `Control Ports`
   `PJLink: answering · 4660: answering · UDP: listening, <hh:mm>` (beta
   3's words; `UDP: listening` until the first message; **pending K9** for
   the last part); the row's network status online in Network Tools. The
   projector does not change.
   - **Open.**
5. **The MAC is learned.** With the projector on: `MAC Address`
   `00:00:5e:00:53:01 (learned <date> from the controller's ARP)`.
   If it was off at step 4: `Attention` `MAC unknown: switch it on by
   remote, or fill MAC Address Override` until the owner switches it on
   with its remote (room free), then the learned text. Then Actions ▸
   **Test Connection**: `Last Action` `<hh:mm> Test: PJLink ok <n> s, 4660
   answering, MAC same` (beta 3's words; the firmware is on the `Projector`
   row; a port that reads `resting` or `unusable` is explained in the
   manual's section 3, step 7: run the test again); the projector does not
   change.
   - **Open.**
6. **Find Projector.** Actions ▸ **Find Projector**: within 5 s `Found
   Projectors` `10.0.2.160 00:00:5e:00:53:01 (this projector)` (each answer
   with its class: this projector, used by device N, LTV-3500Pro not used,
   another unit, another LTV model, not an AWOL LTV, outside this network,
   PJLink busy, password set, not answering on TCP) and `Last Action` `<hh:mm>
   Find Projector: 1 answer`; the address on the Network tab unchanged. (The
   search is a broadcast every PJLink projector on the segment answers: a
   read.)
   - **Open.**

## C. Properties, actions and programming

7. **The Properties page**, in this order: `Driver Version` (the build),
   `Debug Mode` (`Off`), `Status`, `Last Action`, `Attention` (`None`
   once steps 4 and 5 are done), `Power State`, `Current Input` (`HDMI <n>
   (since <hh:mm>)`, or `Unknown` when it could not be read, with the
   reason in `Last Action`), `Picture` (`Not read` before the first read),
   `Control Ports`, `Projector` (`Not read yet` before the first answer),
   `Projector Address`, `MAC Address` (`Not known yet` before the first
   answer), `MAC Address
   Override` (empty), `PJLink Password` (empty, asterisks when set),
   `Found Projectors`, `Inputs` (`HDMI 1: nothing bound · …`, the
   receiver's name on the input it feeds once step 34 is done), then the
   four rows of the amendments: `Find And Follow Address` (`On`), `Power On
   Delay (s)` (`0`), `Input Switch Delay (s)` (`0`) and `Power-On Timing` (`No
   power-on seen since the driver started`). Only `Debug Mode`, `MAC Address
   Override`, `PJLink Password`, `Find And Follow Address`, `Power On Delay
   (s)` and `Input Switch Delay (s)` are editable. No `Dev Server` in a
   release build. **Pending PTK1, PTK2:** `Power On Delay (s)` is withheld
   (and `Powered On Delay (s)` takes its place) if PTK1 fails, and `Input
   Switch Delay (s)` goes if PTK2 shows the native elements do the job (v1
   V39). **Pending H7:** a `Power
   Off Method` row exists only if H7 found that Wake-on-LAN wakes the
   projector from both offs.
   - **Open.**
8. **The Actions tab:** five actions, in this order: Test Connection, Find
   Projector, Use This Address, Use This Projector, Use Previous Projector.
   - **Open.**
9. **The Programming view**, under the device. Events, in this order:
   Powered On, Powered Off, Turned On Outside Control4, Turned Off Outside
   Control4, Power On Failed, Power Off Failed, Input Changed, Command
   Failed, Needs Attention, Attention Cleared. Variables, in this order:
   `POWER_STATE`, `IS_ON`, `CURRENT_INPUT`, `PICTURE_BLANKED`, `ATTENTION`.
   Conditionals: `IS_ON`, `POWER_STATE` (Off, Waking, Starting, On, Turning
   Off, Not Answering, Unknown), `CURRENT_INPUT` (HDMI 1, HDMI 2, HDMI 3, AV
   In, Android home or app), `PICTURE_BLANKED`. The Command Failed event
   covers an input, the picture blank and a key. Commands: Picture Blank (State: On, Off,
   Toggle), Send Key (Key: Up, Down, Left, Right, OK, Back, Menu, Settings,
   Home; **pending G1**: only the keys G1 saw work). Record what the proxy
   adds of its own (K12) and paste it.
   - **Open.**
10. **The Documentation tab** opens, shows the manual with its 12 sections
    and ends with the changelog.
    - **Open.**
11. **Debug Mode.** Set `On`: the Lua tab shows each exchange with its
    outcome and times; MACs shortened (`…:53:01`); no password. Set `Off`
    again. (Turning itself off after 8 hours is covered by the specs and
    not waited for.)
    - **Open.**

## D. Power

Every step here switches the projector: only with the room free. AWOL's
device is disarmed (step 33) or the cutover is done.

12. **On from standby, from a Navigator.** Pick the room's source. Expect,
    on the first press: `Power State` `Waking`, `Starting`, `On`; `Status`
    `Waking the projector (<n> s)`, `Projector starting (<n> s)`, `On,
    HDMI <n>`; `Last Action` `<hh:mm> On: landed in <n> s (HDMI <n>
    confirmed)`; the receiver's picture on the screen; the event Powered On
    once (a test programming line that sets a variable, removed
    afterwards). Note the seconds from the press to the picture.
    **Expected from the bench session of 2026-12-03 (v1 V68; the projector alone, no
    Composer):** a ping answers about 18 s after the wake packet, the source picture
    shows at 30 to 33 s, PJLink first answers at 41 to 43 s and the driver, which looks
    at PJLink on every other 2 s look and at 4660 on the rest, sees it up to 4 s later:
    `Starting` (and Control4 told, with no delay set) at about 41 to 47 s, `On` a second
    after, so `Last Action` reads `On: landed in` about 46 s with Default Source on the
    room's input (no set needed), about 52 s when a set and its read-back are needed. The
    4660 port was seen answering only once in nine wakes (at 58 s): record which port
    answered first in the Lua output and when; if `Starting` comes only at about 60 s,
    the driver is waiting for 4660 and not looking at PJLink.
    Control4 is told the projector is on at its first answer (`Starting`),
    after `Power On Delay (s)` if one is set (steps 39 and 41); Powered On
    waits for `On`.
    - **Open.**
13. **Off, from the Navigator.** Room Off. Expect `Power State` `Turning
    Off`, then `Off`; `Status` `Turning off (<n> s)`, then `Off since
    <hh:mm>`; `Last Action` `<hh:mm> Off: landed in <n> s`; the projector
    in standby on the first press; the event Powered Off once. **H7 settled
    2026-12-03 (v1 V68):** the off is the standby of the remote's power key, confirmed by
    the driver with one OK on the projector's own power-off dialog (step 49): expect
    the dialog on the screen for about a second, then the screen goes dark about 6 s
    after the press, and `Power State` `Off` (with the event Powered Off and `Last
    Action` `Off: landed in` about 15 to 20 s ending `(OK pressed on the projector's
    power-off screen)`) a good deal later than the screen: the driver counts silence
    only after the projector's own 5 s of refused connections, then two silent checks at
    least 5 s apart. Without the OK the unit would take 23 s to go dark and Control4 about 35
    to 40 s to report it, and the line has no such ending. Note both times: the screen's
    and the line's. `%1POWR 0` (the shutdown) stays selectable in
    `config.lua` and is not the default.
    - **Open.**
14. **From a Control4 remote and from programming:** steps 12 and 13 again,
    then three cycles of a source pick and Room Off with random pauses
    (the contract's AC9). Every command lands on the first press, and
    `Last Action` shows each landed.
    - **Open.**
15. **Commands during a power change.** Room Off while `Waking`: `Last
    Action` `<hh:mm> On cancelled by Off` and the projector off again once
    it can take the standby (its 4660 port open, 15 s or more after its
    first answer; the off lands about 20 s after that); from the Off on,
    `Power State` reads `Turning Off` and then `Off`, never `On` between,
    and no Turned On Outside Control4 fires (2.0 beta 2, #47; step 65). A
    source picked while `Turning Off`: `Status` `Turning off; will
    wake again`, then on. A key while `Starting`: `Last Action` `<hh:mm>
    Key <name>: not sent (the projector is starting)`. The projector ends
    off.
    - **Open.**
16. **Start-up is silent.** An update in place (step 1) with the projector
    on, and again with it off: the projector does not change; `Last
    Action` `<hh:mm> Updated to build <N>; projector on, HDMI <n>` (or
    `off`); no Powered On or Powered Off event. After a controller reboot
    the owner makes for another reason: `<hh:mm> Director started;
    projector off`, and the projector not switched on. (Whether Director
    replays an `ON` at start, which the 30-second guard answers, is the
    parked check K10.)
    - **Open.**

## E. Inputs, keys and the picture blank

17. **The input.** After step 12: `Current Input` `HDMI <n> (since
    <hh:mm>)`, the input the receiver feeds; `Inputs` names the receiver on
    it, and follows a change of connections at the next page load of the
    device, or within about two minutes while `Power State` reads `On` or
    `Off` (2.0 beta 2, #48; step 66). Send Key Home (programming) or the Navigator's Home: `Current
    Input` `Android home or app (since <hh:mm>)`, `Status` `On, Android
    home or app`. Pick the source again: `Last Action` `<hh:mm> HDMI <n>:
    landed in <n> s`, the picture back. **H23 in part (2026-12-03):** 31 and 32 were
    seen (32 is HDMI 2, the house's Default Source); the port labels of 33 and 34 are
    still to read.
    - **Open.**
18. **Keys from the Navigator** (the device's on-screen controls): Menu,
    the arrows, OK, Back. Each press: `Last Action` `<hh:mm> Key <name>:
    accepted`, the projector's menu moving once per press. A held arrow
    repeats and stops on release. Five quick presses: the extra ones
    `<hh:mm> Key <name>: dropped (another key was still in flight)`.
    Back until the picture is back. **G1 in part (2026-12-03: Settings, Back, Home and
    OK seen; Up, Down, Left, Right and Menu still pending)** and **K12 +
    G1** (whether Navigator shows d-pad transport buttons).
    - **Open.**
19. **Picture Blank** (a programming line): On, then Off, then Toggle
    twice. The picture goes dark and comes back each time; `Last Action`
    `<hh:mm> Picture blank On: landed (the projector stores On)`;
    `Picture` `Blanked by Control4 at <hh:mm>`, then `Shown (set
    <hh:mm>)`; `PICTURE_BLANKED` follows. Ends shown.
    - **Open.**
20. **Volume stays with the receiver.** The room's volume and mute on the
    Navigator and the remote change the receiver, as before; nothing
    reaches the projector. Any volume command that does reach the device
    ends in `Last Action` `<hh:mm> Not supported by the projector: the
    room's receiver or soundbar controls volume`. This is the fallback frame
    the build carries until the audio gate passes; the audio frame is step
    48.
    - **Open.**

## F. Changes made elsewhere

21. **The projector's own remote, power off** while on: within about a
    minute `Power State` `Off`, `Last Action` `<hh:mm> Turned off outside
    Control4 (remote, timer or power)`, the events Powered Off and Turned
    Off Outside Control4; the room and the receiver unchanged; the driver
    does not switch the projector back on.
    - **Open.**
22. **The projector's own remote, power on:** `Power State` `Starting`,
    then `On`; `Last Action` `<hh:mm> Turned on outside Control4`; Powered
    On and Turned On Outside Control4; the driver selects no input and
    turns no room on. Room Off afterwards to end off.
    - **Open.**
23. **An input change with the projector's remote** (its Home key, or
    another input): the event Input Changed; `Current Input` follows, within
    seconds when the projector's PJLink remote IP is the controller
    (`Control Ports` ends `UDP: listening, <hh:mm>` with the time of the
    change; **pending K9**), otherwise within 30 s. Pick the
    source again to end on it.
    - **Open.**

## G. Offline, address and firmware

24. **The network cable out** while on (room free), then back: `Power
    State` `Off` within about a minute and the row's network status
    offline; with the cable back, `On`, the identity checked (`MAC Address`
    unchanged), no command sent by the driver. Paste the `Status` and `Last
    Action` texts of both moments.
    - **Open.**
25. **Another device at the address.** With the VM's live fake projector
    running (`tools/fakepj.py serve --live --bind 192.0.2.7 …`,
    [`fake-projector-design.md`](fake-projector-design.md) section 7.2),
    change the address on the Network tab to `192.0.2.7`. The fake answers
    as a projector with another MAC. Expect `Status` `192.0.2.7 answers as
    another device: no command is sent (see Attention)`, `Attention` `Another
    device answers at 192.0.2.7 (MAC <the fake's>, not <the projector's>):
    if the projector was replaced, Use This Projector; else correct the
    address`, the event Needs Attention, and `MAC Address` showing the
    stored, ARP and reported MACs; a source pick refused (`<hh:mm> On: not
    sent: another device answers at the address`). Do **not** click Use
    This Projector. Change the address back to `10.0.2.160`: the hold
    clears without a click, Attention Cleared fires. (An address where a
    device refuses both ports, such as the receiver's, reads `Not
    answering as a projector at …` only after 2 minutes: not a step.)
    - **Open.**
26. **The address cleared:** `Status` `No address: identify the projector
    under Connections ▸ Network`, `Projector Address` `none (stopped)`, the
    row offline, nothing sent and nothing searched, `MAC Address` kept. Type
    it back (step 45 for what the driver does by itself afterwards).
    - **Open.**
27. **A PJLink password: not run on the house** (the contract's Q7): a
    malformed line while a password is set can kill the projector's PJLink
    server, and clearing a password may need a factory reset. The fake
    projector covers the password path.
    - **Not run, by decision.**
28. **After a projector firmware update** (once per new firmware, before a
    build is called good on it; [`release-checklist.md`](release-checklist.md)
    section 4 points here). Read, before touching the projector:
    `Projector`, `Control Ports`, `Attention`. The firmware is read over
    PJLink, so while PJLink is off nothing tells a reset from PJLink merely
    switched off. If the update switched PJLink off, expect, once PJLink has
    refused while 4660 answers, `Attention` `PJLink is switched off on the
    projector: switch it on in Settings ▸ General ▸ PJLink (laser blank,
    Home and every read-back need it)` and the event Needs Attention,
    `Control Ports` `PJLink: switched off · …`, and `Projector` still
    showing the old firmware; the projector shown on, never off, while it
    shows a picture. The owner then reads the menu (PJLink, its remote IP
    and password, WOL, Default Source, CEC, sleep timer) and puts it back
    as the Documentation tab's section 2 says. Once PJLink answers again:
    `Projector` shows the new firmware and, if the settings were reset,
    `Attention` `The projector's settings look reset (firmware
    V1.00.1A.20250506 → <new>): switch PJLink on, set its PJLink remote IP
    to 10.0.2.10, check Wake-on-LAN, Default Source and CEC`. Then Test
    Connection (`Last Action` with the new firmware), `Attention` `None`
    once PJLink answers and a datagram arrives, and steps 12 and 13.
    - **Open.**
29. **Optional, room free: PJLink switched off in the menu** (the
    contract's H13). `Attention` reads the PJLink switched-off item above;
    `Control Ports` `PJLink: switched off · …`; a source pick ends `<hh:mm>
    HDMI <n>: accepted by the projector, not confirmed (…)`; Home and
    Picture Blank fail with the reason. PJLink back on: the item clears.
    - **Open.**

## H. Moving from AWOL's own driver

The cutover of [`v1-design.md`](v1-failures.md#92-the-cutover-sitting)
section 9.2, the manual's section 5 in dealer words. The room is free
throughout; the Windows session keeps every value it clears in its local
record on the Windows machine, never in the repository. Each step has the
way back named.

30. **C0, the record.** Back up the project. Copy All of every script that
    names AWOL's device; screenshots of its Connections (room 7000, the
    receiver's HDMI output into it, audio out 4000) and its properties
    (`IP Address`, `MAC Address`, its Network tab address).
    - **Open.**
31. **The dress rehearsal of the way back** (optional, before C2): clear
    and Set back one value of AWOL's device and confirm it reads as before.
    - **Open.**
32. **C1, this device added** (steps 3 to 6) in Example Room, its inputs
    unbound, not an end point, **its address typed**. The driver may have
    searched before the address is typed (a search and three identity
    reads, no command; the first search goes 5 to 19 s after the device
    starts, which no sitting can beat); a typed address always wins and an
    adopted MAC that nothing relied on is forgotten (address-follow AF4,
    AF5, AF8). Type it anyway: with AWOL's device armed the driver's own
    checks are slow, and a second device of this driver stops the driver
    picking by itself (v1 V46 and section 9.2 C1). Way back: delete this
    device.
    - **Open.**
33. **C2, AWOL's device disarmed.** Clear its Network tab address, its `IP
    Address` and its `MAC Address` (Set each). From the VM, three PJLink
    greetings a minute apart: no 30 s hold any more (K11). The gap starts.
    Way back: the three values Set back.
    - **Open.**
34. **C3, the connections moved.** Disconnect the receiver's HDMI output
    from AWOL's device; connect it to this device's input (the one H23
    named); move audio out the same way if AWOL's device had one; set
    Example Room's Video End Point to this device. Way back: the reverse.
    - **Open.**
35. **C4, the test.** Step 14's three cycles in Example Room, with the
    owner's eyes once: every command lands on the first press. The gap
    ends. Way back: C3's and C2's.
    - **Open.**
36. **C5, programming.** The old lines disabled (not deleted); new lines
    on this device's events where the owner had any; File » Refresh
    Navigators. Way back: re-enable, names back.
    - **Open.**
37. **C6, a later sitting.** Delete the old lines, then AWOL's device;
    back up. Way back: load C0's backup.
    - **Open.**

## I. Power-on timing, the address and the icon (added 2026-12-03)

The checks of the amendments ([`v1-design.md`](v1-design.md), V33 to V58;
[`power-timing-design.md`](power-timing-design.md),
[`address-follow-design.md`](address-follow-design.md),
[`icons-design.md`](icons-design.md)). Steps 43 to 47 need the VM's live fake
projector and an alias address on the VM (steps 25 and
[`release-checklist.md`](release-checklist.md) section 1): a dev build ships
the address features off, and the check sets `MAC Address Override` to the
fake's MAC first and then turns them on through the Lua command window
(v1 §11.4). Never run them with the house's projector as the only
candidate: it answers a search too.

**Steps 43 to 47 cannot run on this house** (2026-12-06,
[`follow-enable-design.md`](follow-enable-design.md) §3 R-d and §6.2 G-2). The house device holds UDP 4352, so a
scratch device beside it cannot hear a search answer or the fake's announcement, is never the project's only device
of this driver (so it never adopts), and its ARP check would read the VM's MAC, not the fake's. Director's half of
these steps is measured by the probes of Round 1 (the contract's §3), and the driver's half by Round 3 on the house
device itself (section O, steps 82 to 85). Adoption is not shown live on this controller: its evidence is K3d, K8,
K16, the specs and the e2e. The steps stay as written for a controller with no device of this driver on it. Since
beta 6 the address flags are on in `config.lua` (set by Round 1, 2026-12-06), so a `--dev` build of beta 6 or later carries
them on too, not off as the paragraph above says.

38. **The first update that adds a property (PE3).** Moot before the first
    install. After it, the first update that adds a property to an installed
    device (a later release adding a row, say): read the new row in
    Composer at once. Expect it empty or at its default (an empty `Power On
    Delay (s)` or `Input Switch Delay (s)` counts as 0, an empty `Find And
    Follow Address` as On), the other rows unchanged, and no "Restart
    Director?" (a property is not a capability). Record Composer's exact
    wording and whether the row showed without re-opening the device.
    ASSUMED until seen (power-timing PE3; `edge-cases-control4.md` F4, F5).
    - **Open.**
39. **Power On Delay (s) in a real power-on** (room free; after step 12;
    **pending PTK1, PTK2**). Set `Power On Delay (s)` to `15`, the projector
    in standby, pick the room's source. Expect at the projector's first
    answer `Power State` `Starting` and `Status` `Projector starting (<n>
    s); Control4 told it is on at <hh:mm:ss>` (that time is 15 s after the
    first answer); `Powered On` fires at ready and `IS_ON` is true from the
    first answer, neither waiting; then Composer's and Navigator's device
    lists show the projector on at the time named; `Last Action` `<hh:mm> On:
    landed in <n> s (HDMI <n> confirmed; Control4 told after the 15 s Power On
    Delay)`. Repeat, and press Room Off 7 s after the first answer: the
    projector ends off, `Last Action` ends the power-on cancelled by the
    off, and no Turned On Outside Control4 fires (v1 PE5; PTK1's probe
    result is what the real device now confirms). Record whether the room's
    other devices got their `ON` later than at 0 (the three outcomes of v1
    V39). Set the delay back to `0`.
    - **Open.**
40. **The input step after a boot** (room free; **PTH2 ran 2026-12-03, v1 V68**), Debug
    Mode On and Off again after. (a) With the projector's Default Source on
    the room's input (HDMI 2 on the house since 2026-12-03): a power-on lands with no input set (the Lua output
    shows a fresh `INPT ?` equal to the wanted input and no `INPT 3x` line;
    `Power-On Timing` shows `HDMI <n> landed`). (b) With Default Source on
    Home (the owner, in the menu; put back afterwards): the Lua output shows
    the fresh read answering `ERR3`, no wait (`INPUT_AFTER_READY_MS` is 0 since V68), a second read, then
    the switch, read-backs 2 s after it and repeats no closer than 5 s while
    a read disagrees; the power-on lands, or ends `On: the projector is on,
    HDMI <n> not confirmed after 12 tries (Android home in front?)`. (c)
    `Input Switch Delay (s)` `10`: the first switch goes about 10 s later
    than at 0; back to `0`. (d) Optional, only if the owner can cause it
    safely: the projector switching input within 3 s after the landing ends
    the power-on `On: the projector is on, HDMI <n> did not stay: it switched
    to <what> (not switched back; its Default Source, or someone's remote?)`
    with Power On Failed and no further `INPT` line. Ends on the input the
    receiver feeds.
    - **Open.**
41. **Power-On Timing.** After step 12 the row reads `<hh:mm> from
    Wake-on-LAN: port answers <n> s · PJLink <n> s · ready <n> s · HDMI <n>
    landed <n> s · Control4 told <n> s` (a stage that did not come says so,
    `TV app not seen` among them) and fills in as the stages come; after a
    power-on by the projector's own remote (step 22) `<hh:mm> from the first
    answer (turned on outside Control4): PJLink <n> s · ready <n> s ·
    Control4 told <n> s`; after a Director restart or an update in place
    (step 16) `No power-on seen since the driver started`. Paste the row
    after each of the three cycles of step 14 and of step 35: they are
    samples for the rule of v1 V41, which PTH2 applied on 2026-12-03 (V68): a row
    showing a landing later than the settled constants re-runs it.
    - **Open.**
42. **The icon (K17).** The device shows its own icon, a grey faceted figure
    of the projector (16 px small, 32 px large), not Control4's
    stock TV icon, in the Composer tree, the lists and the Items pane. Open a Navigator with the device in a room
    and record whether it shows a picture of the device (a larger Navigator
    picture needs the Navigator set, which does not ship before K17). After
    the first update that changes the image files (an art commit), the
    device's icon follows without re-adding it, since the pair was declared
    in the first build (v1 V55). **Pending K17.** *(2026-12-04: for 2.0's
    `awol_ltv3500.c4z` the pair is renamed `awol_ltv3500_16.png` and
    `_32.png` and the Navigator set is declared in its first build; the
    check is step 62, B3, in place of K17.)*
    - **Open.**
43. **Adoption** (the fake; a device that is the project's only one of this
    driver, never given an address, `Find And Follow Address` `On`, on
    controller software the checks measured; **pending K3, K8, K16**). With
    the fake on: `Status` `No address yet: looking for the projector on the
    network`; within about 40 s (the first search goes 5 to 19 s after the
    device starts, then a 5 s window, the reads and the ARP confirmation of
    up to 10 s) `Projector Address` `<its address>`, `Last
    Action` `<hh:mm> Found the projector at <address> (MAC …:53:01; it was
    the only one that answered) and set the address`, `MAC Address` `…
    (learned <date> from the projector's own report)` once the controller's
    ARP table has confirmed it, no state-changing line in the fake's log, no
    Needs Attention. With the fake in standby: `Status` `No address yet: no
    projector answered at <hh:mm> (it answers only while on, with PJLink
    switched on); searching again at <hh:mm>`, the retries 5 s, 1, 2, 5 and
    10 minutes apart, then every 15; found at the next search after it is on.
    With a second device in the project, the switch `Off`, a typed `MAC
    Address Override` naming another unit, a second fake or a PJLink
    password: the device does not pick, and `Status` is the matching row of
    v1 §10.6 (paste each text).
    - **Cannot run on this house** (R-d, the note above section I's steps; 2026-12-06).
44. **A follow** (the fake and an alias address on the VM; the device
    addressed to the fake and verified, steps 4 and 5; **pending K3**). The
    fake's `address` event moves it to the alias: `Status` `Moving to
    <alias>: checking that it is the same projector`, then `Projector
    Address` `<alias>` and `Last Action` `<hh:mm> Followed the projector from
    <old> to <alias> (MAC …:53:01)`; no Powered Off, no Powered On, no
    Attention item and no Needs Attention; a source pick just after the move
    lands (it waits for the follow and is never refused). With the controller's
    network table not showing the stored MAC at the alias: `Last Action`
    `<hh:mm> Not followed to <alias>: the controller's ARP table does not
    show the projector there; the address is <old> again` and `Attention`
    `<alias> answered as a projector but the controller's ARP table does not
    show it there (MAC …): not followed`. Three moves in an hour, then a
    fourth: `Attention` `The projector moved 3 times in an hour: not
    following until <hh:mm>. Reserve an address for it in the router, or
    click Use This Address`.
    - **Cannot run on this house** (R-d; 2026-12-06): steps 83 and 85 stand in
      for the follow on the house device.
45. **A typed address, clearing and the switch** (the fake). (a) Change the
    address on the Network tab to another by hand while the fake sits
    elsewhere: `Last Action` `<hh:mm> Address changed to <typed> (not moved
    automatically until the projector answers there)`, `Projector Address`
    `<typed> (not followed)`; when the fake announces itself, the
    address stays the typed one and `Attention` reads `The projector
    announced itself at <address>, not at <typed>: the address was changed to
    <typed> at <hh:mm>. Click Use This Address, or type it in Connections ▸
    Network (and reserve it in the router)`; a Director restart keeps it
    pending. (b) Clear the address: `Projector Address` `none (stopped)`, and
    through two search steps of the ladder no search and no write reach the
    fake. (c) `Find And Follow Address` `Off`: no search and no read in the
    fake's log, an announced address still offered; `On` resumes. (d) Type
    another address right after an adoption that no command relied on: `Last
    Action` `<hh:mm> Address changed to <address>: the projector found earlier
    (MAC …:53:01) had not been used yet, so it was forgotten`, and no hold to
    click away.
    - **Cannot run on this house** (R-d; 2026-12-06): step 84 stands in for
      (c), the switch Off while the projector moves.
46. **Use This Address** (the fake). With the offer left by step 45 (c), or
    the one eligible answer of a Find Projector less than 10 minutes old:
    click it. Expect `Last Action` `<hh:mm> Use This Address: now <new> (was
    <old>)`, the address changed and the pending state cleared; no ARP
    confirmation and no undo (the identity check then decides). Each refusal
    with its text: `… not done (nothing to use: run Find Projector)`, `…
    (the projector found is another unit: type its address and use Use This
    Projector)`, `… (device <id> uses that address)`, `… (that answer is
    older than 10 min: run Find Projector again)`. Each click is an action's
    record and counts in the history like every action's.
    - **Cannot run on this house** (R-d; 2026-12-06), as written. The click
      itself is part of section O's undo ("At any surprise", after step 85).
47. **Two devices of this driver** (the fake and a second fake at another
    address, in a scratch room). With a second device in the project the
    first no longer adopts: `Status` `No address: Use This Address for
    <address> (other devices)` (beta 3's words, as in the rest of this step);
    an address device 1 uses is never taken by device 2 (`No address: one
    found, used by device <id> (<room>)`). UDP 4352, once both devices have
    an address (a device with none leaves the port to the other, `UDP: left
    to <id>`, when Control4 reports that device's address): with the hub off,
    the second device reads `Control Ports` `… · UDP: held (family?)` and
    `Attention` `UDP 4352 held by device <id> or another driver; retrying`,
    and polls; with the hub on (**pending K8, K9a, AFK1**) `Control Ports`
    ends `UDP: hub of 2, <hh:mm>` on one and `UDP: via <id>, <hh:mm>` on the
    other, a datagram heard by one reaches both, and deleting the device that
    listens hands the port to the other within about a minute.
    - **Cannot run on this house** (R-d; 2026-12-06): the house has one
      projector, and the hub stays off in beta 6 (`SHARE_UDP` false).
48. **Volume steps and mute (only if the audio frame ships; pending H30,
    H31, K19, K13).** Not run until the gate passes. Then: after adding the
    device read the room's Audio End Point and set it back to the soundbar
    or receiver if Composer chose the projector (K19); a volume tap, a
    held key and the slider on a room whose audio end point is the
    projector: `Last Action` `<hh:mm> Volume: 7 steps up accepted`, a held
    key a short bounded run; mute: `<hh:mm> Mute on: accepted (the projector
    stored it; the sound is not read)` or `<hh:mm> Mute toggle: accepted, not
    confirmed`; a level command `<hh:mm> Not supported: the projector sets
    volume in steps only`; Picture Blank Toggle from an unknown laser state
    `<hh:mm> Picture blank Toggle: not sent (the laser state is not known:
    choose Blank On or Off)`. The house's receiver room is unaffected (step
    20 reads as before).
    - **Not run until the audio gate passes.**

49. **The off's confirming OK** (room free; after step 13; v1 V68, `Debug Mode`
    On and Off again after). Room Off with the projector on its picture: the Lua
    output shows `Power_Off` (`k01s` and a backquote and `000`) acknowledged, about 1 s later
    one fresh `INPT ?` answering `ERR3` (the dialog), then one `k01sU004` acknowledged on the same
    4660 link, and the projector dark about 6 s after the first line; `Last Action`
    says the off landed, about 15 to 20 s after the press (silence is confirmed after
    the unit's own 5 s of refusals), and ends `(OK pressed on the projector's power-off screen)`; no second `k01sU004`, no OK on
    PJLink, and no Last Action line of its own for the OK. Then, with the projector on
    its Android home screen instead of a picture (the owner, with the remote): Room Off
    raises the same dialog over the home screen, the read answers `ERR3` and the OK goes
    as before; record that the unit still turns off about 6 s after the key (the
    dialog is the case the OK was measured for, and any `ERR3` sends it: the read cannot
    tell the dialog from the home screen, which is the accepted residual risk of
    v1 §6.6, so also look at what the OK did to the home screen when no dialog was up).
    The session pressed its OK 1.5 s after the key; the driver reads at 1 s after the
    acknowledgement and presses about 1.0 to 1.1 s after it, a delay nobody tried: record
    that the unit turned off about as fast (`OFF_CONFIRM_READ_MS` 1000 is not measured). Last, a
    Room Off followed within 1 s by a source pick: no OK is sent after the pick, and
    the wake follows once the unit is off.
    - **Open.**

## J. The projector driver: from the 1.0 device to 2.0 (added 2026-12-04)

The house cutover of [`projector-driver-design.md`](projector-driver-design.md) §7, in the Windows session's words, and the checks of its §9 that the
same sitting reads. 2.0 is a new package, `awol_ltv3500.c4z`, on the `projector` proxy, so the house's
1.0 device (`awol_projector.c4z`, `tv`) cannot be updated to it: a new device takes over and the 1.0
device is deleted at the end. The manual's section 6, "Moving from 1.0", is the same order for any dealer.
**The room is free throughout**; the owner looks once at step 56 and at a Navigator, the app and a Halo at
step 58; standing approval covers every step, deletes included, and goes in the brief. The session keeps
every value it clears in its local record on the Windows machine, never in the repository, and reports
with placeholders. **Never two armed devices** (an address on the Network tab): the 1.0 device is
disarmed at step 53 before the new one is armed at step 54. **Never** right-click ▸ Update Driver on the
1.0 device with `awol_ltv3500.c4z`, and never delete and re-add a device to fix one. No controller reboot
is expected (the package's whole frame is in its first build); if Composer asks "Restart Director?" at
step 51, answer Yes, stop, and the owner reboots from System Manager before the round goes on. Each step
names its way back.

50. **C0, the record.** Back up the project. Record the room's three end
    points, the 1.0 device's Connections (top pane), Copy All of every script
    and agent script that names it, screenshots of its properties
    (`Power On Delay (s)`, `Input Switch Delay (s)`, `Find And Follow
    Address`, `MAC Address Override`, `MAC Address`), its Navigator
    visibility, the room's Watch list in its order and every Halo device's
    pages. Read whether the projector's PJLink remote IP points at the
    controller (status.md's open item). If the end points or the
    Connections differ from what status.md says, stop: the plan is redone.
    - **Done in part** 2026-12-04 (beta 1, build 45; Discussion #49): the
      project backed up first; no programming named the 1.0 device. The
      projector's PJLink remote IP was not read (`status.md` infers it from
      beta 5's instant updates).
51. **C1, the new device.** Driver » "Add or Update Driver or Agent…" with
    `awol_ltv3500.c4z` of the release (expect it reported as added, not
    updated, and no "Restart Director?"; the 1.0 device's Driver Version
    unchanged). Read B1 (step 60). Add the device to the projector's room,
    named "AWOL LTV-3500 Pro (new)", **its address left empty**. Read the
    room's end points at once; if adding moved them, set them back (K6 for
    this proxy). Copy step 50's record with Set into the new device's labels
    (beta 4, contract §12 H5): `Power On Delay (s)` into `Power On Delay
    (s)`, `Input Switch Delay (s)` into `Input Delay (s)`, `Find And Follow
    Address` into `Follow Address`; never type the 1.0 device's learned MAC
    into `MAC Override`. Expect `Status` to say it has no address and does
    not pick the projector by itself (the 1.0 device counts as a device of
    the same driver, L1, and holds UDP 4352, L2). From beta 4, with `Follow
    Address` On: `Status` `No address: type it (see Attention)`, `Control
    Ports` ending `UDP held` and `Attention` `UDP 4352 held by 1.0 device
    <id>?`; where Director reports the 1.0 device's address, `Status` `UDP
    left to 1.0 device <id>: type IP` and `Control Ports` ending `UDP left`
    instead, and `Attention` says nothing of the port: report which. (Beta 3
    read `No address: type it in Connections ▸ Network (see Attention)`,
    `UDP: held (family?)` and `UDP 4352 held by 1.0 device <id> or another
    driver; retrying`, or `No address: UDP 4352 left to 1.0 device <id>;
    type the address` and `UDP: left to <id>`. Beta 2 read `No
    address: type this projector's address under Connections ▸ Network
    (another device of this driver family, or another driver, holds UDP
    4352; …)` or `… (UDP 4352 is left to the 1.0 device <id>
    (awol_projector), which has an address; …)`; beta 1 `… (searching needs
    UDP 4352, which another driver holds)`, #48.) Nothing is bound to its
    inputs, and no `[ERROR]` shows in its Lua tab. Way back: delete the new
    device.
    - **Done** 2026-12-04 (beta 1, build 45; Discussion #49): the package
      added with no "Restart Director?". Adding the device to the room
      moved no end point (K6 for this device: Composer did not make it the
      room's video end point by itself). `Status` read beta 1's `…
      (searching needs UDP 4352, which another driver holds)`: Director
      did not report the 1.0 device's address (#48).
52. **C2, the projector on.** With the 1.0 device, pick a source in the
    room: the 1.0 device reads `Power State` `On` and `Current Input` `HDMI
    2`. The new device learns the MAC from the projector's first answer at
    step 54. Way back: Room Off.
    - **Skipped** 2026-12-04: the projector was off, and Composer cannot
      send On; step 56 woke it through the new device.
53. **C3, the 1.0 device disarmed.** Disable its programming lines (Copy All
    before and after), then clear its Network tab address and its `MAC
    Address Override` if one was typed (Set). Expect its `Status` to say it
    has no address. The gap starts. Way back: the address and the override
    back, the lines enabled.
    - **Done** 2026-12-04 (beta 1, build 45; Discussion #49): the 1.0
      device's address and MAC override cleared.
54. **C4, the new device armed.** Type the address (and, in `MAC
    Override`, the override, only if step 50 found one typed) on the new
    device. Expect within seconds `Status` `On, HDMI 2`, `Control Ports`
    `PJLink ok, 4660 …`, and `MAC Address` equal to the 1.0 device's (report
    "match" only); `Control Ports` may end `UDP held` and `Attention` read
    `UDP 4352 held by 1.0 device <id>?` until step 59 (the 1.0 device keeps
    the port, L2; beta 3 read `UDP: held (family?)` and `UDP 4352 held by
    1.0 device <id> or another driver; retrying`; beta 2 read `UDP 4352: held by
    another device of this driver family or another driver` and `Instant
    updates and automatic address finding are off until UDP 4352 is free: …`,
    beta 1 `held by another driver`). Run Test Connection. `Attention` must
    not read `1.0 device <id> runs it too: clear one` (L4; beta 3 read `Also
    run by 1.0 device <id> …`, beta 2 `Also controlled by the 1.0 device
    …`): if it does, the 1.0 device still has
    the address (a 1.0 device is matched by its Network tab address only; it
    answers no message of this driver, so no MAC is compared); go back to
    step 53. On a MAC mismatch or `Control Ports` starting `PJLink off`,
    stop and undo steps 54 and 53. Way back: clear
    the address (the new device stops).
    - **Done** 2026-12-04 (beta 1, build 45; Discussion #49): the new
      device given the 1.0 device's address and MAC override; its MAC
      matched.
55. **C5, the connections and the end point.** Disconnect the receiver's
    HDMI output from the 1.0 device's HDMI 2 and drag it onto the new
    device's HDMI 2; move any other row step 50 recorded the same way. Set
    the room's Video End Point to the new device, and the audio end points as
    step 50 recorded them; bind the room connection by hand only if it did
    not bind itself (B2). Read the Watch list against step 50's. Way back:
    the reverse.
    - **Done** 2026-12-04 (beta 1, build 45; Discussion #49): the
      receiver's HDMI output moved to the new device's HDMI 2 and the
      room's Video End Point to the new device.
56. **C6, the test.** The owner picks a source, Room Off, picks another,
    Room Off. After each the session reads `Power-On Timing`, `Last Action`
    and `Power State`: every command lands on the first press (`<hh:mm> On:
    landed in <n> s, HDMI 2`, and `Power-On Timing` `<hh:mm> C4 up <n>s
    ready <n>s HDMI 2 <n>s`, with `told <n>s` in place of `ready` when
    `Power On Delay (s)` is set; `<hh:mm> Off: landed in <n> s, OK pressed`;
    beta 3 read `On: landed in <n> s (HDMI 2 confirmed)` and `Off: landed in
    <n> s (power-off screen: OK pressed)`, beta 2 `(OK pressed on the
    projector's power-off screen)`). The gap ends. Way back:
    steps 55 to 53 in reverse.
    - **Done** 2026-12-04 (beta 1, build 45; Discussion #49): each of the
      owner's presses landed the first time: from fully off by Wake-on-LAN
      in 42 to 45 s, a clean off reported 18 s after Room Off. An Off sent
      during or just after a power-on made `Power State` bounce (#47,
      fixed in beta 2).
57. **C7, programming.** For each line disabled at step 53, drag the same
    item from the new device (the driver's own events, commands,
    conditionals and variables have the same names in both packages); agents
    too. A line on a `tv` proxy item with no counterpart on the projector
    device goes on a list for the owner. Copy All of each script: every old
    line disabled, every new one enabled. Way back: delete the new lines.
    - **Done** 2026-12-04 (beta 1, build 45; Discussion #49): no
      programming named the 1.0 device, so there was nothing to move.
58. **C8, names and screens.** Rename the new device "AWOL LTV-3500 Pro"
    (the 1.0 device first takes "(old)"). Hide the 1.0 device on the
    Navigators, then File » Refresh Navigators. The owner looks at a
    Navigator, the app and a Halo (B3, step 62) and remakes any favourite
    that named the 1.0 device. Way back: names and visibility back.
    - **Done** 2026-12-04 (beta 1, build 45; Discussion #49): the devices
      renamed and the Navigators refreshed; the owner's look is step 62.
59. **C9, the 1.0 device deleted.** Delete the 1.0 device (the prompt names
    it) and its disabled lines, script by script, then File » Refresh
    Navigators and back up again. Within about a minute the new device's
    `Control Ports` ends `UDP listen` (the Lua log has the time of the last
    message; beta 3 read `UDP: listening`, beta 2 `UDP 4352: listening`; L2: retries
    at 2, 10 and 60 s, then every 60 s). AWOL's device is not touched. `python3
    tools/deploy.py done --devices 1` records the install. Way back: load
    step 50's backup, or add a 1.0 device from the v1.0 release and run
    this section in reverse.
    - **Done** 2026-12-04 (beta 1, build 45; Discussion #49): the 1.0
      device deleted; within 9 s the new device held UDP 4352, and
      `Attention` read None. Recorded as deployed (#46).
60. **B1, the search.** At step 51: Composer's Items ▸ Search for `AWOL`
    lists the new package as a projector and tags it IP (#43), apart from
    1.0's "AWOL Vision LTV-3500 Pro (community)" and AWOL's "AWOL Projector".
    Record the exact words and a screenshot.
    - **Done** 2026-12-04 (beta 1, build 45; Discussion #49): Composer's
      search lists `awol_ltv3500.c4z` as **Projector | IP** (1.0 showed
      Television with no control tag).
61. **B2, the frame.** Steps 51 to 55: the new device's Properties,
    Connections and Programming events match the 1.0 device's (the same
    names and order), Composer accepts the TV capability names under the
    `projector` proxy (no error, the input list offered), the room
    connection binds (or is bound by hand), and the room's end point can be
    set to it. Record what Composer lists as the `projector` proxy's own
    programming (for the manual's section 11).
    - **Done in part** 2026-12-04 (beta 1, build 45; Discussion #49): the
      room's Video End Point was set to the new device by hand (step 55),
      and the room connection is bound (Discussion #69 reads
      `VIDEO_SELECTION` to the room's Video End Point). Not recorded: the
      comparison of the Properties, Connections and events with the 1.0
      device's, and what Composer lists as the `projector` proxy's own
      programming.
62. **B3, the pictures.** At step 58, the owner: the Navigator, the app and
    the Halo show the driver's own art for the projector, at the quality of
    the stock art beside it in the Watch list (smooth edges, soft shadow,
    transparent background, the device filling the frame), and whether the
    projector still appears in Watch (it may not: it is not a source).
    Screenshots kept in `local/` only.
    - **Done** 2026-12-04 (beta 1, build 45; Discussion #49): the owner
      saw the new picture in the Watch list on a Navigator, in the app and
      on a Halo; the projector stays in Watch, third, at the owner's
      request (beta 1's art; beta 2 redrew it, step 68).
63. **B4, the d-pad hold.** After step 56, `Debug Mode` On: the owner holds
    a direction on a remote or a Navigator once; the session reads the Lua
    log for a `STOP_<direction>` line (L5) and checks that the hold moved
    the menu one step. `Debug Mode` Off again.
    - **Could not run** 2026-12-04 (beta 1, build 45; Discussion #49):
      Navigators and Halo remotes offered no d-pad for the projector
      device, so no hold could be sent; departure D5 stays.

## K. 2.0 beta 2: an update in place (added 2026-12-04)

Beta 2 ([`projector-driver-design.md`](projector-driver-design.md) §10, E1 to E6) changes no part of the frame,
so it is an update in place of the house's one `awol_ltv3500.c4z` device, with no "Restart Director?" and no
reboot. Steps 65 and 66 switch the projector or touch the room's connections, so **the room is free** for them;
standing approval covers every step and goes in the brief. Each step ends with the room as it was found.

64. **The install, and a page load (E2, #48.1).** Driver » "Add or Update
    Driver or Agent…" with `awol_ltv3500.c4z` of `v2.0-beta.2`: reported as
    updated, no "Restart Director?", `Driver Version` the new build. Read
    `Last Action`, open another device's page and come back: `Last Action`
    is unchanged (beta 1 wrote `Not supported: choose an input` at each page
    load). With `Debug Mode` On the Lua tab shows `proxy: SET_DEFAULT_INPUT
    naming no input logged, nothing sent (Composer sends it when a page
    loads; parameters: <names>); the Inputs row is read again`; report the
    names. `Debug Mode` Off again.
    - **Open.**
65. **An Off during a power-on (E1, #47; room free).** `Debug Mode` On.
    The projector in standby, the owner picks a source and presses Room Off
    about 10 s later, while `Power State` reads `Waking`. The session reads
    `Power State` every second or two until it reads `Off`: `Waking`, then
    `Turning Off`, then `Off`, never `On` between; `Last Action` `<hh:mm>
    On cancelled by Off` and then the Off's line; no Turned On Outside
    Control4 in the Lua tab or the events. The standby is a 4660 frame, so
    the off goes once 4660 opens (15 s or more after PJLink first answers;
    the Lua tab reads `power: 4660 is not open yet: the off waits for it`
    meanwhile) and lands about 20 s after that: about a minute or more from
    the press (beta 1: 52 s). Then pick a source, wait for `On`, and press
    Room Off about 3 s later: `Turning Off` then `Off`, never `On` between,
    landing about 20 s after 4660 opens: about 25 to 30 s from the press
    (beta 1: 25 s). Report each off's time from the press to `Off`, and the
    time of the `4660 is not open yet` line if it shows. `Debug Mode` Off
    again.
    - **Open.**
66. **The Inputs row follows a connection (E5, #48.4; room free).**
    `Debug Mode` On. In the Connections view, connect a free video output
    of any device to the projector device's unused `HDMI 3` (with none free,
    move the receiver's HDMI output from `HDMI 2` to `HDMI 3`, and back at
    the end), then go back to the projector device's page and read the
    `Inputs` row at once and every 15 s: it names that device at once (the
    page load reads it again), for example `HDMI 2: <the receiver> · HDMI
    3: <that device> · free: HDMI 1, AV In` (beta 3's form; a long name is
    cut with `…`), or within about a minute and a half (`Power State` `On`)
    or two minutes (`Off`, the projector in standby: the driver still looks
    every minute); if it does not at once, open another device's page and
    the projector's again and read it. Report when it changed and the Lua
    line `the Inputs row changed (read at <why>)`: `SET_DEFAULT_INPUT` means
    the page load caught it, `OnPIP` that Director's Refresh Navigator event
    reached the driver first, `BINDING_CHANGE_ACTION` that the proxy sent
    that notice, `a refresh` that only the once-a-minute read caught it.
    `GET_DEFAULT_INPUT` is no page load and no sign of one: the proxy sends
    it at its initialization (PP 18/_7, 28/_7), so it names a proxy that
    started again (after a Director restart, say), and the driver reads the
    row then only because it costs nothing; report it if it shows.
    Disconnect it again (or move the receiver back to `HDMI 2`): the row
    follows the same way. `Debug Mode` Off.
    - **Open.**
67. **The other device's address (E4, K8, PQ4).** Not on this house since
    step 59: no other device of this driver is left in the project, so
    the driver makes no family lookup to log. The fakes cover the texts;
    the log line waits for a project that holds two devices of this driver.
    - **Not applicable here.**
68. **The redrawn icon (E6, #50).** File » Refresh Navigators. The owner
    looks at a Navigator, the app and a Halo: the new low-poly art, in two
    tones of dark grey, at the quality of the stock art beside it. The
    device's tree icon in Composer may keep the old picture (a device's tree
    icon is fixed when it is created, edge-cases-control4 F28); report what
    it shows. Screenshots kept in `local/` only.
    - **Open.**

## L. 2.0 beta 3: what #55 waits on (added 2026-12-05)

Beta 3 ([`projector-driver-design.md`](projector-driver-design.md) §11, G1 to G4) changes no part of the frame, so
its install is an update in place like step 64, with no "Restart Director?" and no reboot. The cause of #55 (build
50 held the projector's only PJLink session) is [assumed]: a controller `Close(false)`, made from a timer on a
connection that has read nothing, may keep the socket. Beta 3 no longer depends on that Close (it writes a harmless
`%1CLSS ?` on a connection it gives up on), but G1's "find the path" and #55 stay open until the step below has
run. Standing approval covers it and goes in the brief. *(2026-12-06: the owner dropped #55, closed as not planned
before this step ran; the step is optional from then on, kept for anyone who wants to measure the `Close(false)`
question, and no release waits on it.)*

69. **K14's variant: a Close from a timer on a connection that has read
    nothing (G1, #55).** Not the projector: the probe talks only to the VM's
    listener, so the room need not be free. The runbook is
    [`tools/probes/README.md`](../tools/probes/README.md), part A2, K14,
    steps 7 to 9: a `Close` made from a timer, with a `ReadUntil` pending, on
    an established connection that has read nothing, the Close build 50's
    greeting deadline made. The two actions are **K14 Late Port (4363),
    Close(false) at 3 s** (step 7) and **K14 Late Port (4363), Close(true)
    at 3 s** (step 8); step 9 repeats step 7 with the listener restarted at
    `--late-greeting 3`, only if step 7 shows no FIN. Run them as the
    runbook says (the coordinator starts the VM listener and serves the
    probe package; the session installs it, clicks each action, waits for
    its `RESULT` line, about 10 s, and copies the probe's log) and report
    the probe's log lines with their times. The coordinator reads the VM
    listener's log for port 4363: the `fin` line (whether the controller
    sent the FIN after that `Close`, and how long after) and the `late
    greeting acked`, `late greeting reset` or `late greeting no answer`
    line (whether the controller's socket was still open when the greeting
    came); no wait for an idle close. **Means:** a socket kept open measures #55's assumed cause, and
    beta 3's harmless read is the fix at that cause; a prompt FIN means
    build 50's leak went through another path, and #55 stays open to find
    it. Either way the harmless read and G2's net stay. Delete the probe
    device afterwards, as the runbook's "Deleting everything" says.
    - **Optional, not run** (2026-12-06: #55 dropped by the owner and
      closed as not planned; no release waits on this step).

## M. 2.0 beta 4: rows that fit 1280 px, and three labels renamed (added 2026-12-05)

Beta 4 ([`projector-driver-design.md`](projector-driver-design.md) §12, H1 to H6, #61) changes no part of the frame,
so its install is an update in place like step 64, with no "Restart Director?" and no reboot. Standing approval
covers every step and goes in the brief. None of these steps switches the projector.

70. **The install.** Driver » "Add or Update Driver or Agent…" with
    `awol_ltv3500.c4z` of `v2.0-beta.4`: reported as updated, no "Restart
    Director?", `Driver Version` the new build. `Last Action` reads
    `<hh:mm> Build <n>; <power state>` (or `; On resumes`).
    - **Done** 2026-12-05 (beta 4, build 61; Discussion #67): one dialog,
      "Update Succeeded", no "Overwrite" and no "Restart Director?";
      `<capabilities>`, `<connections>` and `<proxies>` the same as build
      57's; `Driver Version` 61, `Debug Mode` Off, no Dev Server row; no
      driver error or warning in the 20 minutes after the install. `Last
      Action` was not reported.
71. **The rows at 1280 px (H4, D1).** Set the Composer window to 1280 px
    wide (Composer's own maximized size on a 1280 × 800 or 1280 × 1024
    display, or the window resized to it) and take one screenshot of the
    device's Properties, every row in view (scroll for a second one if
    needed). Every value shows whole, with no cut at the field's edge,
    including `Control Ports` (`PJLink ok, 4660 ok, UDP listen` or the
    like), `Projector` (`LTV-3500Pro · fw 20250506 …`), `MAC Address`
    (`<mac> <source> <date>`), `Inputs` (`HDMI 2: <receiver> · 3 free`),
    `Last Action` and `Power-On Timing`; and every label shows whole in the
    122 px label column. Report any row whose value or label is cut, with
    its text. The screenshot goes to `local/refs` (it shows the house's
    names): it checks `texts_reasons.FIELD` (1850, [derived]).
    - **Done** 2026-12-05 (beta 4, build 61; Discussion #67): Composer
      maximized on a 1280 × 800 screen, value fields 243 px wide: every
      value and label fits. The longest: `Projector` 36 characters (ends
      at about 227 of 243 px), `Control Ports` 35, `Inputs` 27. No
      power-on text was on screen; beta 5's power check read `Power-On
      Timing` and `Control Ports` at 35 characters on a wider desktop
      (Discussion #74, the fit at 1280 px estimated).
72. **The carried values, the old rows hidden (H5, D2).** Read the
    Properties: the rows `MAC Override`, `Follow Address` and `Input Delay
    (s)` are where `MAC Address Override`, `Find And Follow Address` and
    `Input Switch Delay (s)` were, and hold the values the device had in
    beta 3 (the house's typed MAC override, if one was typed, reported as
    "carried" or "empty", never the MAC; the switch and the delay as they
    were). The three old rows do not show (the driver hides them at every
    start, again 400 ms and 1.5 s later); report any that does, with when
    it showed. Way back: none needed (the old rows still hold the values).
    - **Done in part** 2026-12-05 (beta 4, build 61; Discussion #67): `MAC
      Override` holds exactly the value typed under the old name (carried:
      the driver wrote it at start). `Follow Address` (On) and `Input
      Delay (s)` (0) match the old rows, but both are the defaults, so
      their copy is not shown (step 74 would show it). The three old rows
      are hidden (Director lists them with attribs 1, holding the new
      rows' values).
73. **The log lines (H5).** `Debug Mode` On, then copy the Lua tab of the
    install's first start (from step 70; if the tab was cleared, the
    device's log as it stands). Expect, for each value carried, one info
    line `properties: carried <old> to <new> (<value>)` (report the label
    pairs, with the MAC replaced by the placeholder), and no warn line
    `properties: could not keep <old> in step with <new>; a downgrade to
    beta 3 would show <value>`; report any such line whole. Then set
    `Input Delay (s)` to `1` and back to its value: no warn line appears.
    `Debug Mode` Off again.
    - **Open.**
74. **Back to beta 4 after a downgrade (H5, [assumed]).** Only on a spare
    device or the test project, never the house's projector: with
    `MAC Override` set to `00:00:5e:00:53:01`, update in place to
    `v2.0-beta.3`, change `MAC Address Override` to `00:00:5e:00:53:02`,
    then update in place to `v2.0-beta.4` again. Report what
    `MAC Override` reads after that start (`…:53:02`, carried, is what
    the contract assumes; `…:53:01` means Director kept the dropped
    property) and the start's `properties:` log lines whole, the MACs as
    placeholders. Way back: set the row as it was.
    - **Open.**

## N. 2.0 beta 5: the three HDMI audio inputs removed (added 2026-12-06)

Beta 5 ([`hdmi-audio-design.md`](hdmi-audio-design.md), HA1 to HA5, #68) removes the audio inputs `HDMI 1`, `HDMI 2` and `HDMI 3`
(3000 to 3002) and keeps AV In's (3003); nothing else of the frame changes, but `audio_consumer_count` goes from 4
to 1, a `<capabilities>` change, so the install needs the owner's reboot from System Manager. Control4's update
guide asks that an update only add connections; the owner accepted the removal because nothing in the house project
is bound to these inputs (departure D7), and steps 75 and 77 check exactly that. Standing approval covers every
step (Connections included) and goes in the brief; the reboot is the owner's. Only step 77's last part switches
the projector, so the room is free for it.

75. **Connections before the update.** In the Connections view, select
    the projector device and read every one of its connections with what
    is bound to it: the video inputs `HDMI 1` to `HDMI 3` and `AV In`, the
    audio inputs `HDMI 1`, `HDMI 2`, `HDMI 3` and `AV In`, `Optical Out`,
    `HDMI 2 eARC Out`, `Room Selection - Output` and the network row. Then
    read the room's Video End Point and audio end points. Expect the three
    HDMI audio inputs with **nothing bound**, the receiver's HDMI output on
    video `HDMI 2`, and the room connection bound. If any HDMI audio input
    is bound, stop before step 76 and report it to #68: the install waits
    for the owner. Paste the list with the device names replaced by the
    placeholders (a source as `<source>`, the receiver as `<receiver>`, the
    room as Example Room).
    - **Done** 2026-12-06 (Discussion #69, read only): bound: video `HDMI
      2` (1001) from the receiver's output, the room connection to the
      room's Video End Point, the driver and its proxy (5001) and the
      network connection (6001). Unbound: video `HDMI 1`, `HDMI 3` and `AV
      In`, all four audio inputs (3000 to 3003), both audio outputs (4000,
      4001), and the room's audio selection and volume. The room's audio
      end points and volume go to the receiver. Nothing was bound to the
      HDMI audio inputs, so step 76 went ahead.
76. **The install, and the reboot.** Driver » "Add or Update Driver or
    Agent…" with `awol_ltv3500.c4z` of `v2.0-beta.5`: reported as updated.
    Composer is expected to ask "Restart Director?": answer Yes, and report
    whether it asked. Then the owner reboots the controller from System
    Manager; wait until Composer has Director again, choose File » Refresh
    Navigators, and read `Driver Version` (the new build) and the Lua tab
    (no `[ERROR]`). Way back: update in place to `v2.0-beta.4`, which adds
    the three inputs again, empty, and needs the same reboot.
    - **Done** 2026-12-06 (beta 5, build 65; Discussion #73): the sha256
      matched; Composer asked "Restart Director?", the session answered
      Yes, Composer reported the update as successful and Director did not
      restart; then the owner rebooted the controller from System Manager.
      `Driver Version` 65; `MAC Override`, `Follow Address` and `Input
      Delay (s)` unchanged; no binding event, error or warning.
77. **Connections after the update, and the room.** Read the same list as
    step 75. Expect the audio inputs `HDMI 1`, `HDMI 2` and `HDMI 3`
    **gone**, the audio input `AV In` **present**, and every other
    connection present with **every binding as step 75 read it**; report
    any difference. Then, the room free and `Debug Mode` On, the owner picks
    the receiver's source in Example Room once: the room's Video End Point
    is still the device, `Last Action` reads the input landed (`HDMI 2`),
    and the Lua tab shows the `SET_INPUT` with its input binding id (1001
    expected; report it whole, and say so if it is 3001, the alias). Room
    Off if the room was off before, and `Debug Mode` Off again.
    - **Done in part** 2026-12-06 (Discussions #73 and #74): before the
      reboot Composer still listed all 12 connections; after it, 9: 3000
      to 3002 gone, `AV In`'s audio input 3003 present, the receiver still
      on video `HDMI 2`, the driver and proxy link and the room's Video
      End Point intact. The owner's picks in the room (#74) landed `HDMI
      2` in 43 s and 42 s; the input binding id of the `SET_INPUT` in the
      Lua tab was not reported.

## O. 2.0 beta 6: automatic finding and following on (added 2026-12-06)

The contract is [`follow-enable-design.md`](follow-enable-design.md) (#77). The owner, asked whether 2.0 should ship
with automatic address finding and following still switched off in its code: "Turn it on, then ship." Beta 6 ships
`ADDRESS_FOLLOW` and `ADDRESS_ADOPT` true and `MEASURED_OS = { "3.4.3" }`, as Round 1 decided, and adds the code of
the contract's §2.4: reads at a booting candidate retried (G-1), clearing an address the driver is still checking
stops the device (G-9), automatic following stopped for the run after two unconfirmed follows (G-10, the
Attention reason `ARP failed`) and one start line in the log. No capability, connection, property, event,
variable or command changes, so the install is an update in place with **no controller reboot**. Three rounds:

- **Round 1**, the probe checks on the controller (the contract's §3; the runbook
  [`tools/probes/README.md`](../tools/probes/README.md)), runs before the release. Its steps are not in this list,
  since the probes are not this driver, and its results decide what beta 6 ships (the contract's §4.2). Rounds 2
  and 3 run only if it ends in a row with following on: rows 1, 2, 3, 5 and 6, not row 4.
  - **Done** 2026-12-06, 21:56 to 22:43 (Discussion #80, and a comment on #77): the Windows session ran it on
    `awol_probe_net` and `awol_probe_projector` in a scratch room, the house device untouched, and the project
    compared identical to its backup afterwards. Director read `3.4.3.727848-res`. Every check passed: K3b on both
    shapes (`GetBindingAddress` read each written address, and `GetDeviceMAC` the new host's MAC, from the first
    read at 0.0 s; nil at an address with no host, never the old host's; the Network page showed the written
    address), K3c (the write survived an update in place), K3d on both shapes, K3e (no revert), K8 route 1 (one
    entry, keyed by the device's own id) and K16 (the VM logged the controller's `%2SRCH` on UDP 4352). K3g: a
    one-shot `NetConnect` read `ONLINE` 7 ms later, but K3b passed without it, so departure AF-D1 stands. So Round 1
    ended in **row 1**: following and finding on, `ARP_LAG_MS` 1000 and `WRITE_READBACK_MS` 2000 unchanged, and
    Rounds 2 and 3 run.
- **Round 2** (steps 78 to 81): the install, the Windows session alone, about 15 minutes, no owner, no reboot.
- **Round 3** (steps 82 to 85): a real address change of the house projector, the owner and the Windows session,
  the room free, about 30 minutes.

Standing approval covers every step and goes in each brief. The owner's hands are asked for **one step at a
time**: one ask, then wait for his "done". The expectations below are row 1's (following and finding on), the row
Round 1 ended in. In the report, the projector's
address before the test is `10.0.2.160` and the new one `10.0.2.161`.

78. **The install (Round 2).** From the `BRIEF.md` that `tools/deploy.py start` writes: fetch, check the hashes,
    then Driver » "Add or Update Driver or Agent…" with `awol_ltv3500.c4z` of `v2.0-beta.6`, **an update in
    place**. No `<capabilities>` change, so "Restart Director?" is not expected; if Composer asks, answer Yes and
    report it: nothing waits on a reboot.
    - **Open.**
79. **The rows after the install.** Re-select the device and the Properties header. Read `Driver Version` (beta
    6's build), `Status`, `Attention` (`None`), `Control Ports` (ends `UDP listen`), `Follow Address` (`On`),
    `MAC Override` (unchanged; report its last two octets only) and `Projector Address`. `Projector Address` must
    be the bare address (`10.0.2.160`). If it ends in ` (not followed)`, stop and report: an address that waits for
    the projector to answer blocks every follow (the contract's G3, AF2).
    - **Open.**
80. **The start line.** Set `Debug Mode` `On` (it turns itself off after 8 hours) and open the Lua tab. Set
    `Follow Address` `Off`, then `On`, each with its Set. After `On`, expect the line `address: automatic
    writes: follow on, adopt on, controller OS <version> measured`; copy it whole, with the version (Round 1 read
    Director's as `3.4.3.727848-res` on this controller). `not measured` means the controller's version string does not match `MEASURED_OS`: stop, and the
    coordinator corrects the list before anything else runs.
    - **Open.**
81. **Find Projector, end to end.** Only if the projector is already on; otherwise this step moves to step 82.
    Actions » **Find Projector**. Expect within 5 s `Found Projectors` `10.0.2.160 00:00:5e:00:53:01 this`
    (this device's projector, with its MAC), `Last Action` `<hh:mm> Find: 1 answer`, and the address on the
    Network tab unchanged (step 6). This is K16 end to end: Round 1 saw the search leave the controller (the VM
    logged its `%2SRCH` on UDP 4352), and this step sees the projector's answer come back. Then the coordinator
    records the install with `python3 tools/deploy.py done --devices 1`.
    - **Open.**

**Round 3, the set-up.** The house device is the only test subject. Before the round the coordinator picks the new
address: in the projector's /24 (gate G6), outside the router's DHCP pool (from the owner's notes in `local/`),
and with no answer to one ping from the VM (one address, not a scan; the no-scan rule binds the driver). The
projector's PJLink remote IP stays the controller. The Windows session keeps the Lua tab open (`Debug Mode` On;
only live lines show), reads `Last Action`, `Status`, `Attention`, `Power State` and `Projector Address` every
10 s, and copies every `address:`, `follower:`, `finder:` and `listener:` line with its time. No reboot.

82. **F0, the room free and the projector on (the owner, ask 1).** "Is the room free for about 30 minutes? If the
    projector is off, pick its source on a Navigator so that it comes on." Expect `Power State` `On`. If step 81
    did not run, run it now (F0b), with its expectation.
    - **Open.**
83. **F1, a move while on (the owner, ask 2).** "In the projector's network settings, change the IP setting from
    automatic to manual: address `<the new address>`. Keep the mask, gateway and DNS as shown. Save, and tell me
    the time." Expect within about 60 s: `Last Action` `<hh:mm> Followed to 10.0.2.161`; `Projector Address`
    `10.0.2.161`; Connections » Network showing `10.0.2.161` after re-selecting the device, and again after
    closing and reopening the page (AF1 on the shape that ships). `Power State` stays `On` throughout, never `Off`
    (AF27), and `Attention` stays `None`. Then Actions » **Test Connection** (a read): `Last Action` `<hh:mm>
    Test: all ok, PJLink <n> s` (nothing named, so the MAC answering is the stored one). Copy the lines that say
    what triggered the follow: a `%2LKUP` from the new address (T1; the open question F12 of AFH1) or the search
    after the driver's next look (T3, at most 30 s after the move).
    - **Open.**
84. **F2, back to automatic with following Off.** (a) The Windows session sets `Follow Address` `Off`: the log writes
    the start line of step 80 again; copy it. (b) The owner, ask 3: "Set the projector's IP setting back to automatic, as it was,
    and save. Then put it in standby with the remote's power key, and tell me when it is off." Expect the
    projector back at its own address (`10.0.2.160`); an address it announces may show as an offer, `Attention`
    `Now at 10.0.2.160? Follow is Off` (unverified: nothing was read there); `Power State` `Off`, reported as
    turned off outside Control4 (true: the remote did it). Nothing is written: `Projector Address` stays
    `10.0.2.161`. (c) After `Power State` has read `Off` for a minute, the session sets `Follow Address` `On`:
    nothing is written, since the projector is silent.
    - **Open.**
85. **F3, a Control4 power-on of a projector that moved while in standby (the owner, ask 4).** "Pick the
    projector's source on a Navigator or the Halo, and tell me when the picture shows." Expect Wake-on-LAN by MAC,
    a `%2LKUP` from `10.0.2.160` about 26 s after the press, the reads there retried until PJLink answers (about
    42 s; G-1), then the write and the ARP confirmation: `Last Action` `<hh:mm> Followed to 10.0.2.160`, then the
    power-on landing with HDMI 2 about 55 to 75 s after the press (`<hh:mm> On: landed in <n> s, HDMI 2`; a
    projector that had not moved landed in 42 and 43 s in beta 5). No Power On Failed. `Projector Address`
    `10.0.2.160`, and Connections » Network shows it.
    - **Open.**

**What Round 3 shows.** Steps 83 and 85 passing means the two cases that matter most work on the house: a move while
on (FW1) and a move while in standby followed by a Control4 power-on (FW2). The round makes two follows, inside the
cap of 3 an hour. It ends where it started: the projector on its own DHCP setting at its own address, and the
binding there, so nothing needs putting back. The findings go to #77 and to Discussions with the placeholders: the
time of each follow, which trigger moved it, and whether the projector sent `%2LKUP` at an IP change with its link
up (AFH1's question, which sets the default of the fakes' `udp.lkup_on_address_change`).

**At any surprise, in this order** (the contract's §5.4):

1. The Windows session sets `Follow Address` `Off`. Searches, reads and writes stop at once (AF13), and a follow
   still waiting for its ARP confirmation undoes itself within 10 s (AF12).
2. The owner, one ask: "Set the projector's IP setting back to automatic, as it was." If it is in standby, he turns
   it on with its remote first.
3. If Connections » Network does not hold the projector's address, the session types it there (the address comes
   from Find Projector or from the coordinator). It waits until the projector answers there, then `Projector
   Address` reads it bare. If the follow caps hold (`flapping`), **Use This Address** bypasses them (AF11).
4. Beta 6 itself: leave `Follow Address` `Off` on the device until a fix, or go back to beta 5 by a desired-state
   pull request naming `v2.0-beta.5` build 65 and `deploy.py start`: an update in place, with no capability change
   since beta 5 and no reboot.

## What to paste back

For each step: the property texts as shown, what the Navigator, the remote
and the projector did, the times where asked, and the Lua output of the
device a step names (its Lua tab in Composer). When something differs from
the expectation, the exact wording matters: it tells us which code path
ran. Replace addresses, MAC addresses, the serial number and room names
with the placeholders of [`scaffold-design.md`](scaffold-design.md),
section 2.2.

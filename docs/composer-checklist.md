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
([`documentation.html`](../src/awol_projector/www/documentation.html)).
No build of v1 has been installed yet, so every step is **Open**. A step
marked **pending** expects the contract's default and names the hardware
or Composer check that may change it
([`v1-design.md`](v1-design.md#115-the-hardware-session-of-2026-12-03)).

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
own Control4 driver, and nothing of this driver installed.

## A. Install and update

1. Driver » "Add or Update Driver or Agent…", select `awol_projector.c4z`
   of the release, Open. For an update, expect "Update Succeeded: Drivers or
   agents were successfully updated: awol_projector.c4z" (the text Composer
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
   named "AWOL LTV-3500 Pro"; `Status` `No address: identify the projector
   under Connections ▸ Network`; `Power State` `Unknown`; no `[ERROR]` in
   its Lua tab; nothing sent to the projector (nothing in the Lua output
   with Debug Mode On). Read the room's end points at once and record
   whether Composer made the new device the Video End Point (K6); set them
   back if it did. **Pending K12:** the proxy name and how the device shows
   in the tree follow the proxy K12 chooses.
   - **Open.**
4. **Type the address.** Connections ▸ Network: the device's "Projector
   Network" row. Record Composer's exact wording for entering an address
   (the Documentation tab's section 3 is corrected to it). Enter
   `10.0.2.160`. Expect within seconds `Status` `Reading the projector at
   10.0.2.160…`, then the state (`On, HDMI <n>` or `Off since <hh:mm>`);
   `Projector Address` `10.0.2.160`; `Projector` `LTV-3500Pro, firmware
   V1.00.1A.20250506, name <the projector's name>`; `Control Ports`
   `PJLink: answering · 4660: answering · UDP 4352: listening (last
   <hh:mm>)` (**pending K9** for the last part); the row's network status
   online in Network Tools. The projector does not change.
   - **Open.**
5. **The MAC is learned.** With the projector on: `MAC Address`
   `00:00:5e:00:53:01 (learned <date> from the controller's ARP table)`.
   If it was off at step 4: `Attention` `Switch the projector on once with
   its remote so the driver learns its MAC, or type its wired MAC in MAC
   Address Override` until the owner switches it on with its remote (room
   free), then the learned text. Then Actions ▸ **Test Connection**:
   `Last Action` `Test Connection: PJLink answers (<n> s), 4660 answers,
   MAC …:53:01 (same), firmware V1.00.1A.20250506`; the projector does not
   change.
   - **Open.**
6. **Find Projector.** Actions ▸ **Find Projector**: within 5 s `Found
   Projectors` `10.0.2.160 00:00:5e:00:53:01 (this projector)` and `Last
   Action` `<hh:mm> Find Projector: 1 answer`; the address on the Network
   tab unchanged. (The search is a broadcast every
   PJLink projector on the segment answers: a read.)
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
   receiver's name on the input it feeds once step 34 is done). Only
   `Debug Mode`, `MAC Address Override` and `PJLink Password` are
   editable. No `Dev Server` in a release build. **Pending H7:** a `Power
   Off Method` row exists only if H7 found that Wake-on-LAN wakes the
   projector from both offs.
   - **Open.**
8. **The Actions tab:** four actions, in this order: Test Connection, Find
   Projector, Use This Projector, Use Previous Projector.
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
    **Pending Q1:** whether Control4 shows the projector on at `Starting`
    or only at `On`.
    - **Open.**
13. **Off, from the Navigator.** Room Off. Expect `Power State` `Turning
    Off`, then `Off`; `Status` `Turning off (<n> s)`, then `Off since
    <hh:mm>`; `Last Action` `<hh:mm> Off: landed in <n> s`; the projector
    in standby on the first press; the event Powered Off once. **Pending
    H7:** the off is the standby of the remote's power key by default; if
    H7 chose PJLink's full shutdown, the projector shuts down instead.
    - **Open.**
14. **From a Control4 remote and from programming:** steps 12 and 13 again,
    then three cycles of a source pick and Room Off with random pauses
    (the contract's AC9). Every command lands on the first press, and
    `Last Action` shows each landed.
    - **Open.**
15. **Commands during a power change.** Room Off while `Waking`: `Last
    Action` `<hh:mm> On cancelled by Off` and the projector off again once
    ready. A source picked while `Turning Off`: `Status` `Turning off; will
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
    it. Send Key Home (programming) or the Navigator's Home: `Current
    Input` `Android home or app (since <hh:mm>)`, `Status` `On, Android
    home or app`. Pick the source again: `Last Action` `<hh:mm> HDMI <n>:
    landed in <n> s`, the picture back. **Pending H23:** which back-panel
    port each input code selects.
    - **Open.**
18. **Keys from the Navigator** (the device's on-screen controls): Menu,
    the arrows, OK, Back. Each press: `Last Action` `<hh:mm> Key <name>:
    accepted`, the projector's menu moving once per press. A held arrow
    repeats and stops on release. Five quick presses: the extra ones
    `<hh:mm> Key <name>: dropped (another key was still in flight)`.
    Back until the picture is back. **Pending G1** (the keys) and **K12 +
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
    room's receiver or soundbar controls volume`.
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
    (`Control Ports` shows `UDP 4352: listening (last <hh:mm>)` with the
    time of the change; **pending K9**), otherwise within 30 s. Pick the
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
    answering as a projector at …` only after 3 minutes: not a step.)
    - **Open.**
26. **The address cleared:** `Status` `No address: identify the projector
    under Connections ▸ Network`, the row offline, nothing sent, `MAC
    Address` kept. Type it back.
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

The cutover of [`v1-design.md`](v1-design.md#92-the-cutover-sitting)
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
    unbound, not an end point. Way back: delete this device.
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

## What to paste back

For each step: the property texts as shown, what the Navigator, the remote
and the projector did, the times where asked, and the Lua output of the
device a step names (its Lua tab in Composer). When something differs from
the expectation, the exact wording matters: it tells us which code path
ran. Replace addresses, MAC addresses, the serial number and room names
with the placeholders of [`scaffold-design.md`](scaffold-design.md),
section 2.2.

# Status history

> Archive of `docs/status.md` as it stood on 2026-12-06 (cut 2026-12-08, #85): the narrative of the 2.0 betas, the issue-by-issue "Open" list, the owner's answered questions and the settings read on 2026-12-02. For the present read [`../status.md`](../status.md).

## Status of the AWOL projector driver (2026-12-06), as it was

The single page that says what is built, what runs on the house, and what is
open. Contracts and design notes keep their history; where they and this
page disagree about the present, this page and the code win.

**The house runs prerelease 2.0-beta.5 "Rachael", build 65, since 2026-12-06 (deploy issue #72). Release 2.0
(#75) now waits for beta 6 (#77), which switches automatic address finding and following on: its controller
checks (Round 1) passed on 2026-12-06, and beta 6 is being built; its install (Round 2) and the owner's test of a
real address change (Round 3) come next.**
**2.0** makes the driver a projector in Control4: the `projector` proxy (#42), Composer's IP tag (#43) and the
driver's own picture on Navigators, the app and Halo remotes (#40), all in a new package, `awol_ltv3500.c4z`,
"AWOL Vision LTV-3500 Pro Projector (community)". The contract is
[`projector-driver-design.md`](../projector-driver-design.md) (its evidence: research notes
[09](../research/09-projector-proxy.md) to [12](../research/12-navigator-halo-icons.md)). The owner decided on
2026-12-04: **projector only** (no further build of the tv package; `awol_projector.c4z` stays at 1.0, build 40,
on its GitHub release), and the new package's permanent file name and Composer name above. A released driver can
never change its proxy, so the house moved by a **cutover** (contract §7: a new device beside the 1.0 device, the
room moved to it, the 1.0 device deleted). Before 2.0, the house ran release 1.0 "Deckard", build 40, since
2026-12-03: `awol_projector.c4z`, a TV-type device (the `tv` proxy), which went to the house as `1.0-beta.1`,
build 36 (deploy issue #35), and was updated in place to build 40 the same evening (issue #38, Discussion #41).

**Beta 6, in progress** (2026-12-06, issue #77, branch `feat/follow-77`; contract
[`follow-enable-design.md`](../follow-enable-design.md)). The owner, asked whether 2.0 should ship with automatic
address finding and following still switched off in its code (so `Follow Address = On` only offered a moved
projector's address): "Turn it on, then ship." So 2.0 waits for a beta 6 that has them on and has been tested on
the controller.

- **Round 1 passed** (2026-12-06, 21:56 to 22:43; Discussion #80 and a comment on #77): the Windows session ran the
  probe checks of the contract's §3 on two throwaway probe drivers, `awol_probe_net` and `awol_probe_projector`, in
  a scratch room; the house device was not touched, and the project compared identical to its backup afterwards.
  Director read `3.4.3.727848-res`. K3b, the gate, passed on both shapes: at each write of a series
  `GetBindingAddress` read the written address and `GetDeviceMAC` the new host's MAC from the first read at 0.0 s,
  nil (never the old host's) at an address with no host, and the Network page showed the written address after
  re-selecting, reopening and Refresh; no callback reached the driver on its own writes. K3a (a page edit's false
  and true 3 to 5 ms apart), K3c (the write survived an update in place), K3d on both shapes (an empty binding takes
  a write, `""` clears it, the cycle write, clear, write works), K3e (no revert at the Network page's Cancel or at
  Back Up As 1 and 3 minutes after the write), K8 route 1 (one entry, keyed by the device's own id) and K16 (the
  VM's listener logged the controller's `%2SRCH` on UDP 4352) passed too. K3g: a one-shot `NetConnect` read
  `ONLINE` 7 ms later; not needed, so departure AF-D1 stands. Noted: an address a driver wrote into a binding that
  Composer had removed on the page is live in Director but missing from Back Up As files; one written over a typed
  address is stored, so the manual and the changelog advise typing an address after a clear rather than clicking
  Use This Address (whether a new device's adoption into a never-added binding is kept is not checked). The outcome
  is the contract's §4.2 **row 1**.
- **Beta 6 as built:** `config.lua` sets `ADDRESS_FOLLOW` and `ADDRESS_ADOPT` true, `MEASURED_OS = { "3.4.3" }`
  and `ADOPT_UNDO_CLEARS` true; `ARP_LAG_MS` 1000, `WRITE_READBACK_MS` 2000 and `EDIT_SETTLE_MS` 2000 stay as they
  were, `REVERT_MS` 0 and `WRITE_SURVIVES` true; `SHARE_UDP` stays off (AFK1, K8 with two devices and K9a cannot
  run on this house). The code adds the contract's §2.4: reads at a booting candidate retried at 10, 30 and 90 s
  (G-1), automatic following stopped for the run after two follows in a row that ARP did not confirm (G-10, the
  reason `ARP failed`), clearing an address the driver is still checking stops the device (G-9), and one start
  line in the log. No capability, connection, property, event, variable or command changes (`driver.xml`'s
  `<capabilities>` equal `main`'s), so the install is an update in place with no controller reboot.
- **Next:** the integration (`tools/check.sh`, `tools/e2e_projector.sh`, `tools/build.sh`), the pull request that
  closes #77, `v2.0-beta.6`, then **Round 2** (the install, the Windows session alone; checklist steps 78 to 81)
  and **Round 3** (a real address change of the house projector, the owner and the Windows session, the room
  free; steps 82 to 85). Then 2.0 (#75) is released from beta 6.
- **Found while building it,** both open and neither blocking beta 6: **#78** (with `ARP_LAG_MS` at 3 s or more,
  Composer putting an address back during a follow can send a proxy `OFF` before silence is confirmed; Round 1
  measured no ARP lag, so beta 6 ships 1000 ms and the case does not arise with it) and **#79** (a discovery pass
  running at an Off keeps retrying a refusing candidate for up to about 90 s; its results are discarded; low
  impact).

**Release 2.0, in progress** (2026-12-06, issue #75, branch `release/2.0-75`). The owner, after beta 5's power
check (Discussion #74): "lets drop #55 and 66 and ship it". **#55** (the PJLink session build 50 held; its cause is
still assumed, and the K14 variant that would measure it, checklist step 69, never ran) and **#66** (the e2e case
AC3, which fails about one run in three on the VM; CI does not run e2e) are closed as not planned. 2.0 "Rachael" is
released from what beta 5 is: no code change, docs only. The Documentation tab's 23 `PENDING` markers are settled
for the release ([`release-checklist.md`](../release-checklist.md) "The frame", item 2): a check that ran gives its
result, and one that did not run is written as the behaviour as built, saying plainly what was not measured
(the audio gate, PTK1 and PTK2, the address checks K3, K8, K16 and AFK1, K10, K14, and the rest of G1 and H23). The
changelog's `Unreleased` entry is the stable release's list since 1.0. Then: the Release workflow with version 2.0,
the desired-state pull request with `changelog.py stamp`, and an update in place over beta 5 (no `<capabilities>`
change since beta 5, so no reboot). *(2026-12-06, later: the release-prep pull request #76 merged, and then the
owner's "Turn it on, then ship" put beta 6 first (#77, above): 2.0 is released from beta 6, not from beta 5, and the
`PENDING` markers settled for it are settled again for automatic finding and following.)*

**Beta 5 on the house** (2026-12-06, build 65; deploy issue #72, Discussions #69, #73 and #74). Read before the
install (#69): nothing was bound to the three HDMI audio inputs, the audio inputs and outputs were all unbound, and
the room's audio end points and volume went to the receiver. The install (#73): Composer asked "Restart
Director?", the session answered Yes and Director did not restart; Composer kept listing all 12 connections until
the owner rebooted the controller from System Manager, after which the device has 9: 3000 to 3002 gone, AV In's
3003 the only audio input, the receiver still on video HDMI 2, the driver-proxy link and the room's Video End-Point
intact, no binding event, error or warning; Driver Version 65, `MAC Override`, `Follow Address` and `Input Delay
(s)` unchanged. AV In's audio input 3003, Optical Out 4000 and HDMI 2 eARC Out 4001 stay unbound. The owner's
power check (#74, which also covers beta 4's fixes): on in 43 s and 42 s (the second 44 s after an off landed),
HDMI 2 read back each time, off in 17 s with the power-off dialog confirmed ("OK pressed"); Attention None
throughout, Control Ports never "held", no "Instant updates off" after the off, no picture-blank warning, 0 errors
and 0 warnings; Control Ports read "UDP listen", and instant updates over UDP 4352 work: Current Input followed an
input change at once (read in the same round; #74's report does not record it); every value fits its field (the
longest, Projector, 36 characters).

**Beta 1 on the house** (2026-12-04, deploy issue #46, Discussion #49). Pull request #44 merged the 2.0 work,
`v2.0-beta.1` "Rachael" (build 45) was released, and the Windows session and the owner made the cutover in one
sitting; deployment 8280964932 records it, and the house is in sync. B1 passed (Composer's search lists the
package as Projector and IP, no "Restart Director?"), C0 to C9 went as written (no programming named the old
device; the room's end point moved to the new device), each of the owner's presses at C6 landed the first time (a
wake from off in 42 to 45 s, a clean off reported 18 s after Room Off, as 1.0), B3 passed (the new picture in the
Watch list on a Navigator, the app and a Halo), and within 9 s of the 1.0 device's deletion the new device held
UDP 4352 with Attention None. B4 could not run: the projector proxy's d-pad is not reachable from a Navigator or a
Halo, so departure D5 stays as written. #42, #43 and #40 are closed. What beta 1 built: the Lua of contract §5 (L1
to L5: the family of file names, UDP 4352 following the device that needs it, the proxy guard, "Also controlled
by", the d-pad's single press), the five native Navigator renders (N1 to N4) and the cutover brief of
`tools/deploy.py` (T2). The sitting left three issues.

**Beta 5, the plan** (contract [`hdmi-audio-design.md`](../hdmi-audio-design.md); issue #68, branch `feat/hdmi-audio-68`,
pull request #70; on the house since 2026-12-06, above). The owner,
2026-12-06: Composer shows three HDMI video inputs and three HDMI audio inputs on the projector; "eliminate the 3
hdmi audio inputs, it is not usual to have that. hdmi is assumed to be both video and audio". Beta 5 removes the
audio inputs 3000 to 3002 and keeps AV In's stereo input 3003; `audio_consumer_count` goes from 4 to 1; a
`SET_INPUT` that names 3000 to 3002 still selects HDMI 1 to 3. Control4's update guide asks that an update only add
connections, so this is departure D7, the owner's, once: he decided to skip the probe round first planned, since
nothing in the house project is bound to those inputs. The count is a `<capabilities>` change, so the install is
an update in place followed by the owner's reboot from System Manager; the Windows session reads the device's
Connections before and after (checklist section N, steps 75 to 77).

**Beta 4 on the house** (2026-12-06, build 61; contract §12, H1 to H6; issue #61, pull request #62, deploy issue
#65). The evidence was #55's last comment (build 57 on the house, 2026-12-05: Composer's log with Debug Mode Off and
three property readings) and the owner's decisions D1 and D2 of 2026-12-05 in #61. No `<capabilities>` or
connection changes, so an update in place with no reboot, recorded as deployed. #61 is closed; #55 stays open for
K14 (H6). The install round (Discussion #67): one "Update Succeeded" dialog, Driver Version 61, no driver error or
warning in the 20 minutes after it; on a 1280 × 800 screen, Composer maximized, every value and label fit its field
(the longest, Projector, 36 characters); `MAC Override` held the value typed under the old name, and the three old
rows were hidden. *(2026-12-06: #55 was closed as not planned without K14, above.)*

- **H1, the boot "held by another client" and the 17 G2 warns (#55).** In standby the OFF poll's PJLink connect
  never completes, and the house's controller (OS 3.4.3) delivers the cancel's `OnError` late or never
  (inferred), so beta 3 took every pending connect 0.5 s old for a held thread and warned of its own cancelled
  connect each 120 s. A pending connect is now never a hold (`pjlink_slow`, no own-connection check), the hold
  counts from `OnConnect`, a list of cancelled connects alone logs at debug, a cancelled connect that completes
  after all is written to and closed at once, and Attention's `pjlink_held` waits for a second rest of the run of
  busies (`health:copy().rests >= 2`): a starting projector raises none, a real holder about 40 to 60 s later
  than in beta 3. Status keeps "(PJLink busy)".
- **H2, "Instant updates off" after a Control4 Off.** The power-off dialog read (`ERR3`, read as Android) counted
  as a missed `%2INPT=` datagram. A miss now counts only for a change from one input to another seen while
  steadily On.
- **H3, the `picture: blank Off` warns and the lost unblank.** Normal results log at info; an unblank that could
  not run at ready because PJLink was not usable waits for PJLink, at most 120 s, and runs once.
- **H4 (D1), every property value in 40 characters.** In a Composer window 1280 px wide the value field is 243 px,
  about 41 characters; beta 3's rows fitted a wider window (G3) and the house showed Control Ports (52 characters),
  Projector (54), MAC Address (49) and Inputs (48) cut. `texts_reasons.WIDTH` is now 40, `FIELD` 1850 (beta 3's
  calibration of 46 units a character, less 3 % for Composer's font, [derived]) and `PHRASE_MAX` 20, pinned and
  checked by `tests/spec/row_width_spec.lua` for every text the Lua can produce. Each row has a short-text rule
  (Control Ports "PJLink ok, 4660 ok, UDP listen", Projector "LTV-3500Pro · fw 20250506", MAC Address
  "00:00:5e:00:53:01 ARP 2026-12-03", Inputs "HDMI 2: AV Receiver · 3 free", Last Action "HH:MM subject: reason",
  Power-On Timing "21:02 C4 up 31s ready 41s HDMI 2 42s"); the reason codes keep their names and their phrases
  are at most 20 characters. What a short word means is the Documentation tab's (its new table "Short words"),
  and the detail goes to the log through one `texts.*_log` function per row (`status_log`, `ports_log`,
  `projector_log`, `mac_log`, `inputs_log`, `found_log`, `timing_log`). Where §12's table and the 40/1850 limits
  disagree, the limits win: the departures are in the texts' comments and the pull request.
- **H5 (D2), three labels renamed.** "MAC Address Override" is now "MAC Override", "Find And Follow Address"
  "Follow Address" and "Input Switch Delay (s)" "Input Delay (s)" (Composer's label column holds about 18
  characters). The old properties stay in `driver.xml`, hidden at every late init; each non-default old value is
  copied once into the new property at the first start (`awol.renamed` records it), and the old property is kept
  in step so a downgrade to beta 3 shows what was set last. The Documentation tab, the cutover brief of
  `tools/deploy.py` (C1 types into the new labels; C0 still records the 1.0 device's own) and the checklist use
  the new labels.

**Beta 3 on the house** (2026-12-05, build 57; contract §11, G1 to G4; pull request #56). An update in place
with no reboot, like beta 2. Where its texts are quoted below, beta 4 shortened them (H4).

- **#55 (G1, G2), the held PJLink session.** On the house, build 50 held the projector's only PJLink session from
  a power-on at 17:31 until its Lua restarted (17:46), and blamed "another system". **The cause is assumed, not
  measured:** a controller `Close(false)`, made from a timer (tcp_tx's greeting deadline) on a connection that has
  read nothing, may keep the socket, so the projector greets it later and waits for its line for ever (FW 08
  R2.1). `tests/spec/pjlink_leak_spec.lua` and the e2e check model that Close ([assumed]) and fail on build 50
  only under it; the house's sequence and its variants pass on build 50, and no path of build 50 that leaks under
  the Close the SDK describes has been found. So G1's "find the path" stays open until the K14 variant of
  [`tools/probes/README.md`](../../tools/probes/README.md) (a Close from a timer, a `ReadUntil` pending, on an
  established connection that has read nothing) has run on the controller (checklist step 69), and #55 stays open
  for it: pull request #56 refers to #55 and does not close it. *(2026-12-06: the owner dropped #55, closed as not
  planned; step 69 never ran and is optional, so the cause stays assumed. Betas 3 to 5 showed no lasting hold on
  the house.)* **Beta 3 no longer depends on such a Close:** a
  connection given up at its greeting gets a harmless `%1CLSS ?` written before anything can close it, so the
  projector answers and closes it itself (assumed from FW 08 R2.1 and true of both fakes; not yet seen on the
  unit). Every PJLink connection the transport closes once it is established carries a line first (the
  caller's or that read, also at a greeting the driver declines: a password it does not send there, or an
  address the binding has left, which gets nothing of the caller's), except one greeted `PJLINK ERRA`, where
  the projector refused the session and waits for no line, and is closed with flush, so the line goes
  before the close (`Close(false)` drops a queued write, API `14_lua_tcp_client/_2-Close.md`). G2 is the safety net: one PJLink connection per host at a time (the bound exchange and a read of another
  host may run together), each ended on its reply, its error or a hard cap, and, before any busy, refused or
  "another system" verdict, a check of the driver's own connections that were closed with nothing on them (closed
  again, nothing written after a Close, logged once at warn, one retry). That list now holds only connects
  cancelled before they were confirmed, connections whose every harmless write raised, and unlined clients whose
  Close raised. Known edge, left unfixed: a `Write` that raises inside `OnRead` leaves that connection closed in
  the callback with nothing on it and unlisted (not what #55 suspects).
- **#55 (G3), rows that fit.** The owner's screenshot of 2026-12-04 showed Last Action, Attention, Control Ports,
  Power-On Timing and Inputs cut off. Measured on it: 75 characters of Last Action and 74 of Attention show
  before the cut, 69 of the Inputs row (heavy in capitals and digits); every read-only row now keeps to 65
  characters (`texts_reasons.WIDTH`, the narrowest less 4) and, since the field cuts at a width in a proportional
  font, to 3200 units of an Arial-metric width table (`texts_reasons.FIELD`: the five cut-off rows measure 3305 to
  3363 in it, the review's calibration, less about 4 %), with each variable part at its longest (an address of 15
  characters, a device id of 5 digits, times in the hundreds of seconds, the longest input, reason, room and model
  words, and every free-form name also in wide capitals: `texts_reasons.name` cuts a name by characters and by
  width, and Inputs shares the field by both), which `tests/spec/row_width_spec.lua` renders and checks,
  unfitted. Found Projectors and Attention keep as many items as fit and count the rest ("+2 more"); Inputs
  lists the bound inputs and then the free ones, cutting long device names with "…"; Power-On Timing keeps the
  first answer, ready, the input and "told" first and leaves out the stages that do not fit, with no count;
  Control Ports keeps its three ports in short words; Attention with several items shows their titles and
  logs every line at info when the set changes and again when Debug Mode is switched On; a reason phrase is 26
  characters at most. The texts that suggest Use This Projector keep the step that makes it safe, since the click
  takes the MAC at the bound address: "Another LTV at {address}: type it, then Use This Projector", "{address} is
  another device: replaced? Use This Projector", the reason "another unit: type its IP"; "Several found" asks for
  the address only, since no row holds a whole MAC when several answer (the manual points at the projector's
  Settings ▸ About ▸ Information). A last-resort cut
  (`texts_reasons.fit`) holds any row inside the field for a value nobody foresaw. The manual's tables give the
  meaning of every short text (every Last Action form, every reason, every Control Ports word and Test
  Connection's own `resting` and `unusable`, every Status and every Attention line with its title), and
  `texts_spec` checks that the manual quotes each word for word.
- **#52 (G4), beta 2's leftovers.** Items 3 to 6: `GET_DEFAULT_INPUT` is described everywhere as the proxy's
  initialization (PP 18/_7, 28/_7), never a page load (proxy.lua, driver.lua, this page, checklist step 66); the
  changelog's UDP 4352 entry quotes its texts with the conditions under which each shows; the manual's Inputs
  row gives the last-resort read's timing for each power state, the projector in standby included (a poll every
  minute that gets no answer still counts); `family.lua`'s `shape()` prints a key as it is only when it is a
  whole number or a field name of the two calls' documented answers. Items 1, 2 and 7 are the power and e2e
  agents'.

**Beta 2 on the house** (2026-12-04, deploy issue #54). Pull request #51 merged beta 2 (contract §10, E1 to E6),
`v2.0-beta.2` "Rachael" (build 50) was released and installed in place, with no reboot. What it built:

- **#47 (E1), the power-state bounce.** An Off during a wake, or soon after an On landed, made Power State
  alternate between Turning Off and On every 2 s (one off took 52 s). From an Off until it lands Power State is
  to read only Turning Off and then Off, and an Off that cancels a wake after Wake-on-LAN went out finishes
  through the normal off path once the projector can take the standby, not as "turned on outside Control4".
  The standby is a 4660 frame, so an Off during a wake or just after an On goes once 4660 opens (15 s or more
  after PJLink first answers on the unit) and lands about 20 s after that, not 18 to 20 s after the first answer
  as E1's last sentence reads; the manual, the changelog and checklist step 65 say so.
- **#48 (E2 to E5), the small findings.** Built on the branch: Composer's `SET_DEFAULT_INPUT` naming binding 0 at
  every page load is logged at debug only, so Last Action keeps the real last action (E2); Status, Control Ports
  and Attention name a 1.0 device "the 1.0 device N (awol_projector)" (E3; beta 3's G3 shortens it to "1.0 device
  N" in Status and Attention, while Control Ports names the device by its id alone, "left to N"); no text depends on Director reporting
  another device's address, which it did not at the cutover: while another device of the family is in the
  project and UDP 4352 cannot be bound, Control Ports, and Status while the device has no address and looks for
  the projector by itself, read that another device of this driver family, or another driver, holds UDP 4352
  (hedged as the Attention item is: two devices of this driver beside another vendor's projector driver both
  fail to bind), with L2's advice, and the raw shape of both lookups is logged once at info for K8/PQ4, every
  key that is not a whole number or a documented field name printed only as its length (E4; the allow-list is
  beta 3's, #52 item 6); the Inputs row follows binding changes through Director's OnPIP event (registered at
  late init), the proxy's `BINDING_CHANGE_ACTION` should
  it arrive, Composer's page load (the `SET_DEFAULT_INPUT` naming no input of E2), and, as a last resort, a
  refresh of the rows once the last read is a minute old, which comes within about two minutes while Power
  State reads On or Off, not while it reads Not Answering (the polls back off to five minutes) and not while the
  device has no address (E5). The row is also read at the proxy's `GET_DEFAULT_INPUT`, which is no page load:
  the projector and tv proxy pages say the proxy sends it at its initialization (PP 18/_7, 28/_7). The manual
  and the changelog follow.
- **#50 (E6), the icon.** Every size redrawn as a crisp, symmetric low-poly figure in two tones of dark grey; the
  owner sees the sheets at 100 % on light and dark backgrounds before the release (N5).

The same evening the house showed #55 (above); the owner keeps beta 2 on the house until beta 3 ships, and a
reinstall of build 50 in place clears a stuck session. The looks at an Off during a power-on (#47, checklist step
65) and at the Inputs row after a connection change (#48, step 66) are open.

**The record of version 1, 2026-12-03** (the paragraphs below, to "Scaffolded", are kept as that day left
them, with dated notes where they no longer hold). The driver of [`v1-design.md`](../v1-design.md) is written and merged to `main` with the amendments of
2026-12-03 (the frame and the icons, then the three features: power-on timing #24, address finding and
following #25, and audio, built dormant, #26), and its specs run against the fake projector of
[`fake-projector-design.md`](../fake-projector-design.md), in fake time. On 2026-12-03, from 09:31 to 11:20 EST,
the checks of parts B and C of the contract's section 11.5 ran against the owner's LTV-3500 Pro from the
VM with `tools/hwcheck.py`, the owner in the room; no build of the driver was involved. **The settling pull
request (issue #30, this page's change)** folds the results in: the confirming OK on the power-off, the
measured constants, the pending rows the session settled, the manual and the documents (decision V68 and
the "Results" of
[section 11.5](../archive/v1-design-history.md#115-the-hardware-session-of-2026-12-03)). **Next:** part A, the Composer probes
(K1 to K20, PTK1, PTK2, AFK1), through the Windows session; then the dev-loop check on the settled frame
(v1 section 11.4) and the first beta, `1.0-beta.1`, which is the first build of the real driver installed
anywhere. Until then no build goes on the house. *(2026-12-04: `1.0-beta.1` and 1.0 went to the house on
2026-12-03 evening before part A ran, with its pending rows at their defaults; for 2.0, K12 and K17 are
replaced by the checks B1 to B4 of [`projector-driver-design.md`](../projector-driver-design.md) §9, and the
rest of part A stays open.)*

**What the hardware session found** (v1 section 11.5, "Results"; placeholders for every address).

- **The complaint's cause is confirmed.** With the stock driver armed, a PJLink greeting took 13.0 s and
  27.5 s; with its address cleared, every greeting came in 0.01 s. The projector serves one PJLink client
  at a time and the stock driver's kept connection held that thread.
- **Off means off the network, and Wake-on-LAN undoes every off.** After the remote's power key, 4660
  `Power_Off` and `%1POWR 0` the unit answers no ping, ARP or port from about 5 s on, for 3 minutes, and a
  wake burst brought it back from each (nine wakes: a ping at 17.6 to 20.6 s, PJLink at 41.2 to 42.6 s;
  the source picture shows at 30 to 33 s, about 10 s before PJLink answers; the second control port
  answered once, at 58 s, and not in the reads of the other eight wakes, so the driver looks at
  both ports while it waits and takes the first answer, which was PJLink every time).
- **The off is quicker with an OK.** `Power_Off` raises the remote's power-off dialog (PJLink reads `ERR3`
  while it is up), which turns the unit off by itself after 23 s. The owner's idea, one OK (`k01sU004`)
  on the same link, ended it at once: the ports closed 5.6 s after the key. The driver now does this
  (V68): the projector is dark about 6 s after the command, and Control4 is told it is off at about 20 s
  (the unit refuses connections for about 5 s after its ports close, which is not silence, and silence
  needs two checks at least 5 s apart; about 38 s without the OK), measured on the shared fake with the
  real modules. `%1POWR 0` is an immediate off with no dialog, but one boot after it came up squashed (fixed by
  re-selecting the zoom), so it is not the default.
- **The earliest input set lands.** `%1INPT 31` sent at the first PJLink answer landed on the first try in
  all four boots, read back at 2.3 s with no revert in 15 s, and the unit already reads its Default Source
  (HDMI 2) with a picture at that first answer. So the boot settle is 1 s and the input margin 0, and the
  wake and boot windows are 120 s (V68).
- **Smaller facts.** `AVMT 11` blanks and `10` restores, the blank survives a source change, an off and a
  wake; the projector sends `%2POWR=1` and `%2LKUP` 25.6 s after a wake and `%2INPT` at each input change,
  nothing at the off; a 4660 link kept idle for 5 minutes stays open; a unicast or broadcast search gets
  one answer with the wired MAC; Settings, Back, Home and OK work, `%2RCNC 9` answers `ERR2`; each volume
  step is one level, acknowledged in 25 to 35 ms; `%2IRES ?` is harmless and answers `null` with no signal.
- **The projector's menu:** Default Source HDMI 2, CEC off, HDMI Auto Detect off, no sleep timer, no
  fast-boot item; its audio output was eARC and is now S/PDIF.
- **Not run:** part A, C12b (a static address and back), C14 (the optional checks) and H31 (mute, moot in
  this room).

**The owner's answers of 2026-12-03, and the amendments.** He replied to a
numbered list of twenty questions; [`v1-design.md`](../v1-design.md) section 13.1
gives each reply and matches it by its number. Control4 is told the projector
is on at its first answer, and he asked for a way to set a delay by hand for
the rest of the chain's sequencing (reply 3; the design reads that as a delay
on the proxy's `ON` only; at about 09:25 EST he answered Q14: hold the chain's next item until
the projector is completely online); the driver
finds the projector's address by itself and follows it when it changes
(reply 11), and the dealer's typed address always wins (the address contract's
rule AF2, not part of his reply); the 30 s start-up guard
stays, as his choice (reply 4, "yes", to ignoring an `ON` in the first 30 s
after a controller restart while the projector is off), which the contract
records as a departure from the rule; he was not asked to call it an exception
(if the check K10 later shows it unnecessary, he is told before it goes, v1
V45), and an `ON`
an update interrupted is finished, only a power-on resuming (replies 10 and 20);
other AWOL lines are refused (reply 12); `tv` is the proxy unless the Composer
check shows otherwise (reply 13); no IR as the goal (reply 8; if the network
cannot power it on, it is decided then); the driver is to be
"fully AV compliant to C4 best practices" (reply 17, which the contract reads
as yes to volume; at about 09:25 EST he answered Q8: yes, offered, built switched off until the
audio gate passes); and the icon is the projector itself, a faceted grey figurine
(after four rounds, his choice at 13:05 EST: "go with round 2 icons"; the pixel art of a film's
machine that his first brief asked for was turned down). **Reply 9 was a reading, not an answer:**
asked whether the laser
goes on at every Control4 power-on when the picture was left blanked, he wrote
that he did not understand the question (the laser goes on, he said, when a
video zone is invoked in the Navigator, and the chain's power-on is Control4's
orchestration); it was explained to him again in chat (06:22) and put again in
plain words (10:41 UTC), and at about 09:25 EST he answered Q3: yes, unblank,
so the unblank stays on as built. The unit showed HDMI 2 (reply 5; the read-only probe's
`INPT ?` answered 32), the receiver is a Denon AVR-X2600H (reply 6) that feeds
the projector's HDMI 2 (reply 5, and his answer to the coordinator's first
questions, 2026-12-02 evening, item 4, which puts the projector on the
receiver's primary output), and no PJLink password is set (reply 7: the
password test is skipped; the read-only probe's greeting was `PJLINK 0`, none
set).

**What is merged, and what is next.** The v1 contract and the documents beside it
([`power-timing-design.md`](../power-timing-design.md),
[`address-follow-design.md`](../address-follow-design.md), [`icons-design.md`](../icons-design.md),
[`av-compliance-review.md`](../av-compliance-review.md), indexed in [`README.md`](../../README.md)) are built: the frame
and the icon files first (pull request 1), then the three features, each automatic behaviour dormant behind a
switch until a check measures it (pull request 2). The settling pull request (#30) sets what the hardware
session measured; the address finding and following (`ADDRESS_ADOPT`, `ADDRESS_FOLLOW`) and the audio frame
(`AUDIO_FRAME`) stay off in the first beta, because part A and the audio checks have not run. Then, in order:
part A through the Windows session (probes in scratch rooms, deleted afterwards), the settling of whatever
part A decides, the dev-loop check on the settled frame, `1.0-beta.1`, and the cutover from AWOL's driver
described in the manual. **No build of the real driver is installed anywhere**, and nothing the driver
sends has met the projector yet: the session's lines were sent by `tools/hwcheck.py`. *(2026-12-04: no
longer so; see the first paragraph of this page and "What runs on the house".)*

**Scaffolded on 2026-12-02.** The repository
`corytron/c4-awolvision-driver` (public, Apache-2.0) was created on
2026-12-02 and is being set up with the process and tooling of the author's
Hue driver, adapted the way his Modern Forms driver adapted it first (issue
#1, contract [`scaffold-design.md`](../scaffold-design.md)): one check script
for this machine and CI, the four required CI jobs, attested releases from
`main`, the house's desired state in
[`deploy/house.yaml`](../../deploy/house.yaml), the changelog, the link check,
the dev loop and the Windows session's Composer automation. There is no release, and no build of this driver has run on a controller. *(2026-12-04: 1.0 was released and installed on 2026-12-03.)*

## What runs on the house

- **Prerelease 2.0-beta.5 "Rachael", build 65**, one device of
  `awol_ltv3500.c4z` (the `projector` proxy), updated in place on 2026-12-06
  and then loaded by the owner's reboot of the controller from System
  Manager: `deploy/house.yaml` reads `release: v2.0-beta.5`, `build: 65`,
  `drivers: awol_ltv3500`, and the environment `house` records it as
  deployed (deploy issue #72, Discussion #73). Beta 4 (build 61, deploy
  issue #65), beta 3 (build 57, #59) and beta 2 (build 50, #54) came as
  updates in place with no reboot. The device's connections no longer
  include the three HDMI audio inputs (#68); AV In's audio input 3003,
  Optical Out 4000 and HDMI 2 eARC Out 4001 are unbound, and the room's
  audio goes to the receiver. `Follow Address` is On and `MAC Override` is
  set. Before beta 2, `v2.0-beta.1` (build 45) replaced the 1.0 device by
  the cutover of [`projector-driver-design.md`](../projector-driver-design.md)
  §7 (deploy issue #46, Discussion #49): the new device is the room's Video
  End Point, fed by the receiver into its HDMI 2, and the 1.0 device is
  deleted. Beta 6 (#77) and then release 2.0 (#75) go on as updates in
  place over it, with no reboot.
- **Until 2026-12-04: release 1.0 "Deckard", build 40**, one device of
  `awol_projector.c4z` (the `tv` proxy), since 2026-12-03 (deploy issue #38).
  It came as `1.0-beta.1`, build
  36 (#35), and was updated in place to build 40 with one "Update
  Succeeded" dialog, no "Restart Director?" and no reboot. Read back then
  (Discussion #41): Driver Version 40, Debug Mode Off, Status `On, HDMI 2`,
  Attention None, Control Ports `PJLink: answering · 4660: not tried yet ·
  UDP 4352: listening` (1.0's words), and no Lua error. That this device is the room's
  Video End Point, fed by the receiver into its HDMI 2, was the owner's word;
  step C0 of the 2.0 cutover read it in Composer and moved both to the new
  device (Discussion #49).
- **AWOL's own device** stays in the project, switched off and unchanged.
- **Controller:** OS 3.4.3, managed with Composer Pro 3.4.2 on the Windows
  machine.
- **The projector:** an AWOL Vision LTV-3500 Pro (model string
  `LTV-3500Pro`, firmware build 20250506, read from the unit on
  2026-12-02), on wired Ethernet, with its network control (PJLink, no
  password) switched on. Its Wake-on-LAN setting is not known (it cannot be
  read over the network); the owner said on 2026-12-02 that its PJLink
  "remote IP" field is set to the controller, and the menu itself has not
  been read, so neither setting is confirmed until the owner's menu read
  (H18, [`edge-cases-projector.md`](../edge-cases-projector.md)). The hardware
  session of 2026-12-03 settled most of it: Wake-on-LAN works, the menu reads
  Default Source HDMI 2, CEC off, HDMI Auto Detect off, no sleep timer. It
  runs on this project's 2.0 betas since 2026-12-04 and on its 1.0 from
  2026-12-03; before that it ran on AWOL's
  own Control4 driver, whose commands often land only on the second press,
  power on and off included: the reason for this project (`CLAUDE.md`).
- **Its place in the system:** an AV receiver switches the sources and
  feeds the projector one HDMI input; source switching and audio are the
  receiver's.
- Nothing in this repository touches AWOL's driver, its programming or the
  projector's settings; the driver never changes another device (the 2.0
  contract's L7).

## On GitHub (read 2026-12-06)

- **Releases:** `v1.0-beta.1` (build 36, a prerelease), `v1.0` "Deckard"
  (build 40, Latest), and the prereleases `v2.0-beta.1` to `v2.0-beta.5`
  "Rachael" (builds 45, 50, 57, 61 and 65). `v2.0-beta.6` is next (#77),
  then 2.0 itself (#75).
  The environment `house` records every install.
- **Discussions** hold every report so far (#6 to #80: the scaffold, the
  research, version 1, the hardware session, the 1.0 release and its install
  round, the 2.0-beta.1 cutover round, the reports and install rounds of
  betas 3 to 5 with the owner's power check on beta 5, and beta 6's Round 1,
  #80).
- **`main`** holds 2.0-beta.5 (pull request #70), its desired-state
  commit (#71) and the 2.0 release's documents (#76); beta 6 is on
  `feat/follow-77`.

The settings below were read on 2026-12-02:

- The repository is public, Apache-2.0, with Discussions on (GitHub's
  default categories: releases in Announcements, reports in Show and tell or
  General, decisions in Ideas) and the wiki off; auto-merge and deleting
  head branches on merge are on.
- Secret scanning with push protection, Dependabot security updates and
  private vulnerability reporting are on; the Actions token is read-only and
  cannot approve pull requests.
- The environment `house` exists. The tag ruleset "Protect release tags" is
  active.
- The project board is user project 4, "AWOL projector driver" (public).
- Labels: exactly those of [`.github/labels.json`](../../.github/labels.json),
  `projector-api` and `hardware` among them.
- `main` is protected: pull requests only, the four CI checks required, the
  branch current, administrators included. CodeQL's default setup for Python
  and Actions is on.

## Open

Every open item is an issue (`gh issue list --state open`); this list says
where each stands on 2026-12-05, and #75 to #79, #72, #68, #66 and #55 on 2026-12-06.

- **#77** Beta 6: automatic address finding and following on (contract
  [`follow-enable-design.md`](../follow-enable-design.md)). Round 1 passed
  (Discussion #80), `config.lua` is set for its row 1, and the code of
  G-1, G-9, G-10 and the start line is written; open: the integration, the
  pull request, `v2.0-beta.6`, Round 2 (checklist steps 78 to 81) and
  Round 3 (steps 82 to 85).
- **#78** Follow: an `ARP_LAG_MS` of 3 s or more can send a false proxy
  `OFF` before silence is confirmed (lifecycle case CT13). Beta 6 ships
  1000 ms, since Round 1 measured no ARP lag, so it does not arise there;
  open for a fix in a later release.
- **#79** Follow: a discovery pass keeps retrying a refusing candidate for
  up to about 90 s after an Off; the results are discarded and nothing is
  written. Low impact; a clean cancel needs a pass-level abort in the
  finder. Open.
- **#75** Release 2.0 "Rachael": the Documentation tab's `PENDING` markers,
  the changelog's `Unreleased` entry and the release notes' "What you get"
  and "Requirements" written for the stable release (pull request #76,
  merged); it now waits for beta 6 (#77) and its Rounds 2 and 3, and is
  released from beta 6; then the Release workflow, the desired-state pull
  request and the update in place.
- **#68, #72** 2.0 beta 5: the three HDMI audio inputs removed (contract
  [`hdmi-audio-design.md`](../hdmi-audio-design.md), departure D7), merged in
  pull request #70, released as `v2.0-beta.5` and installed in place with
  the owner's reboot (deploy issue #72, Discussions #69 and #73): closed.
- **#66** The e2e check's AC3 (PJLink held, the input through 4660 within
  5 s) fails about one run in three on the development machine (run alone it
  passes). CI does not run e2e, so nothing is blocked, but `tools/check.sh`
  is not reliably green on the VM. Closed as not planned on 2026-12-06 (the
  owner: "lets drop #55 and 66 and ship it"); to be reopened if it starts
  hiding real failures.
- **#55** Closed as not planned on 2026-12-06, the same decision, without
  the K14 variant (checklist step 69, now optional): betas 3 to 5 showed no
  lasting PJLink hold on the house, and the cause stays assumed. The
  entry below keeps its history.

- **#55, #52** 2.0 beta 3: the PJLink session build 50 held, the harmless
  read that no longer leaves it to the controller's Close, and the safety
  net (#55, G1 and G2), the rows that fit Composer's field (#55, G3) and
  beta 2's review leftovers (#52, G4). Contract
  [`projector-driver-design.md`](../projector-driver-design.md) §11; one branch
  (`fix/beta3-55`) and one pull request, #56, which closes #52 and refers to
  #55. Open: the integration, `v2.0-beta.3` and its install in place (the
  first section of this page); and #55 itself, whose cause is assumed until
  the K14 variant has run on the controller (checklist step 69).
- **#47, #48, #50** 2.0 beta 2: closed, merged in #51 and on the house as
  `v2.0-beta.2` (build 50, deploy issue #54). Checklist steps 65 and 66 (an
  Off during a power-on, the Inputs row after a connection change) wait for
  a sitting. *(2026-12-06: neither ran as a step before 2.0.)*
- **#42, #43, #40** Version 2.0, the projector driver: the `projector` proxy
  in the new package `awol_ltv3500.c4z`, Composer's IP tag and the
  Navigator, app and Halo pictures (contract
  [`projector-driver-design.md`](../projector-driver-design.md), research
  [`09`](../research/09-projector-proxy.md) to
  [`12`](../research/12-navigator-halo-icons.md)): closed, merged in #44 and on
  the house as `v2.0-beta.1` since the cutover of 2026-12-04 (#46, Discussion
  #49). The 2.0 codename and its blurb are in `.github/codenames.json` and
  `.github/codename-notes.json`.
- **#61** 2.0 beta 4 (rows in 40 characters, three short property names,
  beta 3's findings): closed, merged in #62 and on the house as
  `v2.0-beta.4` (build 61, deploy issue #65, Discussion #67).
- **#35, #38, #46, #54, #59, #65, #72** The installs of `1.0-beta.1` (build
  36), 1.0 (build 40), `2.0-beta.1` (build 45, the cutover), `2.0-beta.2`
  to `2.0-beta.4` (builds 50, 57 and 61, in place) and `2.0-beta.5` (build
  65, in place with the owner's reboot): closed, recorded as deployed.

- **#1** The scaffold: closed, merged in #3. Left from it: the first triage
  of the code scanning alerts and the first Discussion.
- **#2** The v1 research: the notes on the projector's network control,
  AWOL's own driver, PJLink and Wake-on-LAN, the firmware and the Control4
  side are in [`research/`](../research/00-summary.md), and the edge cases in
  [`edge-cases-projector.md`](../edge-cases-projector.md) and
  [`edge-cases-control4.md`](../edge-cases-control4.md), the checklist in
  [`c4-av-guidelines.md`](../c4-av-guidelines.md), and a second read of the
  firmware in [`research/08-firmware-reread.md`](../research/08-firmware-reread.md)
  (the second control port reads nothing back). Still open under this
  issue: the hardware and Composer checks.
- **#8** The fake projector: closed, merged in #9 (and #11, a race in it,
  in #12).
- **#10** Version 1: closed by #37, released as 1.0 "Deckard", build 40.
  Still open from it, under #2: part A, the Composer probe packages (K1 to
  K20, PTK1, PTK2, AFK1; for 2.0, K12 and K17 give way to B1 to B4), and
  the pending rows they decide (the audio frame, the address switches, the
  delay property).
- **#24, #25, #26, #27** The power-on timing, the address finding and
  following, the audio frame (dormant) and the icon: merged. #25 and #26 stay
  off until their checks have run. *(2026-12-06: 2.0 ships them that way: the
  driver searches and offers but never sets or follows the address by
  itself, no volume or mute, and `Power On Delay (s)` as built, with the
  manual and the changelog saying what was not measured, #75.)* *(2026-12-06,
  later: the owner's "Turn it on, then ship" (#77) reverses that for #25:
  Round 1 measured the controller's side on OS 3.4.3, and beta 6 sets and
  follows the address by itself there.)*
- **#30** The settling pull request: the confirming OK on the power-off, the
  measured constants and the documents of the hardware session (v1 decision
  V68).
- **The 1.0 codename**: Deckard (the owner approved it on 2026-12-03);
  `.github/codenames.json` and `.github/codename-notes.json` hold it and its
  blurb, which the release tooling requires before any 1.0 build. 2.0's
  name and blurb are in the same files.

## Open questions for the owner

**Answered on 2026-12-03** (the numbered list of twenty in the morning, v1 section 13.1; then, at about
09:25 EST, as the coordinator relayed it in summary, section 13.1a): **Q3**, the laser at a power-on,
yes; **Q8**, volume, yes, offered (built switched off until the audio gate passes); **Q14**, the delay,
hold the chain's next item until the projector is completely online; **Q16 (a) and (c)**, the projector's
menu (Default Source HDMI 2, discrete inputs wanted, CEC off, HDMI Auto Detect off, no sleep timer, no fast
boot) and his marks in the session; and, at 13:05 EST, **Q15**, the icon: round 2, the projector itself
as a faceted figurine in its real grey. Q17 does not arise (no revert was seen). The 30 s start-up guard
was answered earlier (his reply 4: keep).

Still open, and none of it blocks a build:

- **Q16 (b), the receiver's menu.** Which HDMI output is set for ARC or eARC, and whether the receiver calls
  its connection eARC or ARC (K20). Not asked; the projector's audio output is now S/PDIF, so nothing waits
  on it, and the Windows session reads what Composer shows of the receiver's driver.
- **Q18, AFH1 (optional).** When the room is free, may the projector's network menu be set to a static
  address and back, with the cable out for 10 s? Recommended: yes if time allows; the driver is correct
  without it. Not asked.
- **Q19, only after H31.** Whether a Control4 power-on may write `AVMT 10` unconditionally, if a blank can
  hide behind a stored mute code. H31 has not run (moot in this room); until it does the unblank stays
  conditional.

The answers changed nothing in the build: each confirms what is built (v1 V38, V51, V52).

**Left for the coordinator, and not for him:**

- **Part A has not run.** Every row of the contract that names a Composer check stays pending; PTK1 alone
  decides whether `Power On Delay (s)` ships, and `Power On Delay (s)`'s meaning against his Q14 answer
  (hold the chain's next item until the projector is completely online) is read in v1 V38 as the held
  proxy `ON`. *(2026-12-06: still not run. Release 2.0 ships `Power On Delay (s)` as built and says that
  whether Control4 waits for the held `ON` is not measured; the other part A rows ship at their defaults,
  #75.)* *(2026-12-06, later: Round 1 of #77 ran K3a to K3e, K3g, K8 route 1 and K16 on probe drivers, all passed;
  the rest of part A stays open.)*
- **Two things the session's findings do not record:** whether the remote IP was set back to the controller
  after C12, and whether the stock device was re-armed at C-end (B2 had cleared its address). *(2026-12-04:
  AWOL's device is recorded as switched off and unchanged at the 1.0 install, Discussion #41; the remote IP
  is still to confirm, at step C0 of the 2.0 cutover.)* *(2026-12-06: the menu was not read, at C0 or since.
  In beta 5's power check Control Ports read "UDP listen" (Discussion #74) and Current Input followed an input
  change at once (read in the same round; #74's report does not record it), so the projector's status messages
  reach the controller and its remote IP is the controller [inferred].)*
- **For the code and text owners:** the `no_answer` text still lists "it was shut down fully" among the
  causes although a full shutdown wakes by Wake-on-LAN too (the manual's example repeats the driver's text);
  the `Send Key` list in `driver.xml` keeps all nine keys while G1 has seen four of them (Settings, Back,
  Home, OK): either the other five (Up, Down, Left, Right, Menu) are run through `tools/hwcheck.py` before the
  first beta, with the room free, or they leave the list, because a LIST item is frozen at the first install
  (v1 V12); the CHANGELOG and the manual say which four were seen. The scenario count in `CLAUDE.md` reads
  192; the shared scenarios are 242.

Decided, not open:

- The numbered list sent to the owner is recovered, and every one of his
  twenty replies is matched by its number in [`v1-design.md`](../v1-design.md)
  section 13.1: reply 4 answered the 30 s guard (keep), reply 12 the refusal of
  other AWOL lines, replies 10 and 20 the resume of an `ON` after an update;
  reply 9, on the laser at a power-on, he did not understand, so it was a reading
  (the unblank stays on as recommended and built); the question was explained at
  06:22 and put again in plain words at 10:41 UTC, and at about 09:25 EST he answered
  Q3: yes, unblank.
- The checklist's totals are counted from the row statuses: 50 designed, 23
  pending, 11 departures and 8 not applicable, 92 rows, since beta 6's
  Round 1 (2026-12-06: K16 passed, so A76 is Designed). Before it, the 2.0
  contract added departures D5 (A11, the d-pad hold) and D6 (A23, the TV
  capability names under the projector proxy) on 2026-12-04, and beta 5's
  D7 (A24, A78) followed on 2026-12-06; A13 and A29 are counted with the
  audio gate, one reading only
  ([`c4-av-guidelines.md`](../c4-av-guidelines.md) sections 3.9, 9, 12 and 13).
- The `Use This Address` row of Last Action is an ordinary action record,
  counted by criteria AC1 and AC10 (v1 sections 1.2 and 10.6, which win by
  their precedence block); `address-follow-design.md` section 12.5, which
  listed it among the `cmd = "address"` records that those criteria do not
  count, is marked superseded in part.
- One driver, `awol_projector` (package `awol_projector.c4z`), for the
  projector ([`scaffold-design.md`](../scaffold-design.md), section 2.1).
  *Superseded on 2026-12-04* by the owner's decisions O2 and O3 of
  [`projector-driver-design.md`](../projector-driver-design.md): from 2.0 the
  one driver is `awol_ltv3500` (package `awol_ltv3500.c4z`, the `projector`
  proxy, "AWOL Vision LTV-3500 Pro Projector (community)"), and
  `awol_projector.c4z` stays at 1.0, build 40.
- Control4 is the source of truth, and the driver relies on the local
  network only, never the internet (`CLAUDE.md`).
- The scaffold's `driver.xml` declares minimum OS 3.3.0 as a stand-in; the
  v1 contract picks the real value ([`scaffold-design.md`](../scaffold-design.md),
  section 8).

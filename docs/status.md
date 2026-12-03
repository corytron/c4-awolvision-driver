# Status of the AWOL projector driver (2026-12-03)

The single page that says what is built, what runs on the house, and what is
open. Contracts and design notes keep their history; where they and this
page disagree about the present, this page and the code win.

**Version 1 is built, and one hardware session has measured the real projector; nothing is installed yet.**
The driver of [`v1-design.md`](v1-design.md) is written and merged to `main` with the amendments of
2026-12-03 (the frame and the icons, then the three features: power-on timing #24, address finding and
following #25, and audio, built dormant, #26), and its specs run against the fake projector of
[`fake-projector-design.md`](fake-projector-design.md), in fake time. On 2026-12-03, from 09:31 to 11:20 EST,
the checks of parts B and C of the contract's section 11.5 ran against the owner's LTV-3500 Pro from the
VM with `tools/hwcheck.py`, the owner in the room; no build of the driver was involved. **The settling pull
request (issue #30, this page's change)** folds the results in: the confirming OK on the power-off, the
measured constants, the pending rows the session settled, the manual and the documents (decision V68 and
the "Results" of
[section 11.5](v1-design.md#115-the-hardware-session-of-2026-12-03)). **Next:** part A, the Composer probes
(K1 to K20, PTK1, PTK2, AFK1), through the Windows session; then the dev-loop check on the settled frame
(v1 section 11.4) and the first beta, `1.0-beta.1`, which is the first build of the real driver installed
anywhere. Until then no build goes on the house.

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
numbered list of twenty questions; [`v1-design.md`](v1-design.md) section 13.1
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
([`power-timing-design.md`](power-timing-design.md),
[`address-follow-design.md`](address-follow-design.md), [`icons-design.md`](icons-design.md),
[`av-compliance-review.md`](av-compliance-review.md), indexed in [`README.md`](README.md)) are built: the frame
and the icon files first (pull request 1), then the three features, each automatic behaviour dormant behind a
switch until a check measures it (pull request 2). The settling pull request (#30) sets what the hardware
session measured; the address finding and following (`ADDRESS_ADOPT`, `ADDRESS_FOLLOW`) and the audio frame
(`AUDIO_FRAME`) stay off in the first beta, because part A and the audio checks have not run. Then, in order:
part A through the Windows session (probes in scratch rooms, deleted afterwards), the settling of whatever
part A decides, the dev-loop check on the settled frame, `1.0-beta.1`, and the cutover from AWOL's driver
described in the manual. **No build of the real driver is installed anywhere**, and nothing the driver
sends has met the projector yet: the session's lines were sent by `tools/hwcheck.py`.

**Scaffolded on 2026-12-02.** The repository
`corytron/c4-awolvision-driver` (public, Apache-2.0) was created on
2026-12-02 and is being set up with the process and tooling of the author's
Hue driver, adapted the way his Modern Forms driver adapted it first (issue
#1, contract [`scaffold-design.md`](scaffold-design.md)): one check script
for this machine and CI, the four required CI jobs, attested releases from
`main`, the house's desired state in
[`deploy/house.yaml`](../deploy/house.yaml), the changelog, the link check,
the dev loop and the Windows session's Composer automation. There is no release, and no build of this driver has run on a controller.

## What runs on the house

- **Nothing of this project.** `deploy/house.yaml` reads `release: none` and
  `build: none`, and the environment `house` has no deployment.
- **Controller:** OS 3.4.3, managed with Composer Pro 3.4.2 on the Windows
  machine.
- **The projector:** an AWOL Vision LTV-3500 Pro (model string
  `LTV-3500Pro`, firmware build 20250506, read from the unit on
  2026-12-02), on wired Ethernet, with its network control (PJLink, no
  password) switched on. Its Wake-on-LAN setting is not known (it cannot be
  read over the network); the owner said on 2026-12-02 that its PJLink
  "remote IP" field is set to the controller, and the menu itself has not
  been read, so neither setting is confirmed until the owner's menu read
  (H18, [`edge-cases-projector.md`](edge-cases-projector.md)). The hardware
  session of 2026-12-03 settled most of it: Wake-on-LAN works, the menu reads
  Default Source HDMI 2, CEC off, HDMI Auto Detect off, no sleep timer. It runs on
  AWOL's own Control4 driver, whose commands often land only on the second
  press, power on and off included: the reason for this project
  (`CLAUDE.md`).
- **Its place in the system:** an AV receiver switches the sources and
  feeds the projector one HDMI input; source switching and audio are the
  receiver's.
- Nothing in this repository touches AWOL's driver, its programming or the
  projector's settings until the v1 contract and the owner say so.

## On GitHub (read 2026-12-02)

- The repository is public, Apache-2.0, with Discussions on (GitHub's
  default categories: releases in Announcements, reports in Show and tell or
  General, decisions in Ideas; no post yet) and the wiki off; auto-merge and
  deleting head branches on merge are on.
- Secret scanning with push protection, Dependabot security updates and
  private vulnerability reporting are on; the Actions token is read-only and
  cannot approve pull requests.
- The environment `house` exists, with no deployment. The tag ruleset
  "Protect release tags" is active.
- The project board is user project 4, "AWOL projector driver" (public).
- Labels: exactly those of [`.github/labels.json`](../.github/labels.json),
  `projector-api` and `hardware` among them.
- `main` holds the scaffold (build 3) and is protected: pull requests only,
  the four CI checks required, the branch current, administrators included.
  CodeQL's default setup for Python and Actions is on; the first triage of
  its alerts and of Scorecard's follows the first scans.

## Open

Every open item is an issue (`gh issue list --state open`); this list says
where each stands on 2026-12-03.

- **#1** The scaffold: closed, merged in #3. Left from it: the first triage
  of the code scanning alerts and the first Discussion.
- **#2** The v1 research: the notes on the projector's network control,
  AWOL's own driver, PJLink and Wake-on-LAN, the firmware and the Control4
  side are in [`research/`](research/00-summary.md), and the edge cases in
  [`edge-cases-projector.md`](edge-cases-projector.md) and
  [`edge-cases-control4.md`](edge-cases-control4.md), the checklist in
  [`c4-av-guidelines.md`](c4-av-guidelines.md), and a second read of the
  firmware in [`research/08-firmware-reread.md`](research/08-firmware-reread.md)
  (the second control port reads nothing back). Still open under this
  issue: the hardware and Composer checks.
- **#8** The fake projector: closed, merged in #9 (and #11, a race in it,
  in #12).
- **#10** Version 1: the contract and the driver are written, merged and
  pass against the fake; the hardware session of 2026-12-03 (parts B and C
  of [`v1-design.md`](v1-design.md) section 11.5) has run. Open: part A, the
  Composer probe packages (K1 to K20, PTK1, PTK2, AFK1), through the Windows
  session; then the pending rows they decide (the proxy, the connections, the
  audio frame, the address switches, the delay property), the dev-loop check
  on the settled frame, and `1.0-beta.1`.
- **#24, #25, #26, #27** The power-on timing, the address finding and
  following, the audio frame (dormant) and the icon: merged. #25 and #26 stay
  off until their checks have run.
- **#30** The settling pull request: the confirming OK on the power-off, the
  measured constants and the documents of the hardware session (v1 decision
  V68).
- **The 1.0 codename**: Deckard (the owner approved it on 2026-12-03);
  `.github/codenames.json` and `.github/codename-notes.json` hold it and its
  blurb, which the release tooling requires before any 1.0 build.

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
  proxy `ON`.
- **Two things the session's findings do not record:** whether the remote IP was set back to the controller
  after C12, and whether the stock device was re-armed at C-end (B2 had cleared its address). Confirm both
  before the first install; the house projector is still on AWOL's driver.
- **For the code and text owners:** the `no_answer` text still lists "it was shut down fully" among the
  causes although a full shutdown wakes by Wake-on-LAN too (the manual's example repeats the driver's text);
  the `Send Key` list in `driver.xml` keeps all nine keys while G1 has seen four of them (Settings, Back,
  Home, OK): either the other five (Up, Down, Left, Right, Menu) are run through `tools/hwcheck.py` before the
  first beta, with the room free, or they leave the list, because a LIST item is frozen at the first install
  (v1 V12); the CHANGELOG and the manual say which four were seen. The scenario count in `CLAUDE.md` reads
  192; the shared scenarios are 242.

Decided, not open:

- The numbered list sent to the owner is recovered, and every one of his
  twenty replies is matched by its number in [`v1-design.md`](v1-design.md)
  section 13.1: reply 4 answered the 30 s guard (keep), reply 12 the refusal of
  other AWOL lines, replies 10 and 20 the resume of an `ON` after an update;
  reply 9, on the laser at a power-on, he did not understand, so it was a reading
  (the unblank stays on as recommended and built); the question was explained at
  06:22 and put again in plain words at 10:41 UTC, and at about 09:25 EST he answered
  Q3: yes, unblank.
- The checklist's totals are counted from the row statuses: 51 designed, 26
  pending, 7 departures and 8 not applicable, 92 rows; A13 and A29 are counted
  with the audio gate, one reading only
  ([`c4-av-guidelines.md`](c4-av-guidelines.md) section 3.9).
- The `Use This Address` row of Last Action is an ordinary action record,
  counted by criteria AC1 and AC10 (v1 sections 1.2 and 10.6, which win by
  their precedence block); `address-follow-design.md` section 12.5, which
  listed it among the `cmd = "address"` records that those criteria do not
  count, is marked superseded in part.
- One driver, `awol_projector` (package `awol_projector.c4z`), for the
  projector ([`scaffold-design.md`](scaffold-design.md), section 2.1).
- Control4 is the source of truth, and the driver relies on the local
  network only, never the internet (`CLAUDE.md`).
- The scaffold's `driver.xml` declares minimum OS 3.3.0 as a stand-in; the
  v1 contract picks the real value ([`scaffold-design.md`](scaffold-design.md),
  section 8).

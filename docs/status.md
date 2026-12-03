# Status of the AWOL projector driver (2026-12-03)

The single page that says what is built, what runs on the house, and what is
open. Contracts and design notes keep their history; where they and this
page disagree about the present, this page and the code win.

**Version 1 is built against a fake projector and has not yet met the real
one; nothing to install yet.** The driver of
[`v1-design.md`](v1-design.md) is written and its specs pass (on `main`):
every module, the driver that wires them, and 143 end-to-end cases that turn
the owner's complaint into tests (one press lands the first time after idle
gaps of 0 s, 31 s, 5 minutes and an hour; another client holding the
projector's PJLink thread; a late or lost reply never repeating a key or the
standby toggle; nothing sent at start-up). All of it runs against the fake
projector of [`fake-projector-design.md`](fake-projector-design.md), in fake
time. **In the working tree, all but four of those specs pass:** the amended
section 3 of the contract is ahead of `driver.xml` and the ledger fixture, so
until the frame commit (V59) `tests/spec/ledger_spec.lua` fails 4 of its 28
cases (sections 3.2, 3.3, 3.5 and 3.6); the documents are not merged alone
(see "Left for the coordinator", below). What the
research could not settle is a switch with a default, and the hardware and
Composer checks of the contract's section 11.5 settle each: until they have
run, the frame of `driver.xml` is not final and no build goes on the house.

**The owner's answers of 2026-12-03, and the amendments.** He replied to a
numbered list of twenty questions; [`v1-design.md`](v1-design.md) section 13.1
gives each reply and matches it by its number. Control4 is told the projector
is on at its first answer, and he asked for a way to set a delay by hand for
the rest of the chain's sequencing (reply 3; the design reads that as a delay
on the proxy's `ON` only, and whether he meant more is Q14, below); the driver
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
as yes to volume, built switched off: Q8, a reading, put to him in chat at
10:08 UTC for a confirmation, no reply); and the icon is cyberpunk pixel art
that closely resembles the film's Voight-Kampff machine and still reads as a
projector (reply 1 and his later message of the same day, 06:33: the likeness,
neo-noir pixel art and the copyright risk, which he takes), with the
coordinator's two rules, hand-authored pixels and no title or logo, told to him
in chat at 06:33 with no objection. **Reply 9 is a reading, not an answer:**
asked whether the laser
goes on at every Control4 power-on when the picture was left blanked, he wrote
that he did not understand the question (the laser goes on, he said, when a
video zone is invoked in the Navigator, and the chain's power-on is Control4's
orchestration); it was explained to him again in chat (06:22) and put again in
plain words (10:41 UTC), and he has not replied,
so the contract keeps the unblank on as recommended and built, and does not
call that his answer. The unit showed HDMI 2 (reply 5; the read-only probe's
`INPT ?` answered 32), the receiver is a Denon AVR-X2600H (reply 6) that feeds
the projector's HDMI 2 (reply 5, and his answer to the coordinator's first
questions, 2026-12-02 evening, item 4, which puts the projector on the
receiver's primary output), and no PJLink password is set (reply 7: the
password test is skipped; the read-only probe's greeting was `PJLINK 0`, none
set).

**The v1 amendments are designed and not yet built.** Four documents carry
them (indexed in [`README.md`](README.md)): the contracts
[`power-timing-design.md`](power-timing-design.md),
[`address-follow-design.md`](address-follow-design.md) and
[`icons-design.md`](icons-design.md), and the review
[`av-compliance-review.md`](av-compliance-review.md). The v1 contract
([`v1-design.md`](v1-design.md)) now points at them and says which text wins
(its precedence block), the checklist
([`c4-av-guidelines.md`](c4-av-guidelines.md)) and the two edge-case notes
([`edge-cases-projector.md`](edge-cases-projector.md),
[`edge-cases-control4.md`](edge-cases-control4.md)) carry their verdicts and
cases, a second pass the same day worked through the first writers' open
items and the completeness critic's gaps, a third matched his replies to
the recovered numbered list, a fourth read the whole against his list
(reply 9 as a reading, the CEC wording, the two-PR order, and agents P12, P14
and P17 of the work split in v1 section 12.2), and a fifth corrected what was
put to him in chat (the questions marked "not yet asked" that he had been asked,
none answered) and whose words each icon rule is (what is still open is under
"Open questions", below). **Not done:** the manual, the frame
of `driver.xml` and every line of code. **Next:** two pull requests (PR 1,
the documents commit, then the frame commit, then the icon files, cut from main and merged first; PR 2,
the three features of power timing, audio and address, branched from the main
that PR 1 leaves; V67 and section 12.2 of the contract; how the documents
round lands with PR 1 is under "Left for the coordinator", below), each
new automatic behaviour dormant behind a switch until the hardware session
measures it, and no build of the real driver installed anywhere until the
settling pull request that follows that session. **The hardware session still
waits for the owner to say the room is free**: nothing is installed, nothing
has switched the projector, and nothing of the amendments has met it.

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
  (H18, [`edge-cases-projector.md`](edge-cases-projector.md)). It runs on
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
- **#10** Version 1: the contract and the driver are written and pass
  against the fake (all but four ledger cases in the working tree, until
  the frame commit; see the top of this page). Open: the hardware session
  ([`v1-design.md`](v1-design.md), section 11.5), run with
  `tools/hwcheck.py`, the conformance script and the Composer probe
  packages when the owner says the room is free; then the pending rows of
  the contract (the power-off path, the proxy, the connections, the key
  list, the timings) are settled in one pull request, the manual's
  `PENDING` markers with them, and `1.0-beta.1` follows.
- **The 1.0 codename**: Deckard (the owner approved it on 2026-12-03);
  `.github/codenames.json` and `.github/codename-notes.json` hold it and its
  blurb, which the release tooling requires before any 1.0 build.

## Open questions for the owner

**Most of these were put to him in chat on 2026-12-03, and none is answered**
(Q14 to Q16 of [`v1-design.md`](v1-design.md) section 13, the confirmation of
Q8 and, later, Q17 to Q19; none of the twenty questions he answered was one of
them). Put to him: Q14, and the Default Source and CEC question of Q16 (a), at
09:29 and 10:08 UTC; Q8, and the look at which receiver output feeds the
projector (Q16 (b)), at 10:08; the icon drafts and "is this the right
direction" at 09:43; and the laser question of Q3 again at 10:41; he has typed
nothing since. Not yet asked: Q16 (c), Q17, Q18, Q19, the rest of Q16 (a) and
(b) (that Default Source be set to HDMI 2, which was only told to him as a plan
at 09:29, and the receiver's ARC or eARC output and naming), and the final Q15
look at the committed `--inspect` sheet (the drafts of 09:43 are not that
sheet). The
30 s start-up guard is no longer among them: his reply 4, "yes", answered it, so
v1's Q20 (keep or drop) is answered: keep. The contract builds each one's
recommendation until he answers, and none blocks a build. Section 13.4 of the
contract words the ones that need his word in plain, non-technical sentences,
for the hand-back to relay.

- **Q14, the delay (the one that matters most), in three parts.** (a) Is "a
  delay to show power on in the driver" the message that tells Control4's room
  the projector is on (what Composer's and Navigator's device lists show), with
  the driver's own Power State, `IS_ON` and Powered On event staying true at
  once? (b) Should the Powered On event wait too? (c) Did "until an HDMI switch
  will reliably switch" mean the projector's own input select, or the receiver's
  output coming up into the projector (which only Control4 programming can hold
  back)? Recommended: yes, no and the projector's input select. The delay
  property ships only if the Composer check PTK1 shows holding that message is
  safe (a held `ON` might make Control4 skip a Room Off for the projector); if
  it is not, or the check was not run, a separate `Powered On Delay (s)` that
  delays the Powered On event alone ships in its place (v1 V39), so the driver
  has a delay of its own in every outcome. PTH3 measures the receiver's side
  whatever he answers. Parts (a) and (b) (the delay's scope) and (c) (which
  HDMI switch he meant) were put to him in chat at 09:29 and 10:08 UTC; no
  reply.
- **Q8, volume (a confirmation).** "Fully AV compliant" (reply 17) is read as
  yes to the projector's volume up and down and mute for rooms that need them,
  built but switched off, and declared only if every check passes and his
  receiver room is unaffected. It was put to him in chat at 10:08 UTC ("I read
  fully AV compliant as yes ... Is that what you meant?") and he has not
  replied, so reply 17 stays a reading until he confirms.
- **Q15, the icon's look.** The drafts went to him as a file at 09:43 UTC with
  "is this the right direction"; no reply. The final look is at the pixel-art
  sheet (the `--inspect`
  output: 16 and 32 px at 1x, 4x and 8x on white, light grey and the dark
  wallpaper) when it exists, and that sheet is not yet put to him. It gates the release or a follow-up art commit,
  never a merge: the first merge carries placeholder art under the final names
  and sizes, which is all the declaration needs.
- **Q16, the menus and the marks (needs his hands).** What is the projector's
  Default Source set to, and is CEC switched off (his written rule is that
  nothing relies on CEC; that CEC is off on his units is not known, and the
  volume check H30 wants it off)? After PTH2 has measured the unit, may Default
  Source be set to HDMI 2, so that the projector comes up on the receiver's
  input? (What Default Source and CEC are set to was put to him at 09:29 and
  10:08 UTC, no reply; that Default Source be set to HDMI 2 after PTH2 was
  only told to him as a plan at 09:29, not asked and not repeated at 10:08.)
  Two more things need his hands: one look at the
  receiver's menu for the HDMI output set for ARC or eARC, nothing changed
  (K20; put to him at 10:08 UTC as "a look at which Denon output feeds the
  projector", no reply; the ARC or eARC output and naming question was not put
  in those words and is not yet asked), and, in every
  PTH2 cycle, his two marks `picture visible` and `laser lit`, each a keypress
  at the moment he sees it, which the session stamps on the same clock as its
  reads; v1 section 13.4 item 4 words them for him, and they are not yet
  asked. K20 and H30 also record
  whether the sound returns with CEC off and whether the receiver names eARC or
  ARC (assumed from general knowledge: ARC is negotiated over CEC, and the
  AVR-X2600H may be ARC only); a return that works only with CEC on is a
  finding for the owner, not something the session enables (v1 V53).
- **Q17 to Q19, later and conditional.** Q17: only if PTH2 shows the projector
  changing input by itself within seconds of a landing, should the driver switch
  back (recommended: no, report `input_reverted` and fix it in the projector's
  menu)? Q18: when the room is free, may the projector's network menu be set to
  a static address and back, with the cable out for 10 s (shared with H11;
  recommended: yes if time allows, the driver is correct without it)? Q19: only
  after H31, and only if a blank can hide behind a stored mute code, may a
  Control4 power-on write `AVMT 10` unconditionally (until then the unblank stays
  conditional, as recommended and built; he has not confirmed it, his reply 9
  being a reading)?

**Left for the coordinator, and not for him:**

- **The section 3 tables of [`v1-design.md`](v1-design.md) are amended ahead
  of `driver.xml` and `tests/fixtures/ledger.lua`.** Until V59's frame commit
  (the first code commit of PR 1, after the documents commit; V59, V67), `tests/spec/ledger_spec.lua` fails 4 of its 28
  cases (3.2, 3.3, 3.5 and 3.6) against the amended section 3, so a pull
  request with the documents alone turns CI's required `lua-test` check red.
  Do not merge the documents alone: land the documents round and the frame
  commit in one pull request, the documents commit first and the frame commit
  second, so that the pull request's head is green and the ledger is red only
  between two of its commits (V67: the section 3 hunks are not held back).

Decided, not open:

- The numbered list sent to the owner is recovered, and every one of his
  twenty replies is matched by its number in [`v1-design.md`](v1-design.md)
  section 13.1: reply 4 answered the 30 s guard (keep), reply 12 the refusal of
  other AWOL lines, replies 10 and 20 the resume of an `ON` after an update;
  reply 9, on the laser at a power-on, he did not understand, so it is a reading
  (the unblank stays on as recommended and built) and not an answer; the
  question was explained at 06:22 and put again in plain words at 10:41 UTC, no
  reply.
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

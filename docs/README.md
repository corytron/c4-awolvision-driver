# The docs folder

What each file here is for, and whether it describes the driver as it is now
or is a dated record. Every Markdown file of this folder is listed once.

One rule runs through all of them: [`status.md`](status.md) is the single
page of the present. Every other note keeps its history as written, with
dated "Superseded" or "Current" lines where behaviour changed later. Where a
note and `status.md` disagree about the present, `status.md` and the code
win.

The owner's manual is not here but in the driver, as its Documentation tab
in Composer:
[`src/awol_ltv3500/www/documentation.html`](../src/awol_ltv3500/www/documentation.html)
(the v1 manual, rewritten for the 2026-12-03 amendments and set to what the hardware
session of that day measured, then made the manual of 2.0, the projector driver, with its chapter
"Moving from 1.0"; its section 13, "Not yet checked", names what was not measured). What each
release changed is in [`CHANGELOG.md`](../CHANGELOG.md); the working rules
of the AI sessions that build the driver are in [`CLAUDE.md`](../CLAUDE.md).

Labels used below: **current** = kept true for the driver and the tools as
they are; **contract** = the specification a piece was built against, with
dated notes where it changed later; **review** = a dated read of the driver
or its contract against a standard, with its findings; **record** = a dated
note that stays as written.

On 2026-12-02 the folder holds the scaffold's documents: the process of the
author's Hue driver
([corytron/c4-hue-driver](https://github.com/corytron/c4-hue-driver)),
adapted the way his Modern Forms driver
([corytron/c4-modernforms-driver](https://github.com/corytron/c4-modernforms-driver))
adapted it first, and the device research with its edge-case notes
(below), and the v1 contract. On 2026-12-03 the owner replied to a numbered
list of twenty questions. His replies answer the contract's questions Q1, Q2,
Q4 to Q7, Q9 to Q12 and Q20 ([`v1-design.md`](v1-design.md) section 13.1 gives
each reply and matches it by number). Q3, the laser at a power-on, got a reply
that is a reading and not an answer: he wrote that he did not understand the
question (his reply 9), it was explained to him again in chat (06:22) and put
again in plain words (10:41 UTC), and he has not replied. Q8, volume, and Q13,
picture presets, were not on the list (reply 17 is read as yes to volume, and a
confirmation was put to him in chat at 10:08 UTC, no reply; presets were
decided without asking, v1 section 13.2). Q14 to Q16 were put to him in chat
the same day, in part (Q14, and the Default Source and CEC question of Q16 (a),
at 09:29 and 10:08 UTC; the look at which receiver output feeds the projector,
Q16 (b), at 10:08), no reply, and the icon drafts were sent to him at 09:43 UTC
(Q15, the look), no reply; Q16 (c), Q17 to Q19, the rest of Q16 (a) and (b)
(Default Source to HDMI 2, told to him as a plan only; the receiver's ARC or
eARC naming) and the final look at the committed icon sheet have not been asked
(Q20, the 30 s start-up guard, was answered by his reply 4). Four documents
followed: three contracts that amend v1 (the power-on timing, the address, the
icon) and one review (the AV compliance of the whole), listed below. None of
the four is linked from the front page of `README.md`: contracts and reviews
belong in this index. The amendments have since been built and merged. At about 09:25 EST the owner also
answered Q3, Q8, Q14 and Q16 (a), the hardware session of 09:31 to 11:20 EST ran, and at 13:05 EST he
chose the icon (Q15); v1 decision V68 and section 13.1a record all of it, and
[`status.md`](status.md) says where that stands.

## Start here

- [`status.md`](status.md) (current): what runs on the author's house
  (the 2.0 prereleases since 2026-12-04; release 1.0 before), what this
  repository has built (2.0, the projector driver, in progress), what is open (with the GitHub
  issues) and what is decided.
- [`design.md`](design.md) (method current, sections a record): the
  engineering notebook. The method (every claim marked verified, verified
  on hardware or assumed, with its source), the targets (OS versions, Lua
  5.1, the projector on the local network only), and the headings the v1
  research and contract fill: driver structure, transport, state model.

## Runbooks

How the work is done; each is kept in step with the tools.

- [`release-checklist.md`](release-checklist.md) (current): what a build
  must pass on the development machine, on the dev loop, in Composer and
  with the owner's remote and projector before it is called good, after a
  projector firmware update and after a controller OS upgrade (the
  projector sections were filled in from the v1 contract on 2026-12-02, #10;
  the 2026-12-03 amendments add steps in agent P17's pass, v1 section 12.2;
  amended 2026-12-04 for 2.0's new package and its cutover; no step has run,
  every one is Open); how a release is named, cut (the Release workflow) and
  brought to the house (`tools/deploy.py`); prereleases.
- [`dev-loop.md`](dev-loop.md) (current): the development loop. A `--dev`
  build of the driver fetches its Lua from `tools/devserver.py`, reloads
  itself, runs actions queued with `tools/devctl.py` and ships its log
  back, every bundle and command signed with the developer's dev key; dev
  packages reach the Windows session through `tools/serve_install.py`.
- [`composer-remote.md`](composer-remote.md) (current): driving Composer
  Pro from the development machine through a Claude Code session on the
  Windows machine (UI Automation from PowerShell,
  `tools/composer/Composer.psm1` and `Shots.ps1`), the rules every brief
  carries, and what was learned about Connections and Programming by
  synthetic drag.
- [`composer-checklist.md`](composer-checklist.md) (current steps, dated
  results): the steps only Composer, a Navigator, a remote or the projector
  can show, with a "Done" line per step; the install steps are written and
  the projector's were written from the v1 contract on 2026-12-02 (#10); the
  2026-12-03 amendments add steps in agent P17's pass (v1 section 12.2), and
  section J (2026-12-04) the house cutover from the 1.0 device to 2.0 and the
  beta's checks B1 to B4; sections K to N the updates in place of betas 2
  to 5, section N (2026-12-06, #68) with the Connections read before and
  after the HDMI audio inputs go; section O (2026-12-06, #77) the install
  of beta 6 and the owner's test of a real address change; each step has a
  Done line once the house's rounds have read it, and Open until then.

## Process and tooling

The contracts the scaffold was built against; the tools and workflows
follow them, and each says where its numbers are cited.

- [`scaffold-design.md`](scaffold-design.md) (contract, record of the port,
  2026-12-02, #1): where each file came from (the Hue and Modern Forms
  commits), the names, ports and placeholders, the private-data rules, what
  was taken from which project, the checks and CI jobs, the build and
  manifest, the desired and observed state, the GitHub conventions, the
  skeleton driver, and what was left out.
- [`cicd-gitops-design.md`](cicd-gitops-design.md) (contract, current
  runbook): one check script for the development machine and CI
  (`tools/check.sh`), the four required jobs, the code scanning issue,
  attested releases from `main` (four jobs, every packaged file compared
  with the commit), `deploy/house.yaml` as the desired state of the house
  (`release: none` until the first install), the GitHub Deployment as the
  observed state, the drift issue, `tools/deploy.py`, and what is
  automatic, offered or never without a click.
- [`changelog-design.md`](changelog-design.md) (contract, current runbook):
  `CHANGELOG.md`'s format, `tools/changelog.py` (the check, the release
  notes, the Documentation tab's changelog, the stamp), the codename files
  and their blurbs, the notes templates and their blocks for a prerelease
  before the first release.
- [`prerelease-design.md`](prerelease-design.md) (contract, current
  runbook): prereleases for testers: versions `X.Y-beta.N` with tags that
  never move, built from `main` like every release, their notes, the house
  on a prerelease, the Beta feedback form, and a 1.0 beta before 1.0.

## Feature contracts

- [`fake-projector-design.md`](fake-projector-design.md) (contract): a fake
  LTV-3500 Pro on the VM for the driver's tests: the model, both control
  servers with their quirks, Wake-on-LAN, the fault switches, the control
  interface, and how it is checked against the real projector.

- [`v1-design.md`](v1-design.md) (contract): version 1 of the driver: what
  "every command lands" means and how it is tested, the decisions (settled,
  or pending a named hardware or Composer check with the default the code is
  built with), the frame that can never change after the first install, each
  module's interface, the wire contracts, the state machines, the answer to
  every edge case and guideline, the move from AWOL's own driver, the
  Composer surface, and the hardware session that settles what is pending.
  Since 2026-12-08 (#85) the contract is split so an agent reads only the part it needs, section and
  decision numbers unchanged: [`v1-design.md`](v1-design.md) is the index (the decision index V1 to V68, the
  file map, precedence, marks and section 3, the frame the ledger spec reads), with
  [`v1-acceptance.md`](v1-acceptance.md) (1), [`v1-decisions-a.md`](v1-decisions-a.md),
  [`v1-decisions-b.md`](v1-decisions-b.md), [`v1-decisions-c.md`](v1-decisions-c.md) (2),
  [`v1-modules-a.md`](v1-modules-a.md), [`v1-modules-b.md`](v1-modules-b.md),
  [`v1-modules-c.md`](v1-modules-c.md) (4), [`v1-wire-state.md`](v1-wire-state.md) (5, 6),
  [`v1-failures.md`](v1-failures.md) (7 to 9), [`v1-surface.md`](v1-surface.md) (10) and
  [`v1-testing.md`](v1-testing.md) (11.1 to 11.4); the amendment passes, the hardware session (11.5), the work
  split (12) and the owner's questions (13) are in
  [`archive/v1-design-history.md`](archive/v1-design-history.md) (record).
  Four documents of 2026-12-03 sit beside it and amend it by reference (below);
  its "Precedence, numbering and the fold" block says which text wins where
  they differ, and it carries the owner's twenty numbered replies (section 13.1)
  and the questions (section 13; after his answers of 2026-12-03, section 13.1a, only Q16 (b), Q18 and
  Q19 remain, none of them blocking a build; Q20, keep or drop the 30 s start-up guard, is
  answered by his reply 4: keep); its decision V68 and the "Results" of section 11.5 record the
  hardware session of 2026-12-03 and the settling of the pending rows it could settle.

- [`power-timing-design.md`](power-timing-design.md) (contract, 2026-12-03):
  when Control4 is told the projector is on, and the dealer's delay on that
  notification (`Power On Delay (s)`, counted from the first contact, held
  only for a Control4 power-on); how the driver estimates that the projector
  is ready when nothing reports it (a ladder of evidence and a stage
  recorder); the input sequence of a power-on and `Input Switch Delay (s)`;
  the dealer's timing row; the lifecycle cases of the new timers (PE1 to
  PE28); and the hardware and Composer checks that set the numbers (PTH1 to
  PTH3, run on 2026-12-03 and recorded in the sections that carry their results; PTK1, PTK2).
- [`address-follow-design.md`](address-follow-design.md) (contract,
  2026-12-03): how a device added with no address finds its projector, and how
  the driver follows the projector when its address changes: the gates, the
  ARP confirmation and the undo, the caps, the switch `Find And Follow
  Address`, the rule that the dealer's typed address always wins, the hub that
  shares UDP 4352 between devices, the lifecycle and failure cases (DS, FW,
  CT, MD, FM), the security of accepting an address from the network, and the
  checks K3, K8, K9, AFK1, AFH1 and AFC1.
- [`icons-design.md`](icons-design.md) (contract, 2026-12-03, amended the same afternoon): the device's own
  icon, the projector itself rendered as a faceted low-poly figurine in its real grey (the owner's choice of the
  second round of renders), in two sizes: the files and `driver.xml` lines, why the declaration must exist in
  the first build of the real driver that creates any device, the renderer `tools/icons/render_device.py`
  (numpy, by hand), the standard-library checker `tools/make_icons.py` and its tests, the Navigator question
  and its check K17.
- Archives (records, cut 2026-12-08, #85): [`archive/status-history.md`](archive/status-history.md) (the status page as it stood
  on 2026-12-06) and [`archive/projector-driver-design-betas.md`](archive/projector-driver-design-betas.md) (the contracts of
  betas 2 to 4, sections 10 to 12 of the next entry).
- [`projector-driver-design.md`](projector-driver-design.md) (contract,
  2026-12-04, #42, #43, #40): release 2.0, the projector driver. The owner's
  decisions (the `projector` proxy; projector only, with 1.0's
  `awol_projector.c4z` frozen at build 40; the new package `awol_ltv3500.c4z`,
  "AWOL Vision LTV-3500 Pro Projector (community)"; the IP tag; the
  Navigator, app and Halo pictures), the header and the frame, the five
  Navigator icon sizes, the Lua changes (one family of file names, UDP 4352
  handed on within a minute, the proxy guard, "Also controlled by", the d-pad
  hold as one press), the house cutover with its way back, the Control4
  guidelines (departures D5 and D6) and the beta's checks B1 to B4. It amends
  [`v1-design.md`](v1-design.md) (V2, V55, V56, V64) and
  [`icons-design.md`](icons-design.md), and its evidence is the research
  notes 09 to 12 below.
- [`hdmi-audio-design.md`](hdmi-audio-design.md) (contract, 2026-12-06,
  #68): 2.0 beta 5 removes the three HDMI audio inputs (3000 to 3002), since
  an HDMI input carries picture and sound in one connection, and keeps AV
  In's stereo input; `audio_consumer_count` goes from 4 to 1. The owner's
  decision and words, the exact `driver.xml` change, `SET_INPUT`'s aliases
  for the old ids, the departure D7 from Control4's rule that an update only
  adds connections, the lifecycle cases (HL1 to HL7), the Control4
  guidelines rows and the install round's Connections read (HK1, checklist
  section N). It amends the contracts, the checklist and the review in place
  with dated notes.
- [`follow-enable-design.md`](follow-enable-design.md) (contract,
  2026-12-06, #77): 2.0 beta 6 switches automatic address finding and
  following on, as the owner asked ("Turn it on, then ship"): which switches
  of `config.lua` go on and which stay off, the probe checks on the house
  controller that gate them (Round 1: K3a to K3e, K3g, K8 route 1 and K16,
  with this house's departures from the runbooks) and what each result
  writes, the install and the owner's test of a real address change (Rounds
  2 and 3, checklist section O), the gaps found since the betas (G-1 to G-17)
  and the beta 6 code for G-1, G-9 and G-10, the lifecycle table as beta 6
  ships it, and the Control4 guidelines. It wins over
  [`address-follow-design.md`](address-follow-design.md) and
  [`v1-design.md`](v1-design.md) for which check gates which switch, and
  both carry dated notes. Round 1 ran on 2026-12-06 and every check passed
  (its §4.2 row 1).

The Composer probe packages for that session, throwaway drivers that answer
questions about Director and are never part of the real driver, have their
runbook in [`../tools/probes/README.md`](../tools/probes/README.md).

## Research

The device research of 2026-12-02. Each note marks every claim as seen on
the projector, read in its firmware, documented, reported or assumed.

- [`research/00-summary.md`](research/00-summary.md) (current): the
  cross-check of the notes below: what each control channel can do, where the
  notes disagree and which one wins, the direction for the driver, and the
  hardware tests still needed. Start here.
- [`research/01-vendor-docs.md`](research/01-vendor-docs.md) (record): what
  AWOL publishes about controlling the projector.
- [`research/02-existing-drivers-teardown.md`](research/02-existing-drivers-teardown.md)
  (record): AWOL's own Control4 driver and its ELAN sibling, and why commands
  are dropped.
- [`research/03-pjlink-wol.md`](research/03-pjlink-wol.md) (record): the
  PJLink and Wake-on-LAN reference the client is built against.
- [`research/04-platform-community.md`](research/04-platform-community.md)
  (record): the firmware: both control servers, power behaviour, the IR
  keymap.
- [`research/05-control4-side.md`](research/05-control4-side.md) (record):
  proxy, `driver.xml`, networking calls, power sequencing, minimum OS.
- [`research/08-firmware-reread.md`](research/08-firmware-reread.md) (record):
  the second read of the firmware: what the second control port really does
  (it reads nothing back), PJLink reply details, timing. Where it differs
  from `04`, it wins.
- [`research/09-projector-proxy.md`](research/09-projector-proxy.md)
  (record, 2026-12-04, #42): the `tv` and `projector` proxies compared, why a
  projector driver must be a second package with its own file name, what the
  Lua and the tooling must change, and the K12 probe reads.
- [`research/10-projector-migration-edge-cases.md`](research/10-projector-migration-edge-cases.md)
  (record, 2026-12-04, #42): the lifecycle cases of moving the house from the
  tv device to a projector device, decided automatic, offered or forbidden,
  with the requirements R1-R9 and the cutover order.
- [`research/11-composer-ip-tag.md`](research/11-composer-ip-tag.md) (record,
  2026-12-04, #43): why Composer's driver search shows no IP tag (the
  upper-case `IP`), and the reads that confirm the fix.
- [`research/12-navigator-halo-icons.md`](research/12-navigator-halo-icons.md)
  (record, 2026-12-04, #40): where Navigator, the app and Halo remotes get a
  device's picture, the `display_icons` route, and the revised K17 probe.
- [`research/07-devops-port-plan.md`](research/07-devops-port-plan.md)
  (record): the plan the scaffold was built from;
  [`scaffold-design.md`](scaffold-design.md) is the contract that came of it.

Edge cases, per the rule that they are written down before anything is
automated: for each case what happens, how the driver can tell, and whether
the driver acts by itself, offers a click, or does nothing without one.

- [`edge-cases-projector.md`](edge-cases-projector.md) (current): the
  projector and the network. Amended on 2026-12-03 with the owner's answers
  and a section that decides the address cases and indexes the cases the
  contracts added.
- [`edge-cases-control4.md`](edge-cases-control4.md) (current): Director,
  Composer, the room and the move from AWOL's own driver. Amended the same day
  in the same way, and on 2026-12-06 for the HDMI audio inputs removed in 2.0
  beta 5 (#68, its section 14.6).

The checklist every feature contract answers:

- [`c4-av-guidelines.md`](c4-av-guidelines.md) (current): what Control4
  expects of a display driver in function and in UI, item by item (92 rows),
  each with its source, how it applies to this projector and the status
  decided on 2026-12-03, amended on 2026-12-04 for the projector driver;
  the departures that remain with their reasons, D2 and D4 recorded as the
  owner's choices, which the contract records as departures from the rule
  (he was not asked to call them exceptions), D5 and D6, which follow
  from the projector proxy, and D7 (2026-12-06, #68), the owner's: beta 5
  removes the three HDMI audio inputs in an update, once, although an update
  should only add connections.

## Reviews

- [`av-compliance-review.md`](av-compliance-review.md) (review, 2026-12-03):
  the checklist's rows against the owner's "fully AV compliant to C4 best
  practices": which departures the projector forces, which are the owner's
  and which are avoidable; the compliant design for volume and mute behind a
  hardware gate; the verdicts on the report delay, the address and the icon;
  the pass over what is built (14 findings); the checks H30, H31 and K19.

## History

None yet.

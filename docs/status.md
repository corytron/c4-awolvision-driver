# Status of the AWOL projector driver (2026-12-03)

The single page that says what is built, what runs on the house, and what is
open. Contracts and design notes keep their history; where they and this
page disagree about the present, this page and the code win.

**Version 1 is built against a fake projector and has not yet met the real
one; nothing to install yet.** The driver of
[`v1-design.md`](v1-design.md) is written and its specs pass: every module,
the driver that wires them, and 143 end-to-end cases that turn the owner's
complaint into tests (one press lands the first time after idle gaps of 0 s,
31 s, 5 minutes and an hour; another client holding the projector's PJLink
thread; a late or lost reply never repeating a key or the standby toggle;
nothing sent at start-up). All of it runs against the fake projector of
[`fake-projector-design.md`](fake-projector-design.md), in fake time. What the
research could not settle is a switch with a default, and the hardware and
Composer checks of the contract's section 11.5 settle each: until they have
run, the frame of `driver.xml` is not final and no build goes on the house.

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
  password) and Wake-on-LAN switched on. It runs on AWOL's own Control4
  driver, whose commands often land only on the second press, power on and
  off included: the reason for this project (`CLAUDE.md`).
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
  against the fake. Open: the hardware session
  ([`v1-design.md`](v1-design.md), section 11.5), run with
  `tools/hwcheck.py`, the conformance script and the Composer probe
  packages when the owner says the room is free; then the pending rows of
  the contract (the power-off path, the proxy, the connections, the key
  list, the timings) are settled in one pull request, the manual's
  `PENDING` markers with them, and `1.0-beta.1` follows.
- **The 1.0 codename** and its blurb, before the first build:
  `.github/codenames.json` and `.github/codename-notes.json` are `{}` until
  then, and the release tooling refuses a release whose X.Y has neither.

Decided, not open:

- One driver, `awol_projector` (package `awol_projector.c4z`), for the
  projector ([`scaffold-design.md`](scaffold-design.md), section 2.1).
- Control4 is the source of truth, and the driver relies on the local
  network only, never the internet (`CLAUDE.md`).
- The scaffold's `driver.xml` declares minimum OS 3.3.0 as a stand-in; the
  v1 contract picks the real value ([`scaffold-design.md`](scaffold-design.md),
  section 8).

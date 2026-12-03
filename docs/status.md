# Status of the AWOL projector driver (2026-12-02)

The single page that says what is built, what runs on the house, and what is
open. Contracts and design notes keep their history; where they and this
page disagree about the present, this page and the code win.

**Scaffolded on 2026-12-02; nothing to install yet.** The repository
`corytron/c4-awolvision-driver` (public, Apache-2.0) was created on
2026-12-02 and is being set up with the process and tooling of the author's
Hue driver, adapted the way his Modern Forms driver adapted it first (issue
#1, contract [`scaffold-design.md`](scaffold-design.md)): one check script
for this machine and CI, the four required CI jobs, attested releases from
`main`, the house's desired state in
[`deploy/house.yaml`](../deploy/house.yaml), the changelog, the link check,
the dev loop and the Windows session's Composer automation. The driver in
`src/awol_projector/` is a skeleton that proves that pipeline (Driver
Version and Debug Mode properties, a Documentation tab that says the driver
is not ready); it is never installed on the house. There is no release, and
no build of this driver has run on a controller.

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
- Labels: GitHub's defaults when read; the labels of
  [`.github/labels.json`](../.github/labels.json), `projector-api` and
  `hardware` among them, are synced before the first issue.
- `main` holds the initial commit (the licence and a README stub). Still to
  switch on once the scaffold's CI has run, since they need its checks or
  its code: branch protection of `main` with the four required checks, and
  CodeQL's default setup for Python and Actions. Scorecard's first score
  follows the first run of its workflow on `main`.

## Open

Every open item is an issue (`gh issue list --state open`); this list says
where each stands on 2026-12-02.

- **#1** The scaffold: this pull request. After its merge: branch
  protection, CodeQL's default setup, the first triage of the code scanning
  alerts, and the first Discussion (the scaffold's report).
- **#2** The v1 research: seven notes on the projector's network control,
  AWOL's own driver, PJLink and Wake-on-LAN, the firmware, and the Control4
  side, in the folder `docs/research/` (`00-summary.md` first). They join
  the repository in their own pull request after this one, once the
  `secrets` and `links` checks pass on them; [`design.md`](design.md) then
  records the decisions under its open headings.
- **The hardware tests the research left open** (`CLAUDE.md`, "Things to
  settle before designing"): which control server is primary, the standby
  matrix, the `tv` or `projector` proxy by two skeletons, the networking
  call and the UDP notifications, whether the long holds seen on the
  projector's PJLink port are AWOL's driver, and the minimum OS. They change
  the projector's state, so they run when the owner says the room is free.
- **The v1 contract**, written from the research before any driver code,
  with the move from AWOL's own driver as its own part.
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

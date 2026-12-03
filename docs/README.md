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
[`src/awol_projector/www/documentation.html`](../src/awol_projector/www/documentation.html)
(until the v1 contract it says that the driver is not ready). What each
release changed is in [`CHANGELOG.md`](../CHANGELOG.md); the working rules
of the AI sessions that build the driver are in [`CLAUDE.md`](../CLAUDE.md).

Labels used below: **current** = kept true for the driver and the tools as
they are; **contract** = the specification a piece was built against, with
dated notes where it changed later; **record** = a dated note that stays as
written.

On 2026-12-02 the folder holds the scaffold's documents: the process of the
author's Hue driver
([corytron/c4-hue-driver](https://github.com/corytron/c4-hue-driver)),
adapted the way his Modern Forms driver
([corytron/c4-modernforms-driver](https://github.com/corytron/c4-modernforms-driver))
adapted it first, and the device research with its edge-case notes
(below). The v1 contract is listed here when it lands.

## Start here

- [`status.md`](status.md) (current): what runs on the author's house
  (today AWOL's own driver, nothing of this project), what this repository
  has built, what is open (with the GitHub issues) and what is decided.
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
  hardware passes are a skeleton until the v1 contract); how a release is
  named, cut (the Release workflow) and brought to the house
  (`tools/deploy.py`); prereleases.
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
  can show, with a "Done" line per step; the install steps are written, the
  projector's are a skeleton until the v1 contract.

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
- [`research/07-devops-port-plan.md`](research/07-devops-port-plan.md)
  (record): the plan the scaffold was built from;
  [`scaffold-design.md`](scaffold-design.md) is the contract that came of it.

Edge cases, per the rule that they are written down before anything is
automated: for each case what happens, how the driver can tell, and whether
the driver acts by itself, offers a click, or does nothing without one.

- [`edge-cases-projector.md`](edge-cases-projector.md) (current): the
  projector and the network.
- [`edge-cases-control4.md`](edge-cases-control4.md) (current): Director,
  Composer, the room and the move from AWOL's own driver.

The checklist every feature contract answers:

- [`c4-av-guidelines.md`](c4-av-guidelines.md) (current): what Control4
  expects of a display driver in function and in UI, item by item, each with
  its source and how it applies to this projector.

## Reviews

None yet.

## History

None yet.

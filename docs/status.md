# Status of the AWOL projector driver (2026-12-30)

The single page of the present: what is built, what runs on the house, what is open. Contracts keep their
decisions; where they and this page disagree about the present, this page and the code win. History
(the 2.0 betas, the owner's answered questions, the full issue list) is in
[`archive/status-history.md`](archive/status-history.md).

## What runs on the house

- **Release 2.2 "Spider", build 137**, one device of `awol_ltv3500.c4z` (the `projector` proxy,
  "AWOL Vision LTV-3500 Pro Projector (community)"), installed in place on 2026-12-14 (deployment 8541861692);
  `deploy/house.yaml` reads `release: v2.2`, `build: 137`, `drivers: awol_ltv3500`, `debug_mode: Off`.
  Build 137 adds the #55 fix to build 126: an Off that comes while the projector's PJLink port has stalled (it takes
  connections and answers no one for minutes after a fast off and on) waits up to 10 minutes and is sent at the first
  answer, and the 4660 wait is 5 minutes instead of 90 s (whole-driver Monte Carlo `tests/mc/off55_mc.lua`: 3200 of
  3200 Offs land, build 126 failed 318 of 400; pjsim question (e)).
  Build 126 is 2.1 "Owl" (build 104, 2026-12-09) plus the #110 fix: a connect that times out is kept until it ends and then
  let go (no-op callbacks, a forced collection), so Director frees its socket. Build 104 leaked one socket per
  timed-out connect and exhausted Director's descriptors on 2026-12-12; build 116 freed them too slowly; build 126
  holds the count flat on the house (projector off, watches of 2026-12-13). 2.3 was made and retired: its fix ships
  as build 126 of 2.2 (the owner's decision).
  It is release 2.0 "Rachael" (build 90, 2026-12-08) plus the #95 fix: a projector that moved to an address the
  driver does not follow is Not Answering while its offer stands (10 minutes), then Off (#133). Automatic address
  finding and following are on.
  Beta 6 turns automatic address finding and following on (`Follow Address` On, `MAC Override` set; contract
  [`follow-enable-design.md`](follow-enable-design.md)). The three HDMI audio inputs are gone since beta 5 (#68,
  [`hdmi-audio-design.md`](hdmi-audio-design.md), departure D7); the room's audio goes to the receiver.
- **History of the device:** release 1.0 "Deckard" (build 40, `awol_projector.c4z`, the `tv` proxy) ran from
  2026-12-03; the cutover of 2.0-beta.1 on 2026-12-04 replaced it by a new device (a package's proxy cannot change
  after release), which is the room's Video End Point, fed by the receiver into its HDMI 2. `awol_projector.c4z`
  stays at 1.0 on its GitHub release. AWOL's own device is in the project, switched off and unchanged.
- **Controller:** OS 3.4.3, Composer Pro 3.4.2 on the Windows machine.
- **The projector:** AWOL Vision LTV-3500 Pro (`LTV-3500Pro`, firmware build 20250506), wired Ethernet, PJLink on
  with no password, Wake-on-LAN works; menu read on 2026-12-03: Default Source HDMI 2, CEC off, HDMI Auto Detect
  off, no sleep timer. An AV receiver switches the sources and feeds it one HDMI input; source switching and audio
  are the receiver's.
- The driver never changes another device (2.0 contract L7) or the projector's settings.

## On GitHub

- **Releases:** `v1.0-beta.1`, `v1.0` "Deckard" (build 40), prereleases `v2.0-beta.1` to `v2.0-beta.7` "Rachael"
  (builds 45, 50, 57, 61, 65, 73, 82), `v2.0` "Rachael" (build 90), prerelease `v2.1-beta.1` "Owl" (build 99), `v2.1` "Owl" (build 104), released without a hardware check of the
  move (the owner's decision), `v2.2` "Spider" (build 137; builds 116 and 126 replaced in place). The environment `house` records every install.
- **`main`** (build 150 on 2026-12-30) holds release 2.2: release 2.1, the #110 fix (pull requests #111, #116) and the
  #55 fix (#125), with the desired-state commit for build 137 (#126). On top of it, **unreleased and not on the
  house**: pull request #131 (#124, half of #102, two possible causes of #127) and pull request #130 (#94, #79, the
  other half of #102).
- Public repo, Apache-2.0; `main` protected (pull requests only, four CI checks, branch current); CodeQL, secret
  scanning and push protection on; project board 4 "AWOL projector driver"; labels as `.github/labels.json`.
- Discussions hold the releases and the install rounds up to #80; reports now go in the issue or PR.

## Open

Every open item is an issue (`gh issue list --state open`).

- **#133** A projector that moved while on and is not followed reads Off about 11 minutes later, with the Off sent to
  Control4 and the events fired. Reproduced in the fake runtime on builds 137 and 150.
- **#127** The update to build 137 recorded a stale saved On as "not sent in time" for a few seconds (cosmetic).
  Pull request #131 (not on the house yet) closes two ways a saved On could be left behind, possible causes; what the
  house showed was not reproduced. A stale On saved there already can show once more at the next update; if it shows
  at the update after that, these were not the cause.
- **#112** Minor follow-ups of the #110 fix, from its review.
- **#81** An address the driver writes after a page clear is live but missing from project backups.
- **#2** v1 research umbrella: still open under it, the Composer probe checks of part A (K1 to K20, PTK1, PTK2,
  AFK1); every contract row that names one stays pending. Release 2.0 ships `Power On Delay (s)` as built and the
  manual says what was not measured.

Known limits of what is on `main`:

- A moved projector reads Off once its offer is 10 minutes old (#133): always with Follow Address Off; with it On only
  when the move is offered but not written.
- A waiting Off can still be sent after a quick off and on with the remote (#124 item 4, left out on purpose; P17).
- Offers do not survive a Director restart: a moved projector that stays silent then reads Off (pull request #130).

Closed on 2026-12-30, fixed on `main`: #79, #94, #102, #124. Closed as not planned (2026-12-06): #66 (the e2e check's
AC3 fails about one run in three on the VM; CI does not run e2e). #55 (PJLink stalls after a fast off and on) came
back on 2026-12-14 and is fixed in build 137.

## Open questions for the owner

None blocks a build. Q16 (b): which receiver HDMI output carries ARC or eARC (K20, not asked). Q18 (AFH1, optional):
may the projector's network menu be set to a static address and back, cable out 10 s? Q19, only after H31: may a
Control4 power-on write `AVMT 10` unconditionally? Loose ends: whether the projector's remote IP is still the
controller (inferred yes from beta 5's power check); the `no_answer` text lists "shut down fully" among its causes
although Wake-on-LAN wakes that too; the `Send Key` list keeps nine keys while four were seen on the unit (a LIST
item freezes at the first install, v1 V12).

## Where things are

Contracts and the file map: [`v1-design.md`](v1-design.md) (1.0's contract, split in parts) and
[`projector-driver-design.md`](projector-driver-design.md) (2.0's); research digest
[`research/00-summary.md`](research/00-summary.md); the docs index [`README.md`](README.md); the Composer
checklist [`composer-checklist.md`](composer-checklist.md); release and deploy: [`release-checklist.md`](release-checklist.md),
[`cicd-gitops-design.md`](cicd-gitops-design.md).

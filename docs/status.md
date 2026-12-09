# Status of the AWOL projector driver (2026-12-08)

The single page of the present: what is built, what runs on the house, what is open. Contracts keep their
decisions; where they and this page disagree about the present, this page and the code win. History
(the 2.0 betas, the owner's answered questions, the full issue list) is in
[`archive/status-history.md`](archive/status-history.md).

## What runs on the house

- **Prerelease 2.0-beta.7 "Rachael", build 82**, one device of `awol_ltv3500.c4z` (the `projector` proxy,
  "AWOL Vision LTV-3500 Pro Projector (community)"), installed in place on 2026-12-08 (deployment 8383928385);
  `deploy/house.yaml` reads `release: v2.0-beta.7`, `build: 82`, `drivers: awol_ltv3500`, `debug_mode: Off`.
  Beta 7 is beta 6 plus the #78 fix.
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

- **Releases:** `v1.0-beta.1`, `v1.0` "Deckard" (build 40), prereleases `v2.0-beta.1` to `v2.0-beta.6` "Rachael"
  (builds 45, 50, 57, 61, 65, 73). The environment `house` records every install.
- **`main`** holds beta 6 (pull request #82) and its desired-state commit (#83); release 2.0's documents are in
  (#76).
- Public repo, Apache-2.0; `main` protected (pull requests only, four CI checks, branch current); CodeQL, secret
  scanning and push protection on; project board 4 "AWOL projector driver"; labels as `.github/labels.json`.
- Discussions hold the releases and the install rounds up to #80; reports now go in the issue or PR.

## Open

Every open item is an issue (`gh issue list --state open`).

- **#77** Automatic finding and following: Rounds 1 to 3 passed. Round 3 ran on the house on 2026-12-08, on beta 7:
  a move while on was followed in 13 s with Power State On throughout, and a Control4 On after a move in standby was
  followed back and landed in 51 s (results in a #77 comment). It left #94 and #95.
- **#75** Release 2.0 "Rachael": documents merged (#76); to be released from beta 7, then the desired-state pull
  request and the update in place.
- **#94** Follow Off: the "Now at …? Follow is Off" offer cleared itself 4 s after it was raised (Round 3, 84 (b));
  not reproduced in the fake runtime yet.
- **#95** Follow Off: a projector that moved while on is reported Off ("Off outside Control4"); the owner's decision.
- **#79** Follow: a discovery pass keeps retrying a refusing candidate for up to about 90 s after an Off; results
  are discarded and nothing is written. Low impact.
- **#81** An address the driver writes after a page clear is live but missing from project backups.
- **#2** v1 research umbrella: still open under it, the Composer probe checks of part A (K1 to K20, PTK1, PTK2,
  AFK1); every contract row that names one stays pending. Release 2.0 ships `Power On Delay (s)` as built and the
  manual says what was not measured.
- **#85** This slimming of CLAUDE.md and the contracts.

Closed as not planned (2026-12-06): #66 (the e2e check's AC3 fails about one run in three on the VM; CI does not
run e2e) and #55 (PJLink hold; betas 3 to 5 showed none on the house).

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

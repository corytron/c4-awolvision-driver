# Control4 ⇄ AWOL Vision projector driver

@~/projects/.c4-shared/CLAUDE.md

Control4 DriverWorks driver for the AWOL Vision LTV-3500 Pro ultra-short-throw laser projector, over its local network control (PJLink on TCP 4352, a second control server on TCP 4660, UDP 4352, Wake-on-LAN). Goal (owner, 2026-12-02): replace AWOL's own driver, whose commands often land only on the second press, with one whose every command lands the first time and which knows whether it did. The Hue project (`~/projects/c4-hue-driver`) is the reference for process; never change the other projects or message their sessions from here. All work for this project stays in `~/projects/c4-awolvision-driver/`.

## Hard safety lines (verbatim)

- **The projector serves the house while you test.** Reads of the projector are free, with one rule that is never broken: on TCP 4352 open a connection, send one line, read the reply and close at once (an open idle connection there blocks every other client, the controller's driver included). Anything that changes what the projector does (power, input, a key press, blanking the picture, Wake-on-LAN) runs only after I have said the room is free, and every such test restores the state it found.
- **No IR** (owner, 2026-12-03): the goal is never to control the projector by infrared. Everything goes over the network; if something proves impossible over the network (power-on from an off the network cannot undo, say), it is reported and decided then, not quietly replaced by an emitter.
- **No internet reliance.** Local network only: no cloud endpoint, update check or internet lookup, not even as a fallback or behind a switch. Control4 keeps working with the internet down.
- Do not invent projector commands or answers: a command is verified by a primary source (the PJLink specification, AWOL's published control documents, the firmware analysis in `docs/research/04-platform-community.md`) or by a query of the projector itself, and the docs say which.
- Never commit secrets or private data: no LAN addresses, MAC addresses, the projector's serial number or PJLink password, room or project names, keys or certificates. My private notes, probe output and the vendor's files live in `local/` (git-ignored); nothing in it is ever quoted into a tracked file, and the `secrets` check fails if git tracks anything there.
- Never copy passages of the Snap One docs, the PJLink specification or AWOL's materials into the repo; never vendor Snap One code, AWOL's driver or anything extracted from AWOL's firmware. PJLink is a licensed trademark: texts say the driver speaks the PJLink protocol, never use the logo or claim compliance. Keep the trademark and non-affiliation lines of NOTICE and the manual.
- Never print or commit the dev key (`~/.config/c4-awolvision-driver/devkey`); never hand a `--dev` package to anyone; never install a dev build as the production driver; never serve `build/release/` whole (use `python3 -I tools/serve_install.py <packages>`).
- No long test waits: nothing that needs more than about a minute of waiting on the house blocks a build or a release; questions only time can answer are parked for the next major release.

## Project rules

- **Control4 AV guidelines** (owner, 2026-12-03: "fully AV compliant to C4 best practices"): the projector behaves like Control4's own displays; checklist `docs/c4-av-guidelines.md`; sources `~/c4-tools/reference/docs-driverworks-proxyprotocol/source/includes/` (`17_projector_protocol_notifications/`, `18_projector_proxy_commands/`, `28_tv_proxy_commands/` to `30_tv_capabilities/`). Every feature contract has a "Control4 guidelines" section; a departure only where the projector cannot, with its reason.
- Lifecycle corner cases of anything automatic go into `docs/edge-cases-*.md` and the contract before code.
- **pjsim follows the driver** (owner, 2026-12-08): `~/projects/gpu-toolkit` `gpu_toolkit/pjsim.py` models this driver's timing and state logic (power, queue, transport, address, follower, finder, listener, `config.lua`). A change to any of these updates pjsim in the same sitting: a new row in its `BUILDS` with the branch behind `self.build`, a test in `tests/test_pjsim.py` mirroring the driver's new spec case, the affected question re-run on the GPU and `results/pjsim.md` updated. Say in the PR which pjsim build models it, or why it needs none (docs, UI text, Composer-only).
- Before adding an action, property, report or module ask whether a dealer other than this house would use it after the first install.
- Needs the owner's hands: a controller reboot from System Manager, the projector's remote or menu, saying when the room is free. Otherwise act and report.

## Placeholders

10.0.2.160 projector, 10.0.2.10 controller, 10.0.2.170 receiver, 192.0.2.7 VM, 192.0.2.8 Windows VM, 00:00:5e:00:53:01 MAC, `TEST-PASSWORD-NOT-REAL` (`docs/scaffold-design.md`).

## Where things are

- **State: `docs/status.md`** (what runs on the house, what is open; update it when that changes). Docs index and file map: `docs/README.md`. Research digest: `docs/research/00-summary.md`.
- Contracts: `docs/v1-design.md` is the index of 1.0's contract (split in `docs/v1-*.md`; read the index, then only the part you need; history is in `docs/archive/`); 2.0's is `docs/projector-driver-design.md`; other feature contracts `docs/*-design.md`.
- Layout: `src/awol_ltv3500/` (driver.lua, driver.xml, projector/, www/), `src/common/`, `tests/` (busted specs, fake C4 runtime `tests/helpers/fake_c4.lua`, fixtures), `tools/`, `deploy/house.yaml` (desired state), `local/` (private). Board: project 4 "AWOL projector driver" (`gh project item-add 4 --owner corytron --url <issue>`).
- Targets: OS 3.x and 4.x (house 3.4.3), minimum 3.3.0; Lua 5.1.

## Commands

- Checks: `tools/setup-checks.sh` once, then `tools/check.sh` before every commit (the CI checks; `--strict` in CI, `--only <name>...`). Alone: `luacheck src tests tools`, `busted tests`, `python3 tools/lua_limits.py`, `python3 tools/check_links.py`.
- Build: `tools/build.sh` gives `build/awol_ltv3500.c4z` and `build/manifest.json` (`<version>` is the git commit count); `--dev` adds the dev loop (`docs/dev-loop.md`; `tools/devserver.py` port 8082, `tools/devctl.py`).
- Fake projector (`docs/fake-projector-design.md`): `python3 -I tools/fakepj.py`; `tools/e2e_projector.sh` is the `e2e` check (VM only). The real unit: `python3 -I tools/hwcheck.py list|show|run <step>` (needs `--room-is-free` for a step that changes the projector; keeps the TCP 4352 rule); Composer probes in `tools/probes/`.
- Deploy: `docs/cicd-gitops-design.md`; `python3 tools/deploy.py start|done|failed|record|status`; releases `docs/release-checklist.md`. A release whose package is not on the house yet is a cutover (`deploy.py start` detects it).

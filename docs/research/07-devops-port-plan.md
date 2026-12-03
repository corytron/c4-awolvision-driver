# DevOps port plan: the Hue project's process for the AWOL projector driver

Research note, 2026-12-02. Read-only everywhere except this file. It answers
one question: how the new project gets the devops, process and tooling of the
owner's Hue project (`corytron/c4-hue-driver`, read at `main` 215821c), with
everything Hue-specific left behind, using the Modern Forms project
(`corytron/c4-modernforms-driver`, read at `main` b73ec58) as the precedent of
a port that was already done once. The device itself (protocol, scope,
minimum OS) belongs to the sibling research notes; where this plan needs one
of their answers it says **[DEVICE RESEARCH]**.

Conventions of this note:

- **ASSUMED** marks an inference not checked against a file, a command's
  output or GitHub's answer. Everything else was read (file and line given)
  or queried (`gh api` GET calls, 2026-12-02).
- Paths use `~` for the owner's home directory. "Hue" is
  `~/projects/c4-hue-driver` (this note read the worktree
  `.claude/worktrees/frosty-wiles-ec625c`, which is `main`), "MF" is
  `~/projects/c4-modernforms-driver`, "the new project" is
  `~/projects/c4-awolvision-driver`.
- **Proposals for the owner:** the local path `~/projects/c4-awolvision-driver`,
  the repository `corytron/c4-awolvision-driver` and the driver package
  `awol_projector.c4z`. Every other new name below derives from those three
  and changes with them.
- No LAN address, MAC, key or id of the house appears here. The only
  addresses written out are the placeholders this note proposes (section 2.3)
  and the RFC 5737 ones; the other projects' placeholders are cited by file
  and line, not written out, so that this file passes the new project's own
  secrets check unchanged. No Markdown links are used, so the links check
  has nothing to resolve here.

## 0. Summary

- **Size.** Hue tracks 485 files. About 25 are copied unchanged (the
  check, scan, label and parallel tools, three workflows, the dotfiles that
  name nothing), about 70 are adapted (renames, one package instead of five,
  a new slug, new placeholders, new ports; about 25 of them start from MF's
  version or merge the two), and about 390 stay behind: all 165 files of the
  five Hue drivers, about 95 Hue specs and fixtures, about 95 Hue documents
  and reviews, and the Hue-only tools (fake sync box, CA bundle, scene probe,
  dev-loop probes).
- **Hue and MF have diverged.** MF was ported on 2026-10-27 and both
  projects kept improving the same tools separately. Neither is a superset:
  Hue has the later security fixes of 2026-11-13 (the four-job Release
  workflow, the random dev-loop admin token, `serve_install.py`, the
  `<N>-dev` Driver Version, the `lua-limits` and `doc-tabs` checks); MF has
  what a *new* project needs (the `release: none` start state, prereleases
  before the first release, a generic private-data filter, a dev loop for
  any number of drivers, a scaffold contract). The port takes the union
  (section 3).
- **Two blockers to fix before the first commit** (section 6): the owner's
  private notes in `local/` fail the `secrets` check on the VM, and the VM's
  agent-model hook forces Sonnet 5.5 at `high` on every project except the
  Hue one, which contradicts an "Opus 5.5 at xhigh" rule copied from Hue.

## 1. Inventory

Verdicts: **copy** = unchanged; **adapt** = Hue's file with the changes
named; **MF** = take MF's version (named changes on top); **merge** = one
file built from both, base named first; **leave** = Hue-specific, not
ported (a "pattern" note says when its design is worth reusing later).

### 1.1 Top level

| Path | Verdict | What changes |
| --- | --- | --- |
| `LICENSE` | copy | Apache-2.0 text, names nothing |
| `NOTICE` | adapt | line 1-2: `c4-awolvision-driver: AWOL Vision LTV-3500 Pro driver for Control4`; copyright line keeps its form (year, the owner's name as in Hue's NOTICE); drop the Signify certificate paragraphs (lines 7-20) and the Philips Hue, Philips and HDMI trademark lines; add an AWOL Vision trademark line and a PJLink one (owners ASSUMED: AWOL Vision's company, and JBMIA for PJLink; verify with the device research); keep the Control4, Composer, DriverWorks line and a non-affiliation sentence naming AWOL Vision and Snap One |
| `README.md` | adapt | keep Hue's skeleton and order (badges; **Documents** line; What it does; Status and compatibility with What you need and Limits; Download; What a release contains; Verify a download; Prereleases; Install in Composer Pro; Updating; Use it; Documentation; Help and security; Contributing with Build from source, Repository layout, How a change reaches the house; License, trademarks and provenance); every slug and package name new (19 slug references today); at the scaffold the body says the driver is not ready, as MF's scaffold README did |
| `CHANGELOG.md` | adapt | an intro with no word on how codenames are chosen (MF's first one had it, section 3.2), then `## Unreleased` only |
| `CLAUDE.md` | adapt | section 4 of this note |
| `CONTRIBUTING.md` | adapt | "What never goes into the repository": the Snap One bullet unchanged; the Signify bullet becomes AWOL's materials, the PJLink specification's text and the stock AWOL driver; the private-data bullet gets section 2.3's placeholders (Hue lines 29-50 list Hue's); the checks list without `e2e`; the PR checklist's manual path; labels |
| `SECURITY.md` | adapt | mostly rewritten: supported versions, private reporting (slug), what counts, trust boundaries for a plain-TCP control protocol on the LAN (no TLS, no certificate bundle, a PJLink password if the projector uses one [DEVICE RESEARCH], Wake-on-LAN broadcasts), what is checked automatically (same tools), the dev key |
| `CODE_OF_CONDUCT.md` | adapt | line 9 "the Hue drivers" and line 15 "bridge ids" (MAC, serial number, PJLink password instead); the contact line stays |
| `.busted` | adapt | line 3: `lpath = "src/?.lua;src/awol_projector/?.lua;tests/?.lua"` |
| `.luacheckrc` | adapt | lines 12-31: one `files["src/awol_projector/driver.lua"]` with the DriverWorks entry points the driver defines (`ReceivedFromNetwork`, `OnConnectionStatusChanged` and the rest) and its own CUSTOM_SELECT list functions; drop the Hue list functions; `files["tests"]` unchanged |
| `ruff.toml` | copy | |
| `.gitignore` | adapt | Hue's five lines, MF's `**/devkey.lua` (MF `.gitignore` lines 6-8), and `local/` for the owner's private notes (section 6, R1) |
| `.gitleaks.toml` | MF | title; `lan-address` with a new allowlist (TEST-NET-1 to 3, `0.x` version-like numbers, loopback and the textbook values, the mDNS and SSDP groups, section 2.3's placeholders); `house-subnet` unchanged (it refuses, allows nothing); MF's `mac-address`, `account-email`, `dev-key` and `dev-key-file` rules; drop Hue's application key, bridge id, bridge OUI and sync box allowlist (Hue lines 21-26, 46-92, 150-165) and MF's `modernforms-client-id` and `federated-identity`; add `pjlink-password` (a password beside a word naming it; `TEST-PASSWORD-NOT-REAL` allowed) and, once known, the projector vendor's MAC prefix and serial-number shape [DEVICE RESEARCH]; path allowlist `^build/`, `^\.claude/worktrees/`, `__pycache__`, plus the `local/` decision |
| `deploy/house.yaml` | MF | `environment: house`, `release: none`, `build: none`, `drivers: awol_projector`, `debug_mode: Off`; projector settings worth pinning (a poll interval, say) only when the driver has them, with ranges read from `driver.xml` as Hue does for its stream settings |

### 1.2 `.github/` (not the workflows)

| Path | Verdict | What changes |
| --- | --- | --- |
| `CODEOWNERS` | copy | `* @corytron` |
| `actionlint.yaml` | copy | the `vulnerability-alerts` ignore; drop it once the pinned actionlint knows the scope |
| `dependabot.yml` | copy | actions and `/tools` pip, weekly, 7-day cooldown, label `dependencies` |
| `release.yml` | copy | note-category labels |
| `labels.json` | adapt | `hue-api` (lines 28-30) becomes `projector-api`, "The projector's network control (PJLink and anything AWOL adds), models and firmware", colour `fbca04`; `hardware` (lines 18-20) reads "Needs the controller, the projector, the receiver or a phone to close"; the other 13 unchanged |
| `codenames.json` | adapt | `{}` until the coordinator names 1.0 before its first build |
| `codename-notes.json` | adapt | `{}`; Hue's file name and its `{codename_note}` field (MF calls the same thing `codename-meanings.json` and `{meaning}`) |
| `release-notes.md` | adapt | slug (lines 31, 40), device words |
| `prerelease-notes.md` | merge (MF, then Hue's field name) | MF's `<!-- if stable -->` / `<!-- if no stable -->` blocks, so `1.0-beta.N` can ship before 1.0; "Going back" before 1.0 is the stock AWOL driver; slug (Hue lines 7, 19, 23, 29); placeholders; `{codename_note}` |
| `PULL_REQUEST_TEMPLATE.md` | adapt | lines 36-38: the manual is `src/awol_projector/www/documentation.html` |
| `ISSUE_TEMPLATE/config.yml` | adapt | slug, lines 4 and 7 |
| `ISSUE_TEMPLATE/bug_report.yml` | adapt | asks for Driver Version, Control4 OS and Composer versions, the projector's model and firmware as the driver shows them, how it is wired (receiver), the status property texts, Lua output; placeholders |
| `ISSUE_TEMPLATE/beta-feedback.yml` | adapt | lines 9-11 (placeholders), 20 (device name), 40-62 (bridge model and software become projector model, firmware, network standby setting [DEVICE RESEARCH]) |
| `ISSUE_TEMPLATE/feature_request.yml` | adapt | the "not in scope" text (lines 10-11), the areas list (lines 35-36), the test pledge (line 46) |

### 1.3 `.github/workflows/`

| Path | Verdict | What changes |
| --- | --- | --- |
| `ci.yml` | adapt | job names unchanged (they become the required checks); test job line 71 without `e2e` (`--only lua-lint lua-test lua-limits`); artifact `awol-drivers-build-<run>` (line 187); tooling job line 223 unchanged; every action, rock and packager pin as Hue has them today |
| `release.yml` | merge (Hue, then MF) | Hue's four jobs (tag; test with the rocks; build on a fresh runner without them; publish, which runs no third-party code); MF's step "Compare every packaged file with this run's commit" (MF `release.yml:518`) in the publish job; env `C4_AWOL_RELEASE_TAG` (Hue line 233); `awol-drivers-<tag>-build`, `awol-drivers-<tag>` and `awol-drivers.intoto.jsonl` (Hue lines 335, 404, 538-582, 685) |
| `drift.yml` | copy | generic; relies on `deploy.py drift` treating `release: none` as "nothing to deploy" (MF's `deploy.py`) |
| `labels.yml` | copy | |
| `scorecard.yml` | copy | |
| `code-scanning-triage.yml` | adapt | the repository guard (line 34) and the board number in its comment (MF line 15 has one) |
| `dependabot-auto-merge.yml` | adapt | the repository guard (line 29) |

### 1.4 `tools/`

| Path | Verdict | What changes |
| --- | --- | --- |
| `check.sh` | adapt | drop `e2e` (lines 20, 60, 74, 104-105) until the project has an end-to-end harness; the other 14 checks, their order, `--strict`, `--only` and `JOBS` unchanged |
| `setup-checks.sh` | copy | pinned ruff, zizmor, shellcheck-py, actionlint, gitleaks into `~/.local/bin` |
| `requirements-checks.txt` | copy | hash-pinned |
| `parallel.py` | copy | Hue's one tool for luacheck shards, busted per spec file and unittest per module (MF has three tools instead, section 3.1) |
| `lua_limits.py` | copy | its comment (line 8) cites the Hue bridge's history; harmless, reword at will |
| `check_doc_tabs.py` | copy | MF has no such check |
| `code_scanning_issue.py` | copy | reads the repository from `gh` |
| `labels_sync.py` | copy | never deletes |
| `check_links.py` | adapt | `REPOSITORY` (line 68) and the docstring (line 21) |
| `changelog.py` | merge (Hue, then MF) | Hue's file names (`codename-notes.json`, lines 76-77); `INTRO` (line 111) names the AWOL driver; port MF's conditional blocks and its notes path for a prerelease with no stable release, which Hue refuses (lines 1083-1087; tested 2026-12-02 on a scratch copy: "a prerelease's notes name the release it follows, and CHANGELOG.md lists none") |
| `build.sh` | merge (Hue, then MF) | Hue's base: one package per `src/*/driver.xml`, tracked files only (I-8), `build_version.lua` and `build_kind.lua` (`<N>-dev`, I-4), the staged Documentation tab through `check_doc_tabs.py`, parallel builds; MF's additions: refuse symbolic links, reopen every package and compare it with its stage; rename the devkey path and env (line 14), the release-tag env (lines 109-111); drop the sync box CA lines (182-196), the Hue dev-module list (199-208: replace with the projector's own dev modules) and the `hue_bridge` special case (234) |
| `deploy.py` | merge (MF, then Hue) | MF's base: `release: none`, keys without the stream settings, Debug Mode read from `driver.xml`, the generic private filter (IPv4 not a placeholder, MAC, e-mail); Hue's additions: `record --build N-dev` and `payload.dev` counted as drift (I-4), the brief pointing at `serve_install.py`; the Windows folder `C:\c4-awol\drivers\<tag>\` and `C:\c4-awol\shots\`; the brief's read-back list (every device's Driver Version and Debug Mode, then the projector's own rows) |
| `devserver.py` | merge (MF, then Hue) | MF's base: one tree per `src/<driver>/`, no TLS listener; port 8082; key dir `c4-awolvision-driver`, env `C4_AWOL_DEVKEY_FILE`, HMAC domain `c4-awol-devloop/1` (MF line 151); Hue's random admin token per start, written to `server.json` (Hue docstring lines 34-39, I-1) instead of MF's token derived from the key |
| `devctl.py` | merge (MF, then Hue) | reads the admin token from `server.json` (Hue) |
| `serve_install.py` | adapt (Hue; MF has none) | port 8093 (line 54), temp prefix and server name (lines 139, 156), the brief's folder (line 238) |
| `collect.py` | adapt | default port 8094 (line 80) |
| `gh-discussion.py` | MF | MF's IPv4, MAC and house-subnet patterns with section 2.3's placeholders; Hue's patterns (lines 41-46) are Hue-only |
| `regress.sh` | adapt later | every step is the Hue bridge's; write the projector's dev-loop regression pass with v1 |
| `composer/Composer.psm1` | MF | MF already renamed Hue's `Get-ComposerBridgeStatus` and `Format-BridgeStatus` (Hue lines 617-640); here `Get-ComposerProjectorStatus` and `Format-ProjectorStatus`; import path `C:\c4-awol\` (line 2); upload to port 8094 (Hue lines 749-751) |
| `composer/Shots.ps1` | adapt | `C:\c4-awol\shots` (lines 5-8, 30, 33, 321); the neutral text set (line 905) |
| `make_icons.py` | leave until icons | MF waited until 1.1; then take MF's version, which has tests |
| `gen_ca_bundle.sh` | leave | Signify certificates |
| `smart_scene_probe.py` | leave | Hue scenes |
| `fakebox.py`, `fakebox/` (8 files) | leave (pattern) | a fake projector on the VM (`tools/fakepj/`: model, server, faults, scenarios, conformance) built the same way is a v1 decision |
| `e2e_syncbox.sh` | leave (pattern) | see R9 for TCP |
| `probes/*.lua` (4) | leave | Hue dev-loop probes |
| MF's `mf_probe.py` | pattern | `tools/pj_probe.py read|check|fixture`: reads free, write checks only after the owner is told what the projector will do, every check restores the state it found (MF CLAUDE.md, Commands) |
| MF's `probes/` | pattern | a throwaway Composer probe package for checks only Director can answer, deleted after its milestone |

### 1.5 `tools/tests/`

| Path | Verdict | What changes |
| --- | --- | --- |
| `test_code_scanning_issue.py`, `test_labels_sync.py`, `test_lua_limits.py`, `test_check_doc_tabs.py`, `test_parallel.py` | copy | |
| `test_changelog.py` | merge | plus MF's no-stable cases |
| `test_deploy.py`, `test_devserver.py`, `test_devctl.py` | merge | follow their tools (MF base, Hue's I-1 and I-4 cases) |
| `test_check_links.py`, `test_collect.py`, `test_serve_install.py` | adapt | slug and ports |
| MF's `test_build.py` | MF | parallel builds byte for byte the serial ones |
| `test_fakebox_*.py` (6), `test_smart_scene_probe.py` | leave | |

### 1.6 `src/common/`

| Path | Verdict | What changes |
| --- | --- | --- |
| `log.lua` | copy | identical in both projects apart from MF's header comment |
| `num.lua` | copy | finite-number and timestamp checks for anything from outside (Hue #486, #487); generic |
| `dispatch.lua` | MF | actions only as `LUA_ACTION`, one handler table per proxy binding; port Hue's `proxy_binding_ok` guard (#483) only if the driver gets more than one proxy |
| `devloop.lua` | MF | generic trees, no bridge forwarding; domain string (MF line 94) |
| `device.lua` | leave | the light_v2 and keypad machine |
| `link.lua`, `https.lua`, `tlscheck.lua` | leave | the Hue bridge's offline notice, HTTPS and TLS self-check |
| `mdns.lua` | leave | unless the device research picks mDNS for discovery (PJLink's own search is a UDP broadcast, ASSUMED) |

### 1.7 `tests/`

| Path | Verdict | What changes |
| --- | --- | --- |
| `helpers/fake_c4.lua` | MF | MF's copy is already free of the Hue coupling (Hue lines 211-227, 314-315, 694, 1352, 1442, 1482-1491, 1550); module prefixes `common%.` and `projector%.`; add fakes when the driver first uses an API: `C4:SendWOL` (documented at `docs-driverworks-api/source/includes/32_serial_network_device/_22-SendWOL.md`; file exists, contents not read here), a static `<connection>` network binding if the driver declares one rather than calling `CreateNetworkConnection` (both fakes model only the dynamic kind, ASSUMED sufficient otherwise), Hue's several-proxy support (#514 C1.1) only if needed |
| `helpers/fake_syncbox.lua`, `helpers/real_url.lua`, `helpers/mdns_packet.lua` | leave | |
| `fixtures/` (8) | leave | new invented projector fixtures, recorded or written from the specification |
| `e2e/` | leave | |
| `spec/drivers_spec.lua` | MF | generic over every `src/*/driver.xml` |
| `spec/fake_harness_spec.lua`, `spec/devloop_spec.lua`, `spec/dispatch_spec.lua`, MF's `spec/log_spec.lua` | MF | follow their modules |
| `spec/num_spec.lua` | copy | |
| a new `spec/awol_projector_driver_spec.lua` | new | the skeleton's load, start, stop and Driver Version checks |
| the other ~95 Hue specs | leave | |

### 1.8 `docs/`

| Path | Verdict | What changes |
| --- | --- | --- |
| `README.md` (index) | adapt | Hue's labels (current, contract, record) and sections (Start here, Runbooks, Feature contracts, Research, Reviews, History), with MF's "Process and tooling" grouping |
| `status.md` | adapt | new, in MF's scaffold-day shape: "Scaffolded on <date>; nothing to install", What runs on the house (nothing of this project; `release: none`), On GitHub (what was read that day) |
| `design.md` | adapt | new engineering notebook: Method, Targets, Driver structure, Transport, State model, each API claim marked verified or assumed |
| `scaffold-design.md` | new (MF precedent) | the contract of this port: names, ports, placeholders, checks, build and manifest, desired state, GitHub conventions, the skeleton driver, what is left out; sections 1 to 3 of this note are its draft |
| `cicd-gitops-design.md` | merge | Hue's contract with its dated "Current" lines folded into present tense, MF's `release: none` paragraph in section 6, no Hue history |
| `changelog-design.md` | merge | Hue's, plus MF's paragraph on prereleases before the first release |
| `prerelease-design.md` | MF | 1.0 betas before 1.0 |
| `release-checklist.md` | adapt | sections 0 (VM), 2 (release in Composer), Naming, How a release is cut, Deploy to the house and Prerelease are generic; sections 1 and 3 are rewritten for the projector; Hue's section 4 (CA pinning after an OS upgrade) has no counterpart without TLS: replace it by the projector's own after-upgrade check |
| `dev-loop.md` | MF | plus Hue's admin-token, install-server and `<N>-dev` paragraphs |
| `composer-remote.md` | MF | the 18 rules unchanged, paths and ports new, Hue's history dropped, "Learned 2026-10-27" cited in the Hue repository |
| `composer-checklist.md` | adapt | Hue's "Before you start" (lines 26-50) generalised; projector sections later |
| `c4-lighting-guidelines.md` | leave | replaced by an AV checklist if the owner keeps that rule (section 4, owner decision 10) |
| `driver-locals-design.md` | leave | its rule (180 locals, 50 upvalues) is `lua_limits.py`'s docstring and one row of the CI/CD contract |
| `doc-accuracy-design.md`, `doc-coherence-design.md` | leave | records; their method is reusable |
| `documentation-plan.md`, `icons-research.md`, `screenshots-plan.md`, `licensing-research.md`, `edge-cases-control4.md` | leave (reference) | read in the Hue repository for the Documentation tab, icons, house-free screenshots, going public, Director's behaviour |
| every other Hue contract, research note and `reviews/` (19 files) | leave | |

### 1.9 Outside the repository

| What | Verdict | Notes |
| --- | --- | --- |
| `~/setup-vm.sh` | unchanged, not ported | not in either repository; clones only the API and Fundamentals docs (lines 54-63), while the projector proxy sections live in `~/c4-tools/reference/docs-driverworks-proxyprotocol/source/includes/17_projector_protocol_notifications/` and `18_projector_proxy_commands/`, already on this VM |
| `~/c4-tools/` | shared | packager pinned at the same commit as both projects |
| `~/.config/c4-awolvision-driver/` | new | the dev key, a fake projector's state |
| `.claude/settings.local.json` in the new checkout | owner | Hue's has 26 allow rules and an `autoMode` paragraph naming its repository; MF has none; the user's global git excludes keep it untracked |
| `~/.claude/hooks/agent-model-guard.sh` | owner | section 6, R2 |
| Windows VM `C:\c4-awol\` | new | `Composer.psm1` and `Shots.ps1` copied there by a one-time brief |
| The coordinator's memory | new | a project note and a codename note for this project, like the other two |

## 2. Hard-coded Hue-isms

### 2.1 Names and numbers

| Item | Hue | MF | New (proposal) |
| --- | --- | --- | --- |
| Repository | `corytron/c4-hue-driver` | `corytron/c4-modernforms-driver` | `corytron/c4-awolvision-driver` |
| Local checkout | `~/projects/c4-hue-driver` | `~/projects/c4-modernforms-driver` | `~/projects/c4-awolvision-driver` |
| Packages | five `hue_*.c4z` | `modernforms_fan.c4z`, `modernforms_breeze_fan.c4z` | `awol_projector.c4z` (`src/awol_projector/`) |
| Lua module folder | `bridge/`, `light/`, `syncbox/` | `fan/` | `projector/` |
| Composer driver name | Hue Bridge, Hue Light, ... | Modern Forms Fan | "AWOL LTV-3500 Pro" (ASSUMED; must be told apart from AWOL's own driver in the Items search) |
| Project board | user project 1 "Hue driver" (public, not linked to the repository) | 2 "Modern Forms driver" (private, linked) | next free number (4 ASSUMED: 1, 2 and 3 exist), "AWOL projector driver" |
| GitHub environment | `house` | `house` | `house` (the same house; separate repositories) |
| Drift issue title | `Deploy vX.Y (build N) to the house` | same | same |
| Dev key | `~/.config/c4-hue-driver/devkey`, `C4_HUE_DEVKEY_FILE` | `~/.config/c4-modernforms-driver/devkey`, `C4_MF_DEVKEY_FILE` | `~/.config/c4-awolvision-driver/devkey`, `C4_AWOL_DEVKEY_FILE` |
| Dev-loop HMAC domain | `c4-hue-devloop/1` | `c4-mf-devloop/1` | `c4-awol-devloop/1` |
| Release-tag env | `C4_HUE_RELEASE_TAG` | `C4_MF_RELEASE_TAG` | `C4_AWOL_RELEASE_TAG` |
| Artifacts | `hue-drivers-*`, `hue-drivers.intoto.jsonl` | `mf-drivers-*` | `awol-drivers-*`, `awol-drivers.intoto.jsonl` |
| Dev server | 8080 (TLS 8443) | 8081 | 8082 |
| Install server | 8090 (`serve_install.py`) | 8091 (`http.server`) | 8093 (`serve_install.py`) |
| Screenshot receiver | 8090 (`collect.py`) | 8092 | 8094 |
| Fake device | 8450 boxes, 8444 control | none | fake projector 4352 on the VM for live tests, system-picked loopback ports in tests, control 8095 (ASSUMED, only if built) |
| Windows folder | `C:\c4-hue\` | `C:\c4-mf\` | `C:\c4-awol\` |
| API label | `hue-api` | `mf-api` | `projector-api` |
| Codename files | `codenames.json`, `codename-notes.json` | `codenames.json`, `codename-meanings.json` | `codenames.json`, `codename-notes.json`, both `{}` |

### 2.2 Where they are hard-coded (Hue `main`, file:line)

| File | Lines | What |
| --- | --- | --- |
| `CLAUDE.md` | 14 and throughout | slug in the code-scanning commands; board 1 |
| `docs/cicd-gitops-design.md` | 607 | `gh project item-add 1` |
| `docs/release-checklist.md` | 353, 366-367, 417 | board 1, slug in the attestation command, the Environments link |
| `.github/workflows/ci.yml` | 71, 187 | `e2e`; `hue-drivers-build-*` |
| `.github/workflows/release.yml` | 233, 335, 404, 538-582, 685 | `C4_HUE_RELEASE_TAG`; artifact and in-toto names |
| `.github/workflows/code-scanning-triage.yml` | 34 | `github.repository == 'corytron/c4-hue-driver'` |
| `.github/workflows/dependabot-auto-merge.yml` | 29 | the same guard |
| `.github/prerelease-notes.md`, `.github/release-notes.md` | 7, 19, 23, 29; 31, 40 | slug, "the Hue Bridge driver", bridge id |
| `.github/ISSUE_TEMPLATE/config.yml` | 4, 7 | slug |
| `.github/ISSUE_TEMPLATE/beta-feedback.yml` | 9-11, 20, 40-62 | placeholders, bridge model and software |
| `.github/labels.json` | 18-20, 28-30 | `hardware` text, `hue-api` |
| `.github/PULL_REQUEST_TEMPLATE.md` | 36-38 | manual paths |
| `.busted` | 3 | `src/hue_bridge`, `src/hue_light`, `src/hue_syncbox` |
| `.luacheckrc` | 12-31 | the four driver files and their list functions |
| `.gitleaks.toml` | 11, 21-26, 46-92, 98-135, 150-165 | title, certificate paths, sync box placeholders, key and bridge-id rules, the placeholder addresses, the bridge OUI |
| `deploy/house.yaml` | 5-10 | five drivers, `stream_timeout_s`, `stream_watchdog_s` |
| `tools/build.sh` | 2-3, 14, 109-111, 182-208, 234 | driver list comment, devkey path, release-tag env, sync box CA, Hue dev modules, the bridge's `device.lua` removal |
| `tools/check.sh` | 20, 60, 74, 104-105 | `e2e` |
| `tools/deploy.py` | 2, 7, 84, 87, 89-93, 126-131, 313-314, 323, 352-361, 1010, 1047, 1090, 1114-1125 | environment, house keys, stream ranges, the bridge-id placeholder and patterns, error texts, `C:\c4-hue\`, the brief's bridge lines |
| `tools/devserver.py` | 2, 6, 17-20, 29-31, 132-157, 262, 265, 755, 822, 1031-1042, 1092-1093 | the bridge's trees, port 8080, key path and env, HMAC domain, the `src/hue_bridge` check |
| `src/common/devloop.lua` | 96 and comments 12-39 | HMAC domain; the bridge's forwarding |
| `tools/devctl.py` | 13, 171-173, 429, 460, 463 | the bridge and its device trees |
| `tools/serve_install.py` | 25, 54, 139, 156, 238 | port 8090, names, `C:\c4-hue\` |
| `tools/collect.py` | 4, 80 | port 8090 |
| `tools/check_links.py` | 21, 68 | `REPOSITORY` |
| `tools/gh-discussion.py` | 16-21, 41-46 | Hue's private patterns and placeholders |
| `tools/changelog.py` | 111, 1083-1087 | the Documentation tab's intro naming five Hue drivers; refusal of a prerelease without a release |
| `tools/composer/Composer.psm1` | 2, 617-640, 749-751 | `C:\c4-hue\`, the bridge helpers, port 8090 |
| `tools/composer/Shots.ps1` | 5-8, 30, 33, 321, 905 | `C:\c4-hue\shots`, the neutral words |
| `NOTICE`, `CODE_OF_CONDUCT.md` | 1-26; 9, 15 | names, certificates, trademarks; topic and private-data words |

Check after the port: `git grep -n -E 'c4-hue|C4_HUE|hue_|C:\\c4-hue|c4-modernforms|C4_MF|modernforms_|C:\\c4-mf|\b80(80|81)\b|\b809[0-2]\b'` over the new tree must find only deliberate references to the reference projects. A forgotten repository guard in the two workflows above disables code-scanning triage or Dependabot auto-merge without any error.

### 2.3 Placeholders (the repository is public)

| What | Placeholder |
| --- | --- |
| Projector address | `10.0.2.160` (a moved or second projector `10.0.2.161`, `10.0.2.162`) |
| Controller | `10.0.2.10` (MF's) |
| AV receiver, if a document needs it | `10.0.2.170` |
| VM / Windows VM | `192.0.2.7` / `192.0.2.8` (both projects' convention) |
| Projector MAC (Wake-on-LAN needs it, so it is configuration and private) | `00:00:5e:00:53:01`, a second `00:00:5e:00:53:02` (RFC 7042 documentation range, MF's rule) |
| PJLink password | `TEST-PASSWORD-NOT-REAL` (after Hue's `TEST-TOKEN-NOT-REAL`) |
| Serial number, projector name | [DEVICE RESEARCH: their shapes]; an all-zero value of that shape; "Example Projector" |
| Rooms, project | "Example Room", "Second Room", "Example Project" (MF's) |

Every new placeholder goes into the `lan-address` allowlist of `.gitleaks.toml` and the passing lists of `deploy.py` and `gh-discussion.py` in the same commit.

## 3. What Modern Forms did differently, and which to follow

### 3.1 Point by point

| Point | Hue | MF | Follow | Why |
| --- | --- | --- | --- | --- |
| A contract for the port | none needed | `docs/scaffold-design.md`: names, ports, placeholders, checks, build, desired state, conventions, skeleton, what is left out | MF | agents and later sessions build against one text; "adapt, never copy blindly" is its rule |
| Start state | `deploy.py validate` refuses `release: none` (tested 2026-12-02) | `release: none` / `build: none`, no drift issue while nothing is recorded | MF | a new project has no release |
| Betas before 1.0 | `changelog.py notes` refuses (tested 2026-12-02) | conditional blocks in `prerelease-notes.md`, `changelog.py` support (commit ce767bd) | MF | the first build the house runs will be a beta, as MF's was |
| Private-data filter (`deploy.py`, `gh-discussion.py`) | Hue patterns (bridge-id prefix, key store name) | any IPv4 that is not a placeholder, MAC, client id, e-mail | MF | generic; add the projector's own shapes |
| gitleaks rules | key, bridge id, OUI | MAC, e-mail, dev key, dev key file | MF | the same reason |
| Dev loop | the bridge forwards trees to devices; TLS listener for C4:url experiments; random admin token (I-1) | one tree per driver, polled by the device itself; no TLS; token derived from the key | MF + Hue's I-1 | a single TCP driver needs no forwarding; I-1 fixed a real hole (a dev package holds the key, so a key-derived token lets any holder drive the server) |
| Serving a test build | `serve_install.py`: only the named files, random path, stops after the download (#481) | `build.sh --serve` and `http.server` over `build/serve`, stopped by hand | Hue | nothing to forget running |
| A dev build's identity | Driver Version `<N>-dev`, `record --build N-dev`, `payload.dev` is drift (I-4) | none | Hue | a dev build is never taken for the release with the same number |
| Parallel tooling | one `parallel.py` | `luacheck_jobs.lua`, `busted_parallel.py` with `.lua`, `unittest_parallel.py` | Hue | one tool, one test file, the same verdict; MF's per-class unittest split gains nothing on a small project |
| Lua limits, Documentation tab safety | `lua-limits`, `doc-tabs` checks | neither | Hue | both are cheap and were security or reliability findings |
| Release workflow | four jobs, rocks never where packages are built (I-3) | three jobs, plus a byte comparison of every packaged file with the tagged commit | Hue + MF's step | each closes a different gap |
| `build.sh` integrity | tracked files only (I-8), Documentation tab re-checked | refuses symbolic links, reopens each package and compares it with its stage | both | the same |
| Codename blurb file | `codename-notes.json` (#464) | `codename-meanings.json` (#192) | Hue | the brief's name; same function |
| `dispatch.lua` | `proxy_binding_ok` guard | `LUA_ACTION`-only actions, per-binding handler tables | MF | the actions rule is a hardening finding (MF #214) |
| Fake runtime | several proxies, coupled to the fake sync box | decoupled | MF | less to cut away |
| `drivers_spec.lua` | Hue-specific | loops over every `src/*/driver.xml` | MF | generic |
| `CLAUDE.md` rules | some owner rules live only in memory | written in: no one-off tooling in the driver, Control4 is the source of truth, no long test waits, no manual steps, a References section, placeholders pointed at the scaffold contract | MF | a new session reads `CLAUDE.md`, not the Hue coordinator's memory |
| Learning the device | the bridge's API was read from docs and the dev loop | M0 read-only checks from the VM (#11), M1 probes (Composer probe package, `mf_probe.py`, #17), then the v1 contract (#12) | MF | facts before contract, with no driver code shipped for one-off reads |
| Replacing a stock driver | n/a | manual cutover in `docs/migration-design.md`, "the way back" in the prerelease notes, `<replaces>` forbidden, no migration report in the driver (#45) | MF (owner confirms) | the projector replaces AWOL's own driver the same way |
| Ports | 8080, 8090 | moved so both projects run at once | the same idea | a third set |
| Labels on GitHub | the file's labels plus GitHub's defaults (`duplicate`, `help wanted`, `invalid`, ...) | exactly the file's labels | MF (owner decision) | `labels_sync.py` never deletes; the defaults go by hand once (ASSUMED that MF did so) |
| Project board | public, not linked to the repository | private, linked | linked; visibility the owner's | |
| Composer module | `Get-ComposerBridgeStatus` | renamed for the fan, header says what was ported | MF | |

### 3.2 Mistakes to avoid (from the history of both)

1. **The codename rule in public text.** MF's first `CHANGELOG.md` intro (commit 8c47453, 2026-10-27) described how names are picked. It was removed on 2026-11-08 (#128, #130), but the public history keeps it. Hue's board 1 also carries a stale description (build 237, the theme). Write no selection rule anywhere: changelog intro, README, board, issues, Discussions, commit messages.
2. **One-off tooling in the driver.** MF built a Migration Report and a Stock Device row for its single cutover and removed them (#45). The projector's equivalent (reading the stock AWOL driver's settings, say) goes into VM scripts, the dev loop or Windows-session reads.
3. **Real data in history.** Hue rewrote its history twice to remove real addresses and the bridge id (`docs/licensing-research.md`, 2026-10-24 and 2026-10-25). Start clean: `.gitignore` with `local/` and `.gitleaks.toml` in place before the first `git add`, explicit paths in every `git add`, and the history scan (`gitleaks git --all` on the VM) before the first push.
4. **Rules that drift from enforcement.** MF's `CLAUDE.md` says a hook refuses any model but Opus 5.5 at `xhigh`; the hook requires Sonnet 5.5 at `high` for every project but the Hue one (section 6, R2).
5. **Forks that stop learning.** MF missed Hue's later fixes (I-1, I-4, #481) and Hue never got MF's start state. Record in `docs/scaffold-design.md` the upstream commit each ported file came from (Hue 215821c, MF b73ec58), so a later fix in either can be carried over on purpose.
6. **Agent effort.** MF's first agents ran at `max`; the owner moved them to `xhigh` (#45, 2026-11-04). The rule today is the owner's to state (R2).
7. **Side-session relays.** The MF session started as a side session and relayed its reports into the Hue sessions until it was detached (owner, 2026-11-07). The AWOL coordinator runs as a top-level session and briefs only the Windows session.

## 4. Draft of the new project's `CLAUDE.md`

Placeholders are bold and bracketed. Section numbers named in it are those
of `docs/scaffold-design.md`, which the coordinator writes from sections 1
to 3 of this note.

~~~markdown
# Control4 ⇄ AWOL Vision projector driver

Custom Control4 DriverWorks driver for the AWOL Vision LTV-3500 Pro ultra-short-throw laser projector, over the projector's local network control (**[DEVICE RESEARCH: protocol; most likely PJLink on TCP 4352, with Wake-on-LAN to leave network standby]**). Personal project for one home, public on GitHub under the Apache License 2.0 since **[DATE OF CREATION]** (see "Licensing" below). Its process is copied from the owner's Hue project (`corytron/c4-hue-driver`, `~/projects/c4-hue-driver`), adapted the way the Modern Forms project (`corytron/c4-modernforms-driver`) adapted it first; the Hue project is the reference for anything this file does not settle.

**The goal** (owner, 2026-12-02): replace AWOL's own Control4 driver, which rarely does what is asked (a command often lands only on the second press, power on and off included, with no consistent pattern), with a driver whose every command lands the first time, every time, and which knows whether it did.

## How I want you to work

- **Plan first, then build.** For any new feature or fix, explore, then state the approach and the files you'll touch. **Standing approval (carried over from the Hue project, where it dates from 2026-10-24): I approve everything, every time** — plans, installs, Director restarts, Composer changes, deletes, merges. Don't stop to ask me to confirm; do it and report. Ask only when a real design choice needs my answer or something needs my hands (a controller reboot from System Manager, the projector's remote or its menu, a look at the screen).
- **No one-off tooling in the driver.** Nothing goes into a shipped driver whose only use is gathering facts about this one house or a single sitting. Gather them from outside: scripts on this VM (`tools/`), the dev loop (`--dev` builds only), or the Windows session's UI Automation reads, Copy All files and screenshots. Before adding an action, property, report or module, ask whether a dealer or owner other than this house would use it after the first install.
- **Edge cases before automation.** Before designing anything that acts on its own over the life of the system (finding the projector, following its address, waking it, syncing names, creating or removing devices, replacing the stock driver), send research agents to enumerate the lifecycle corner cases on both sides (projector and Control4: things added, moved to a new address, renamed, replaced, factory reset, firmware updated, network standby switched off, password changed, unplugged, restored from backup) and decide per case what is automatic, what is only offered, and what is forbidden without a click. The findings go into `docs/edge-cases-*.md` and the feature's contract under `docs/` before any code. Automation that makes a later manual fix harder is wrong.
- **Control4 is the source of truth.** Automations live in Control4 programming, not in the projector's menus. Control4 orchestrates power, the signal path and volume; nothing relies on HDMI CEC, and the projector's own automatic behaviours (power on with a signal, CEC, timers **[DEVICE RESEARCH]**) are reported and offered off, click-gated and reversible. The driver is for every configuration the projector allows, not only this house's: the house tests its own wiring, fakes and probes cover the rest.
- **Control4 AV guidelines** **[OWNER DECISION: keep this rule, the AV counterpart of the Hue project's lighting guidelines]**: the projector behaves in Control4 the way Control4's own AV devices do and follows Control4's published guidance for function and UI: the projector proxy's commands and notifications (`~/c4-tools/reference/docs-driverworks-proxyprotocol/source/includes/18_projector_proxy_commands/`, `17_projector_protocol_notifications/`), the proxy and protocol best practices (`116_proxy_and_protocol_best_practices/`) and Control4's dealer documentation. `docs/c4-av-guidelines.md` is the checklist with the driver's status; every feature contract has a "Control4 guidelines" section, and every brief tells its agent to read those sources. A departure is allowed only where the projector cannot do what Control4 expects, and is written down with its reason.
- **No internet reliance.** Local network only: no cloud endpoint, update check or internet lookup, not even as a fallback or behind a switch. Control4 keeps working with the internet down.
- **A changelog for every release.** `CHANGELOG.md` is the one list of every release (never dev builds), and its `## Unreleased` entry collects what the next release changes: a PR that changes what the driver does or what its documentation says adds a line there, written for owners and dealers, with the issue number. The Release workflow writes each release's title and notes from it, a release with nothing under `Unreleased` fails, and `tools/build.sh` renders the whole list at the bottom of the driver's Documentation tab. After a release, the desired-state PR runs `tools/changelog.py stamp` with its version, build and date (`docs/changelog-design.md`).
- **A new document: decide whether visitors need it.** Every time a Markdown document is added, decide whether a visitor to the project's GitHub page would find it useful, and if so link it from the top of `README.md` (the **Documents** line, or a badge when it is that prominent, as `CHANGELOG.md` is). A design contract, research note or review belongs in the index of `docs/` (`docs/README.md`), not on the front page. `python3 tools/check_links.py --unlinked` lists the documents the README does not reach, as input to that decision. Every link must work: the `links` check (in `tools/check.sh` and CI's tooling job) fails on any broken link in a tracked Markdown file or the Documentation tab, heading anchors included.
- Commit in small, working steps with clear messages. Never push directly to `main` (it is protected: pull requests only, the four CI checks of `.github/workflows/ci.yml` must pass, the branch must be current); use a branch and open a PR with `gh`.
- **Everything runs through GitHub** (the repository is public): find or create the issue first (`gh issue create`, labels from `.github/labels.json`, added to project board **[N]** "AWOL projector driver": `gh project item-add [N] --owner corytron --url <issue>`); branch from `main` with the issue number in the name; open the PR early with "Closes #N" in its body; close an issue a merged PR fixed with a one-line comment naming the PR and the build; releases are tags `vX.Y` (`docs/release-checklist.md`), and prereleases for testers tags `vX.Y-beta.N` that never move (`docs/prerelease-design.md`; betas may come before 1.0); decisions for me go into an issue labelled `question`; hardware findings go into the issue as comments. `docs/status.md` stays the summary and points at the issues. **GitHub Discussions is the archive of every report:** each sub-agent hand-back, each Windows Composer session round, each review or research document and each release is posted there as it arrives (`tools/gh-discussion.py`; releases in Announcements, reports in Show and tell or General, decisions in Ideas), with private data replaced by the placeholders. **Every X.Y release has its own codename**, kept by every build and beta of X.Y, in `.github/codenames.json`, which the release tooling reads and which refuses a release without one. How names are chosen is the owner's rule, kept in the coordinator's memory and out of every public text (release notes, README, docs, the changelog's introduction, the project board, Discussions); a new theme is the owner's choice. Before the first build of a new X.Y, pick the next name by that rule and tell me; don't wait for approval. **Every release's notes open with what its codename means:** the first sentence of the notes, for every release and prerelease, explains the name and, where it fits, ties it to what the release changes. The blurb for each X.Y lives in `.github/codename-notes.json`; write it with the name, before the release is cut (the Release workflow refuses a version without one). The meaning of a name is public; how names are picked stays private.
- **Code scanning after every merge:** every push to `main` is scanned again (CodeQL default setup for Python and Actions, and the Scorecard workflow). `.github/workflows/code-scanning-triage.yml` then waits for those scans and keeps one issue labelled `security`, "Code scanning: N open alert(s) on main" (`tools/code_scanning_issue.py`; it opens, updates and closes that issue itself and never dismisses anything). After every merge, read that issue or `gh api "repos/corytron/c4-awolvision-driver/code-scanning/alerts?state=open"`. Open an issue per real finding and fix it through a PR that closes it. Dismiss a false positive, or a Scorecard check that cannot apply to a one-maintainer project, with its reason (`gh api -X PATCH repos/corytron/c4-awolvision-driver/code-scanning/alerts/N -f state=dismissed -f dismissed_reason="false positive|won't fix|used in tests" -f dismissed_comment="…"`), and say so in the issue or PR that decided it. The workflow's token cannot read secret scanning alerts: check those with `gh api "repos/corytron/c4-awolvision-driver/secret-scanning/alerts?state=open"`. The triage issue is opened with `GITHUB_TOKEN`, which cannot add it to the project board: add it with `gh project item-add [N] --owner corytron --url <issue>`.
- **One branch and one PR per feature.** Create the branch from `main` when the feature's contract is written, before any agent starts, so every commit lands somewhere reviewable under the right title; open the PR with `gh` as soon as the first integrated commit is on it. When a branch has done its job, merge it rather than letting the next feature pile onto it.
- When something about the Control4 or projector APIs is uncertain, check the docs (paths below) and tell me what you verified versus what you're assuming. Do not invent DriverWorks API calls, and do not invent projector commands or answers: a command is verified by a primary source (the PJLink specification, AWOL's published control documents **[DEVICE RESEARCH: which exist]**) or by a read-only query of the projector, and the docs say which.
- **No long test waits:** nothing that needs more than about a minute of waiting on the house blocks a build or a release (a laser projector's warm-up and cool-down are the projector's, and a test is designed around them **[DEVICE RESEARCH: their lengths]**); questions that only time can answer are parked for the next major release.
- **No manual steps for me:** never hand me clicks or commands. Composer work goes to the Windows session; if a permission check blocks you, ask me for a rule or a bypass, not for my hands.
- Never commit secrets or private data: no LAN addresses, MAC addresses, the projector's serial number or PJLink password, room or project names, keys or certificates. Use the placeholders of `docs/scaffold-design.md`, section 2. My private notes live in `local/`, which git ignores; nothing in it is ever quoted into a tracked file.

## Working with agents

**Parallel by default.** For every piece of work, split it into parts that touch disjoint files and run them as background agents at the same time: module and its spec, VM-side tooling, changes to existing modules and their specs, docs and design notes. A single serial pass is only acceptable when the work truly cannot be split (one file, a handful of edits). Before starting any task, say in one line how it is being split and which agent owns which files; if it is not being split, say why.

- **Coordinator first.** Before spawning, write the contract the pieces share (an interface, a wire protocol, a file layout) into `docs/` so every agent builds against the same text. Then spawn them in one go, in the background.
- **One writer per file.** Each brief names the exact files the agent may create or edit and says that others are editing the rest of the checkout concurrently. No agent runs `git`; the coordinator integrates, runs `tools/check.sh` (every check CI runs) and `tools/build.sh`, and commits.
- **Briefs are self-contained.** Agents start cold: include the doc paths to read, the conventions (Lua 5.1, tabs, `.luacheckrc`, busted style, the fake C4 runtime in `tests/helpers/fake_c4.lua`), the hardware facts that matter, and what "done" looks like, including the verification commands to run.
- **Research agents are read-only** and write one new file under `docs/` (for example `docs/*-research.md` or `docs/edge-cases-*.md`), citing the SDK doc file for every API claim and the primary source for every projector claim.
- Typical split for a feature: VM-side tooling (Python) / driver-side Lua module plus its spec / changes to existing modules plus their specs / a design or research document. Integration into `driver.lua`, `driver.xml`, `tools/build.sh` and `CLAUDE.md` stays with the coordinator.
- Don't spawn for quick things (one file, a handful of edits); do it inline. Everything larger is split.
- Spawn every agent as **[OWNER DECISION: Opus 5.5 at effort `xhigh`, as in the Hue project, or Sonnet 5.5 at `high`, which the VM's PreToolUse hook `~/.claude/hooks/agent-model-guard.sh` requires today for every project outside `~/projects/c4-hue-driver`; the hook and this line must agree]**, whatever the task.
- While agents run, the coordinator does the integration pieces nobody else owns (`driver.lua`, `driver.xml`, `tools/build.sh`, `CLAUDE.md`) and verifies through the dev loop, rather than waiting idle.

## Environment

- This repo lives on an Ubuntu 26.04 VM on my home LAN. You run everything here: builds, lint, tests. All work for this project stays in `~/projects/c4-awolvision-driver/` (owner, 2026-12-02). The Hue and Modern Forms projects live beside it; read them as references, never change them from a session of this project, and never message their sessions: brief only the Windows Composer session.
- I drive you from a Mac via the Claude Desktop app (SSH session). I can't run commands on the Mac for you.
- Loading the driver onto the real controller happens in **Composer Pro on a separate Windows VM**. You can't run Composer yourself, but a Claude Code session in the Claude app **on that Windows VM** can: both sessions have Remote Control on, it shows up as a peer in `ListAgents`, and you brief it with `SendMessage` (`docs/composer-remote.md`). It reads Composer through Windows UI Automation from PowerShell (`tools/composer/Composer.psm1` and `Shots.ps1`, kept under `C:\c4-awol\`), clicks, drags and takes screenshots; reading and cancelling are always fine, anything hard to undo (deleting devices, Update Driver, Connections, programming, project load/save, restarts) is covered by my standing approval: say so in every brief, so the Windows session acts without asking me again on its side. A build that changes a driver's `<capabilities>` makes Composer ask "Restart Director?", and answering Yes does **not** load it: the owner must **reboot the controller from System Manager** (it runs elevated; the Windows session cannot operate it), so say so in the brief. Lua-only and connection-only changes take effect at once. To test Lua on the live controller, the **dev loop** (`docs/dev-loop.md`): install a `--dev` build, and the driver fetches its code from `tools/devserver.py` (port 8082), runs actions queued with `tools/devctl.py` and ships its log back; a release build ends it again. Always update the driver **in place** in Composer; deleting and re-adding it loses its state and every connection and programming line that names it.
- The controller runs OS 3.4.3 (Composer Pro 3.4.2) and is on this VM's LAN. The house runs release builds of the Hue and Modern Forms drivers; this project has none yet (`deploy/house.yaml`: `release: none`). The projector: **[DEVICE RESEARCH: model facts, firmware, network standby and Wake-on-LAN, the control protocol's class and authentication]**. The signal chain: **[DEVICE RESEARCH, details in `local/`: an AV receiver switches the sources and feeds the projector; the Hue Play HDMI Sync Box, which the Hue project's driver controls, sits on the receiver's other output]**.
- Local tools installed by `setup-vm.sh` (from the Hue project):
  - `lua5.1`, `luacheck` (lint), `busted` (unit tests)
  - `~/c4-tools/drivers-driverpackager/` — official Python packager for `.c4z` files (read its README for invocation)
  - `~/c4-tools/drivers-common-public/` — Snap One's helper Lua libraries, for reading only: **never vendor Snap One code into `src/`** (their license keeps derivative works theirs); the driver uses the C4 API and its own modules (`src/common/` is the owner's own Apache-2.0 code, shared with the Hue and Modern Forms projects), nothing else
  - `~/c4-tools/reference/` — DriverWorks API, Fundamentals, XML and proxy-protocol docs (the projector proxy is in `docs-driverworks-proxyprotocol`), for reading only

## Targets

- **Control4:** must work on OS 3.x and OS 4.x controllers, managed from Composer Pro 3.x-era builds and the newer date-versioned Composer Pro releases. The house runs OS 3.4.3. Stick to documented APIs and set an explicit minimum OS in `driver.xml` (**[DEVICE RESEARCH: the minimum and its justification; 3.3.0 stands in until then, as it did in the other two projects' scaffolds]**), checked at run time.
- **Lua:** the controller's Lua sandbox (Lua 5.1 semantics, LuaJIT). No Lua 5.2+ features, no C modules, no `require` of anything not packaged in the driver.
- **Projector:** **[DEVICE RESEARCH: the protocol and its version or class, the port, authentication, how power-on from standby works (Wake-on-LAN through `C4:SendWOL`, API `32_serial_network_device/_22-SendWOL.md`), what the projector reports on its own]**. Local network only.

## Scope (v1, **[OWNER DECISIONS after the research, in an issue labelled `question`]**)

- **[DEVICE RESEARCH / OWNER: add the projector by address or by discovery; pin its identity; follow an address change or not]**
- **[Power on and off, with the warm-up and cool-down states shown and commands during them handled]**
- **[Inputs, and which belong to the receiver rather than the projector]**
- **[Picture settings worth a Control4 command, if any]**
- **[Live state: what the projector pushes, what is polled and how often; every command confirmed by the projector's own answer]**
- **[Programming events, conditions and variables; status properties in Composer]**
- **[Offline, address change, password change, firmware update]**
- Replacing AWOL's own driver is a manual step the manual describes; `<replaces>` is forbidden **[OWNER: confirm, as decided for the Modern Forms cutover]**.

Later, not v1: **[PLACEHOLDER]**.

## Things to investigate before designing (report findings to me)

1. **[DEVICE RESEARCH: which network control the LTV-3500 Pro offers (PJLink class, any AWOL protocol), and what is verified against the projector itself]**
2. **[Which DriverWorks networking API holds the connection (a static `<connection>` or `C4:CreateNetworkConnection`), and how the driver keeps one command in flight and confirms each]**
3. **[Power-on from network standby: Wake-on-LAN, the projector's network-standby setting, timings]**
4. **[The projector proxy or the TV proxy: which fits, what each command and notification means for this projector]**
5. **[Minimum OS version and anything that behaves differently on OS 4.x]**
6. **[Why AWOL's own driver misses commands: timing, connection handling, authentication; what that teaches]**

## Repository layout

```
src/            awol_projector/ (driver.lua, driver.xml, projector/, www/), common/ (the owner's shared modules)
tests/          busted specs (tests/spec), the fake C4 runtime (tests/helpers), invented projector fixtures (tests/fixtures)
tools/          check.sh, build.sh, deploy.py, the dev loop, release and GitHub tooling; tools/tests for their specs; tools/composer for the Windows session
deploy/         house.yaml, the desired state of the house
build/          generated .c4z (gitignored)
docs/           contracts, research, edge cases, status, the Composer checklist
local/          the owner's private notes (gitignored, never quoted)
```

## Commands

- Checks: `tools/setup-checks.sh` once (installs the lint tools into `~/.local/bin`, no sudo), then `tools/check.sh` before every commit: the same checks CI runs as its four required jobs (`--strict` in CI; `--only <name>...` for a subset). Lint alone: `luacheck src tests tools`; tests alone: `busted tests`; Lua 5.1's local and upvalue limits alone: `python3 tools/lua_limits.py`; links alone: `python3 tools/check_links.py`.
- **Parallel tooling:** the local tools use every core of the VM. `tools/check.sh` runs its checks at the same time and still reports them in the fixed order; `tools/parallel.py luacheck|busted|unittest` splits luacheck into shards of files and busted and the Python tests into one process a file, with the output of one serial run; `tools/build.sh` builds the drivers at once (identical packages). `JOBS=N` caps the processes each tool runs at once (default `nproc`); `JOBS=1` runs everything serially, for debugging. Whenever a new tool or toolchain is designed, look for the ways to parallelize it from the start. Left serial on purpose: the tests of one spec file, and anything that talks to the projector or GitHub (the probes, `deploy.py`, `labels_sync.py`).
- Build: `tools/build.sh` → `build/awol_projector.c4z` (one per `src/*/driver.xml`; `<version>` = git commit count) and `build/manifest.json`. `tools/build.sh --dev` adds the dev loop and the Lua command window; never install a dev build as the production driver.
- Dev loop (only while a `--dev` build is installed): `tools/devserver.py` (background, once, port 8082), `tools/devctl.py status|run|set|reload|wait|log|pin|unpin`; details in `docs/dev-loop.md`. While agents edit `src/`, keep the loop **pinned** and re-pin only states that pass lint and tests. Every bundle and command list is signed with the VM's dev key (`~/.config/c4-awolvision-driver/devkey`, created on first use): never print it, commit it or put it in a report, and never hand a `--dev` package to anyone, because it carries the key.
- Probes: **[`tools/pj_probe.py read|check|fixture` for the projector itself: reads are free; write checks run only after the owner has been told what the projector will do and for how long, and every check restores the state it found]**.
- **Current state: `docs/status.md`** (what runs on the house, what is built, what is open; update it when that changes). Index of the docs: `docs/README.md`. Design notes: `docs/design.md`; the port's contract: `docs/scaffold-design.md`; Composer checklist: `docs/composer-checklist.md`; feature contracts: `docs/*-design.md`; research: `docs/*-research.md`, `docs/edge-cases-*.md`; Composer automation: `docs/composer-remote.md`, `tools/composer/Composer.psm1`.
- Deploy (GitOps; the contract is `docs/cicd-gitops-design.md`): the house runs a GitHub release, never a VM build. Cut the release from the Actions page (Release ▸ Run workflow ▸ version `X.Y` or `X.Y-beta.N`) or push the tag; the workflow lints, tests, builds from `main` only and attaches the `.c4z`, `SHA256SUMS.txt`, `manifest.json` and the provenance attestations. Then a PR sets `deploy/house.yaml` (the desired state; `release: none` until the first install) to that build; on merge the drift workflow opens one issue labelled `deploy`. `python3 tools/deploy.py start` downloads and verifies the assets (the tag's commit on `main`, every package's provenance against that commit), creates the GitHub Deployment on the environment `house` (the observed state) and writes `build/release/<tag>/BRIEF.md`; send that brief to the Windows session: it fetches the files from the GitHub release URLs into `C:\c4-awol\drivers\<tag>\`, checks the hashes, installs them through Driver ▸ "Add or Update Driver or Agent…" (updates every existing device in place; never delete and re-add) and reads back every device's `Driver Version` and `Debug Mode` **[and the projector rows `deploy/house.yaml` pins]**. `python3 tools/deploy.py done --devices N` records success and closes the issue; `failed --note` records what went wrong. A `<capabilities>` change still needs the owner to reboot the controller from System Manager (`start --note` carries that into the brief). `deploy.py status` says whether desired and observed agree. An install that bypassed the tool (a `--dev` build for the dev loop or a feature-branch hardware test) is served with `python3 -I tools/serve_install.py <packages>` (only those files, from a random temporary path, port 8093; it prints the URLs and hashes for the brief and stops after the download; never serve `build/release/` whole) and recorded afterwards with `deploy.py record --no-manifest` (or `--build N-dev`; before the first release, with `--commit SHA` and no tag), which records a development build, so the drift issue shows the house is off its desired state until a release is installed again; a release install ends the dev loop. A dev build's Driver Version reads `<build>-dev`.

## References

- Control4: `~/c4-tools/reference/` (above); the projector proxy: `docs-driverworks-proxyprotocol/source/includes/17_projector_protocol_notifications/` and `18_projector_proxy_commands/`; Wake-on-LAN: `docs-driverworks-api/source/includes/32_serial_network_device/_22-SendWOL.md`.
- The projector: **[DEVICE RESEARCH: the PJLink specification (JBMIA's public document) and whatever AWOL publishes; cite, never copy]**. AWOL's own Control4 driver package (kept outside every repository, `~/AWOL.c4z`) is someone else's code: read it only for behaviour, never copy from it, never commit it.
- The Hue project's `docs/composer-remote.md` ("Learned", 2026-10-27), `docs/documentation-plan.md`, `docs/screenshots-plan.md`, `docs/icons-research.md` and `docs/edge-cases-control4.md` hold what was measured about Composer automation, the Documentation tab, house-free screenshots, icons and Director's behaviour on this house; the Modern Forms project's `docs/migration-design.md` is the precedent for replacing a stock driver.

## Licensing

The DriverWorks documentation and libraries are Snap One property and carry restrictive terms, and the repository is public: never copy passages of the Snap One docs, of the PJLink specification or of AWOL's materials into it, never vendor Snap One code or AWOL's driver, keep every LAN address, MAC, serial number, PJLink password, key and room or project name out of it (placeholders only, `docs/scaffold-design.md` section 2: 10.0.2.160 projector, 10.0.2.10 controller, 192.0.2.7 VM, 192.0.2.8 Windows VM, 00:00:5e:00:53:01 MAC, TEST-PASSWORD-NOT-REAL), and keep the trademark and non-affiliation lines of NOTICE and the manual. Releases are GitHub releases with the `.c4z` attached (`docs/release-checklist.md`).
~~~

## 5. Setup sequence

Owner decisions first (**D**), then the steps in order. Commands run from
`~/projects/c4-awolvision-driver` unless named otherwise. Each `gh` write
below is covered by the standing approval, but auto mode's classifier has
refused some of the same kind before (branch protection, settings files): if
one is refused, ask the owner for an allow rule or a bypass and do not
reword it.

### 5.1 Owner decisions

| | Decision | State on 2026-12-02 |
| --- | --- | --- |
| D1 | Public or private | answered in `local/owner-notes.md`; this plan assumes public (both other projects are) |
| D2 | Licence | ASSUMED Apache-2.0, as both projects; confirm |
| D3 | Codename theme | answered in `local/owner-notes.md`; the 1.0 name is picked by the owner's rule before the first build, written to the coordinator's memory, never to the repository |
| D4 | Repository slug, local path, package name | proposals in section 0 |
| D5 | Agent model and effort for this project | open (R2) |
| D6 | Project board title and visibility | proposal "AWOL projector driver"; Hue's is public, MF's private |
| D7 | Delete GitHub's default labels that `labels.json` lacks | proposal yes, as MF's repository shows |
| D8 | Where the private notes live (R1) | proposal: keep `local/`, gitignored, with a path allowlist and a guard |
| D9 | Allow rules in `.claude/settings.local.json` | the owner writes them (the classifier refuses self-modification) |
| D10 | Keep the AV-guidelines rule (section 4) | open |

### 5.2 Local repository and first commit

1. Before any `git add`: write `.gitignore` with `local/` (plus `build/`,
   `*.c4z`, `luacov.*.out`, `.DS_Store`, `__pycache__/`, `**/devkey.lua`).
2. `git init -b main`
3. `cp ~/projects/c4-hue-driver/LICENSE .` and a README stub (title, one
   paragraph, "not ready for use", no links yet).
4. `git add .gitignore LICENSE README.md` (explicit paths, never `-A`:
   `docs/research/` waits for its own PR) and
   `git commit -m "Initial commit: Apache License 2.0 and a README stub"`
   (with the attribution trailer).

### 5.3 The repository on GitHub

5. Create and push:
   `gh repo create corytron/c4-awolvision-driver --public --source . --remote origin --push --description "Control4 DriverWorks driver for the AWOL Vision LTV-3500 Pro laser projector over the local network: power, inputs and live state, every command confirmed. Not affiliated with AWOL Vision or Snap One."`
   (description ASSUMED until the scope is decided).
6. Repository settings as both projects have them (read 2026-12-02: merge
   commits and squash on, rebase off, auto-merge on, update branch on,
   delete branch on merge, wiki off, Discussions on):
   `gh repo edit corytron/c4-awolvision-driver --enable-issues --enable-projects --enable-discussions --enable-wiki=false --enable-merge-commit --enable-squash-merge --enable-rebase-merge=false --enable-auto-merge --allow-update-branch --delete-branch-on-merge --add-topic control4,driverworks,composer-pro,home-automation,lua,smart-home,projector,pjlink,awol-vision,home-theater`
   (flag names ASSUMED from gh 2.103; check `gh repo edit --help`).
   Discussions bring GitHub's default categories (Announcements, General,
   Ideas, Polls, Q&A, Show and tell), which is what both projects use.
7. Actions token read-only, no PR approvals:
   `gh api -X PUT repos/corytron/c4-awolvision-driver/actions/permissions/workflow -f default_workflow_permissions=read -F can_approve_pull_request_reviews=false`
8. Security features (all on in both projects):
   `gh api -X PUT repos/corytron/c4-awolvision-driver/vulnerability-alerts`,
   `gh api -X PUT repos/corytron/c4-awolvision-driver/automated-security-fixes`,
   `gh api -X PUT repos/corytron/c4-awolvision-driver/private-vulnerability-reporting`,
   and secret scanning with push protection:
   `gh api -X PATCH repos/corytron/c4-awolvision-driver --input <file>` with
   `{"security_and_analysis": {"secret_scanning": {"status": "enabled"}, "secret_scanning_push_protection": {"status": "enabled"}}}`
   (public repositories may have both on already; the call is idempotent).
9. The environment: `gh api -X PUT repos/corytron/c4-awolvision-driver/environments/house`
   (no protection rules, no branch policy, as both projects).
10. The tag ruleset, as both projects (deletion of `v*` blocked, repository
    admins may bypass): `gh api -X POST repos/corytron/c4-awolvision-driver/rulesets --input <file>` with
    `{"name": "Protect release tags", "target": "tag", "enforcement": "active", "conditions": {"ref_name": {"include": ["refs/tags/v*"], "exclude": []}}, "rules": [{"type": "deletion"}], "bypass_actors": [{"actor_id": 5, "actor_type": "RepositoryRole", "bypass_mode": "always"}]}`
11. The board: `gh project create --owner corytron --title "AWOL projector driver" --format json`
    (read its number N from the answer), then
    `gh project link N --owner corytron --repo corytron/c4-awolvision-driver`
    and, if D6 says so, `gh project edit N --owner corytron --visibility PUBLIC`.
    Its Status field comes with Todo, In Progress and Done, as both boards
    have.

### 5.4 The scaffold branch and its first green run

12. `git switch -c feature/scaffold-1` and write the scaffold from
    section 1: every **copy**, **adapt**, **MF** and **merge** row,
    `docs/scaffold-design.md` (sections 1 to 3 of this note, with the
    upstream commits), `CLAUDE.md` (section 4 with D1 to D10 filled in),
    and a skeleton driver: `src/awol_projector/driver.xml` (documented
    elements only, the minimum OS stand-in with a comment saying so,
    `Driver Version` and `Debug Mode` properties, no proxy until the
    research picks one), `driver.lua` wired through `common/dispatch` and
    `common/log`, `www/documentation.html` saying the driver is not ready,
    with exactly one `<!-- CHANGELOG -->` line, and the specs of section 1.7.
13. Labels before the first issue (the file exists only in the working
    tree): `python3 tools/labels_sync.py --repo corytron/c4-awolvision-driver`,
    then, if D7, `gh label delete duplicate --repo corytron/c4-awolvision-driver --yes`
    and the same for `help wanted` and `invalid`.
14. The first two issues, each added to the board:
    `gh issue create --repo corytron/c4-awolvision-driver --title "Scaffold the project with the Hue driver's process and tooling" --label documentation,release,ci --body-file <file>`
    and a second, "v1 research: the projector's network control, the
    projector proxy, minimum OS, lifecycle edge cases", labels
    `documentation,question,composer,projector-api`;
    `gh project item-add N --owner corytron --url <issue url>` for each.
    The scaffold becomes #1 only if nothing else is created first (MF's was;
    ASSUMED).
15. On the VM: `tools/setup-checks.sh`, then
    `tools/check.sh --strict --only lua-lint lua-test lua-limits shell python-lint python-test xml workflows secrets house changelog links doc-tabs`
    (everything but `powershell`, which needs `pwsh`; CI runs it), then
    `tools/build.sh`, `unzip -l build/awol_projector.c4z` (LICENSE and
    NOTICE inside), and `tools/build.sh --dev` followed by `tools/build.sh`
    again so no dev package stays in `build/`. The `secrets` check needs R1
    settled first.
16. Commit with explicit paths, push, and open the PR early:
    `git push -u origin feature/scaffold-1`, then
    `gh pr create --repo corytron/c4-awolvision-driver --title "Scaffold the project with the Hue driver's process and tooling" --body-file <file>`
    (the body says `Closes #1` and ends with the attribution line).
17. As soon as the PR's run has reported the four check names, protect
    `main` so the scaffold itself merges under the rule:
    `gh api -X PUT repos/corytron/c4-awolvision-driver/branches/main/protection --input <file>` with
    `{"required_status_checks": {"strict": true, "checks": [{"context": "Lint and test (Lua 5.1)", "app_id": 15368}, {"context": "Build the .c4z packages", "app_id": 15368}, {"context": "Tooling checks (shell, Python, XML, workflows)", "app_id": 15368}, {"context": "Secrets and private data", "app_id": 15368}]}, "enforce_admins": true, "required_pull_request_reviews": {"required_approving_review_count": 0, "dismiss_stale_reviews": false, "require_code_owner_reviews": false, "require_last_push_approval": false}, "restrictions": null, "required_conversation_resolution": true, "allow_force_pushes": false, "allow_deletions": false, "required_linear_history": false, "lock_branch": false, "allow_fork_syncing": false}`
    (the values both projects return today; `app_id` 15368 is GitHub
    Actions). MF protected `main` only after its scaffold merged.
18. `gh pr checks --watch`, then `gh pr merge --merge` once all four are
    green; close #1 with a one-line comment naming the PR and the build.

### 5.5 After the first merge

19. CodeQL default setup (it needs the Python files on `main`):
    `gh api -X PATCH repos/corytron/c4-awolvision-driver/code-scanning/default-setup -f state=configured -f query_suite=default -f "languages[]=python" -f "languages[]=actions"`
20. The first triage. MF's first merge raised, all predictable:
    CodeQL `py/bad-tag-filter` in `tools/check_links.py` (a false positive:
    CommonMark's HTML-comment end condition, not a filter) and the Scorecard
    checks Branch-Protection (tier 2 needs an approving review a sole
    maintainer cannot give), Fuzzing (no supported fuzzer for Lua 5.1 on a
    controller), Maintained (any repository younger than 90 days), Code-Review
    (one maintainer) and CII-Best-Practices (an owner's self-assessment);
    SAST cleared itself once CodeQL ran. Read
    `gh api "repos/corytron/c4-awolvision-driver/code-scanning/alerts?state=open"`,
    dismiss each with its reason (MF's comments, alerts 1 to 7 of that
    repository, are the wording to reuse), say so in the triage issue, add
    that issue to the board, and check
    `gh api "repos/corytron/c4-awolvision-driver/secret-scanning/alerts?state=open"`.
21. The first Discussions post:
    `python3 tools/gh-discussion.py --category "Show and tell" --title "<date> — Project scaffold carried over from the Hue driver" --body-file <report>`
    (MF's Discussion 7 is the model).
22. The owner's pieces: `.claude/settings.local.json` (D9; Hue's 26 rules
    with the new path, slug and port, and an `autoMode` paragraph naming
    this repository and the standing approval), and the hook (D5).
23. `docs/status.md` updated: what was read on GitHub that day, main
    protected and scanned (MF's commit bd4f944 is the model). Then the
    research PR (#2) brings `docs/research/` in, after the `secrets` and
    `links` checks pass on it.

What "done" looks like: the four checks green on `main`, branch protection
and the tag ruleset read back with `gh api`, CodeQL configured, every
day-one alert dismissed or fixed, the board holding #1, #2 and the triage
issue, one Discussion, `deploy.py status` reporting `release: none` with no
deployment and no drift issue.

## 6. Risks and open questions

- **R1. The private notes fail the secrets check.** `local/owner-notes.md`
  holds LAN addresses. `gitleaks dir` does not read `.gitignore`: run over
  the new project with Hue's rules on 2026-12-02 it reported six findings
  (`lan-address` and `house-subnet`, all in that file). Options: (a) keep
  `local/` gitignored, allowlist `^local/` in `.gitleaks.toml`, and add a
  guard to the `secrets` check that fails when `git ls-files local` lists
  anything (otherwise the allowlist would also hide a committed note from
  the history scan); (b) move the notes out of the checkout, which the
  owner's "everything stays in this directory" rule argues against.
  Proposal (a). Every research note in `docs/research/` must also pass the
  new rules before it is committed.
- **R2. The agent-model hook.** `~/.claude/hooks/agent-model-guard.sh`
  allows Opus 5.5 at `xhigh` only when the session's directory is under
  `~/projects/c4-hue-driver`; anywhere else it requires Sonnet 5.5 at
  `high`. A coordinator session in the new directory that follows a copied
  "Opus at xhigh" rule has every spawn refused. MF's `CLAUDE.md` already
  says the opposite of what the hook enforces there. The owner decides the
  rule and changes the hook (the classifier refuses edits of Claude's own
  settings).
- **R3. The two tool lines diverge further.** A third copy makes three
  places to fix each tool. Recording the upstream commits (section 3.2,
  item 5) keeps it manageable; a shared tooling repository or package is
  an open question for the owner, not part of this port.
- **R4. Hue's tools refuse a new project's state** (`release: none`, betas
  before 1.0); taking Hue's `deploy.py` or `changelog.py` without MF's
  changes fails the `house` check at once and the first prerelease later.
- **R5. Order on GitHub.** Branch protection names checks that must have
  reported once; CodeQL default setup needs code on `main`; the triage
  issue and the drift issue cannot be put on a user board by
  `GITHUB_TOKEN`; the repository guards in two workflows make them do
  nothing under a wrong slug.
- **R6. Public from the first push.** Anything committed is published:
  history rewrites were needed twice in the Hue project. The MAC address,
  serial number and PJLink password are new kinds of private data with no
  rule yet; their rules and placeholders must exist before the first device
  fact is written down.
- **R7. Port collisions** with the Hue and MF servers (8080 to 8092) if the
  defaults are copied; section 2.1 proposes 8082, 8093, 8094 and 8095.
- **R8. The fake runtime and new APIs.** Neither fake has `C4:SendWOL` or a
  static TCP `<connection>`; specs written before those fakes exist test
  nothing. Whatever networking API the device research picks gets its fake,
  with the SDK file cited, in the first driver PR.
- **R9. End-to-end over TCP.** Hue's e2e drives HTTPS through `curl` from
  Lua (`tests/helpers/real_url.lua`); the pinned rocks have no socket
  library. A projector e2e against a Python fake needs another bridge
  (`curl telnet://`, `nc`, or a Python relay the Lua side talks to through
  a pipe); open, ASSUMED solvable without a new rock.
- **R10. Composer search.** AWOL's own driver and this one both show up in
  the Items pane; the driver's name, manufacturer and model text must make
  the new one unmistakable, and the cutover from the stock driver needs its
  own contract (MF's `docs/migration-design.md`).
- **R11. No TLS, a password in clear protocol.** Hue's TLS self-check,
  certificate bundle and pinning checks do not carry over; `SECURITY.md`'s
  trust boundaries are new work, and the release checklist's
  after-OS-upgrade section needs a projector counterpart.
- **R12. `setup-vm.sh` is stale.** A rebuilt VM would lack the proxy
  protocol docs (projector sections included) and the check tools; it lives
  outside every repository, so nothing checks it.
- **R13. Trademark owners.** The NOTICE lines for AWOL Vision and PJLink
  name owners this note did not verify.
- **Open:** whether the project needs a fake projector on the VM from v1
  (Hue built its fake sync box late, MF never had one; the owner's rule that
  the drivers support every configuration argues for one); which Hue
  reference documents to cite rather than copy; whether board 1's stale
  public description should be refreshed in the Hue project (not this
  project's to change).

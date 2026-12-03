# Scaffold contract (#1)

Status: contract, 2026-12-02, issue #1, branch `feature/scaffold-1`. The
shared text every agent of the scaffold builds against, and the record of
where each ported file came from. Its draft is the port plan of the same day
in the research folder (`docs/research/07-devops-port-plan.md`, sections 1
to 3), which joins the repository with the rest of the research.

The project copies the process of the author's Hue driver
([corytron/c4-hue-driver](https://github.com/corytron/c4-hue-driver),
checked out read-only at `~/projects/c4-hue-driver`, read at commit
`215821c`), adapted the way the Modern Forms driver
([corytron/c4-modernforms-driver](https://github.com/corytron/c4-modernforms-driver),
at `~/projects/c4-modernforms-driver`, read at commit `b73ec58`) adapted it
first, to one driver for the AWOL Vision LTV-3500 Pro projector. Below, "Hue"
and "MF" name those two repositories at those two commits.

**Adapt, never copy blindly.** Every Hue- or MF-specific name, feature,
number and history line goes; every rule, check and safeguard stays unless
this contract says otherwise. The two projects improved the same tools
separately after MF was ported, and neither is a superset of the other: the
port takes the union (section 3). The upstream commit of every file is
recorded here so that a later fix in either project can be carried over on
purpose.

## 1. Where each file comes from

**From**: `Hue` or `MF` is that project's file with the changes named;
`Hue + MF` is one file built from both, the first named being the base;
`new` has no upstream. "Unchanged" files differ from their source in
nothing.

### 1.1 Top level

| Path | From | What changed |
| --- | --- | --- |
| `LICENSE` | Hue | unchanged (Apache-2.0) |
| `NOTICE` | Hue | this project's name; the AWOL Vision and PJLink trademark lines with the registered owners that could be verified, the Control4, Composer and DriverWorks line, and the non-affiliation sentence; Hue's certificate and trademark paragraphs dropped |
| `README.md` | Hue | Hue's skeleton and order, every slug and package name new; until v1 it says the driver is not ready |
| `CHANGELOG.md` | Hue | an introduction that says what is listed and how versions and builds relate, then `## Unreleased` only |
| `CLAUDE.md` | Hue + MF | the working rules (the coordinator's) |
| `CONTRIBUTING.md` | Hue | what never goes in: Snap One's documents and code, AWOL's materials and driver, the PJLink specification's text, private data (section 2.2); the checks without `e2e` |
| `SECURITY.md` | Hue | rewritten trust boundaries for a plain-TCP control protocol on the LAN: no TLS, no certificate, a PJLink password if one is set, Wake-on-LAN broadcasts; the dev key |
| `CODE_OF_CONDUCT.md` | Hue | the topic and the private-data words |
| `.busted` | Hue | `lpath` for `src/awol_projector/` |
| `.luacheckrc` | Hue | one driver file and the DriverWorks entry points it defines |
| `ruff.toml` | Hue | unchanged |
| `.gitignore` | Hue + MF | Hue's lines, MF's `**/devkey.lua`, and `local/` |
| `.gitleaks.toml` | MF | section 2.3 |
| `deploy/house.yaml` | MF | `release: none` (section 6) |

### 1.2 `.github/`

| Path | From | What changed |
| --- | --- | --- |
| `CODEOWNERS`, `actionlint.yaml`, `dependabot.yml`, `release.yml` | Hue | unchanged |
| `labels.json` | Hue | `hue-api` becomes `projector-api`; `hardware` reworded (section 7) |
| `codenames.json`, `codename-notes.json` | Hue | `{}` until 1.0 is named (Hue's file names; MF calls the second one differently) |
| `release-notes.md` | Hue | slug and device words |
| `prerelease-notes.md` | MF + Hue | MF's `<!-- if stable -->` and `<!-- if no stable -->` blocks, so a 1.0 beta can ship before 1.0; Hue's `{codename_note}`; before 1.0 the way back is AWOL's own driver |
| `PULL_REQUEST_TEMPLATE.md` | Hue | the manual is `src/awol_projector/www/documentation.html` |
| `ISSUE_TEMPLATE/*.yml` | Hue | slug; the projector's model and firmware, how it is wired, the status texts; placeholders |
| `workflows/ci.yml` | Hue | the test job without `e2e`; artifact `awol-drivers-build-<run>` |
| `workflows/release.yml` | Hue + MF | Hue's four jobs, the first of which also refuses a version without its codename and blurb (the build job's notes step refuses one with nothing under `## Unreleased`); MF's byte comparison of every packaged file with the commit in the publish job; `C4_AWOL_RELEASE_TAG`; the `awol-drivers-*` names (section 2.1) |
| `workflows/drift.yml`, `labels.yml`, `scorecard.yml` | Hue | unchanged |
| `workflows/code-scanning-triage.yml`, `dependabot-auto-merge.yml` | Hue | the repository guard names `corytron/c4-awolvision-driver` (a wrong one disables the workflow without an error) |

### 1.3 `tools/`

| Path | From | What changed |
| --- | --- | --- |
| `check.sh` | Hue | without `e2e` (section 4); the `local/` guard in `secrets` |
| `setup-checks.sh`, `requirements-checks.txt`, `parallel.py`, `lua_limits.py`, `check_doc_tabs.py`, `code_scanning_issue.py`, `labels_sync.py` | Hue | unchanged |
| `check_links.py` | Hue | `REPOSITORY` and its docstring |
| `changelog.py` | Hue + MF | Hue's codename file names; the manual's introduction names this driver; MF's conditional blocks and its notes for a prerelease before any release |
| `build.sh` | Hue + MF | Hue's base (one package per `src/*/driver.xml`, tracked files only, `common/build_version.lua` and `common/build_kind.lua`, the staged Documentation tab re-checked, parallel builds); MF's refusal of symbolic links and its comparison of every package with its stage; this project's dev key, release-tag variable and development-only files |
| `deploy.py` | MF + Hue | MF's base (`release: none`, Debug Mode read from `driver.xml`, the generic private-data filter); Hue's `record --build N-dev`, `payload.dev` counted as drift, the tag's commit on `main` and provenance tied to it, the brief pointing at `serve_install.py`; `C:\c4-awol\` |
| `devserver.py`, `devctl.py` | MF + Hue | MF's base (one tree per `src/<driver>/`, no TLS listener); Hue's random admin token per start, in `build/dev/server.json`; port 8082, this project's key and HMAC domain |
| `serve_install.py` | Hue | port 8093, its names and the brief's Windows folder |
| `collect.py` | Hue | port 8094 |
| `gh-discussion.py` | MF | the private-data patterns with section 2.2's placeholders |
| `composer/Composer.psm1` | MF | `Get-ComposerProjectorStatus` and `Format-ProjectorStatus`; `C:\c4-awol\`; uploads to port 8094 |
| `composer/Shots.ps1` | Hue | `C:\c4-awol\shots`; the neutral texts |
| `tests/test_*.py` | Hue, MF | follow their tools: Hue's copied as they are, the merged tools' tests merged (MF's cases for `release: none` and a prerelease before any release, Hue's for the admin token and `N-dev`), the slug and ports adapted, MF's `test_build.py` |

### 1.4 `src/` and `tests/`

| Path | From | What changed |
| --- | --- | --- |
| `src/common/log.lua`, `src/common/num.lua` | Hue | unchanged |
| `src/common/dispatch.lua` | MF | actions only as `LUA_ACTION`, one handler table per proxy binding |
| `src/common/devloop.lua` | MF | the HMAC domain `c4-awol-devloop/1`, nothing else; Hue's later timer guard and `devloop.keep` are not ported yet |
| `src/awol_projector/` | new | the skeleton driver (section 8), with MF's dev-loop hook and Hue's later hardening |
| `tests/helpers/fake_c4.lua` | MF | module prefixes `common.` and `projector.`; a fake is added when the driver first uses an API (`C4:SendWOL`, a static network connection), with the SDK file cited |
| `tests/spec/drivers_spec.lua`, `fake_harness_spec.lua`, `devloop_spec.lua`, `dispatch_spec.lua`, `log_spec.lua` | MF | follow their modules; the harness spec tests the fake's proxy bookkeeping with a two-proxy driver file of its own, since this driver has no proxy devices |
| `tests/spec/num_spec.lua` | Hue | unchanged |
| `tests/spec/awol_projector_driver_spec.lua` | new | the skeleton's load, start, stop and Driver Version |

### 1.5 `docs/`

| Path | From | What changed |
| --- | --- | --- |
| `README.md` | Hue + MF | Hue's labels and sections, MF's "Process and tooling" group |
| `status.md` | new | MF's scaffold-day shape |
| `design.md` | new | the method and empty headings |
| `scaffold-design.md` | new | this contract (MF's precedent) |
| `cicd-gitops-design.md` | Hue + MF | Hue's contract in the present tense, MF's `release: none` |
| `changelog-design.md` | Hue + MF | Hue's, with MF's prereleases before the first release |
| `prerelease-design.md` | MF | 1.0 betas before 1.0; Hue's codename blurb |
| `release-checklist.md` | Hue | the generic sections; the projector's sections are stubs, and an after-firmware-update check takes the place of Hue's certificate check |
| `dev-loop.md` | MF + Hue | MF's generic loop; Hue's admin token, install server and `<N>-dev` |
| `composer-remote.md` | MF | the rules unchanged; paths and ports new |
| `composer-checklist.md` | Hue | "Before you start", generalised; the projector's sections later |
| `research/` | new | the device research, in its own pull request after this one |

### 1.6 Outside the repository

| What | Notes |
| --- | --- |
| `~/setup-vm.sh` | unchanged, not ported: it installs Lua 5.1, luacheck, busted and the reference docs; the proxy-protocol docs (the `tv` and `projector` proxies) are already on this VM |
| `~/c4-tools/` | shared with the other two projects; the packager is pinned at the same commit |
| `~/.config/c4-awolvision-driver/` | new: the dev key, and later a fake projector's state |
| `.claude/settings.local.json` in this checkout | the owner's own |
| `C:\c4-awol\` on the Windows VM | new: `Composer.psm1` and `Shots.ps1`, copied there by a one-time brief |

## 2. Names, numbers and placeholders

### 2.1 Names and numbers

| What | Value |
| --- | --- |
| GitHub repository | `corytron/c4-awolvision-driver`, public, Apache-2.0; every link to it uses `https://github.com/corytron/c4-awolvision-driver` |
| Local checkout | `~/projects/c4-awolvision-driver` |
| Project board | user project 4, "AWOL projector driver", public (`gh project item-add 4 --owner corytron --url <issue>`) |
| Scaffold issue, branch | #1, `feature/scaffold-1`; the v1 research is #2 |
| Driver directory, package | `src/awol_projector/` → `build/awol_projector.c4z` |
| Lua modules of the driver | `src/awol_projector/projector/` (`require "projector.<name>"`) |
| Shared Lua modules | `src/common/`, staged into the package as `common/` |
| Driver name in Composer | "AWOL Vision LTV-3500 Pro (community)", creator `c4-awolvision-driver`, model "LTV-3500 Pro (community driver, local network)": "(community)" and the creator keep it from being mistaken for AWOL's own driver in Composer's driver search |
| Codenames | one per X.Y, kept by every build and beta of it, in `.github/codenames.json`; its public blurb in `.github/codename-notes.json`; both `{}` until 1.0 is named, and the release tooling refuses a version whose X.Y has neither |
| Dev key | `~/.config/c4-awolvision-driver/devkey`; environment override `C4_AWOL_DEVKEY_FILE` |
| Dev-loop HMAC domain | `c4-awol-devloop/1` |
| Release-tag variable | `C4_AWOL_RELEASE_TAG` (the Release workflow names its tag to `tools/build.sh`) |
| Workflow artifacts | `awol-drivers-build-<run>` (CI), `awol-drivers-<tag>-build` and `awol-drivers-<tag>` (Release); the in-toto file `awol-drivers.intoto.jsonl` |
| Dev server (`tools/devserver.py`) | port 8082 |
| Install server (`tools/serve_install.py`) | port 8093 |
| Screenshot receiver (`tools/collect.py`) | port 8094 |
| A fake projector, if v1 builds one | 4352 on the VM for live tests, ports the system picks on loopback in tests, control 8095 |
| Windows folder | `C:\c4-awol\` (the module, `shots\`, `drivers\<tag>\`) |
| GitHub environment | `house` (exists; the same house as the other two projects, separate repositories) |
| Drift issue title | `Deploy vX.Y (build N) to the house` or `Deploy vX.Y-beta.N (build N) to the house` |
| API label | `projector-api` |

The ports differ from the other two projects' (Hue: 8080, 8090; MF: 8081,
8091, 8092), so all three projects' servers can run at once.

### 2.2 Placeholders (the repository is public)

Never a real LAN address, MAC address, serial number, PJLink password,
room or project name, key or certificate. Use only:

| What | Placeholder |
| --- | --- |
| Projector address | `10.0.2.160` (a moved or second projector `10.0.2.161`, `10.0.2.162`) |
| Controller | `10.0.2.10` |
| AV receiver, where a document needs one | `10.0.2.170` |
| The placeholder network's broadcast address (a directed Wake-on-LAN packet) | `10.0.2.255` |
| Development VM, Windows VM | `192.0.2.7`, `192.0.2.8` |
| Projector MAC (Wake-on-LAN needs it, so it is configuration, and private) | `00:00:5e:00:53:01`, a second `00:00:5e:00:53:02` (RFC 7042's documentation range; without separators `00005e005301`) |
| PJLink password | `TEST-PASSWORD-NOT-REAL` |
| Serial number | all zeros, as many as the example needs (`000000000000`) |
| Projector name | "Example Projector" |
| Rooms, project | "Example Room", "Second Room", "Example Project" |

Any other example address comes from the RFC 5737 ranges (`192.0.2.0/24`,
`198.51.100.0/24`, `203.0.113.0/24`); `192.168.x.x` is not allowed. Any
example e-mail address uses the documentation domains. A test that must show
what a refused value looks like builds it when it runs, so no such value is
a literal of the source. [`CONTRIBUTING.md`](../CONTRIBUTING.md) gives
contributors the same table.

Every new placeholder goes into the allowlists of `.gitleaks.toml` and the
passing lists of `tools/deploy.py` and `tools/gh-discussion.py` in the same
commit.

### 2.3 The private-data rules

`.gitleaks.toml` is MF's rule set (gitleaks's default rules stay on), with:

- `lan-address`: any IPv4 address but the placeholders above (zero-padded
  spellings included), the RFC 5737 documentation ranges, `0.x`
  version-like numbers, loopback, multicast, reserved and broadcast
  addresses, and the textbook values the research notes quote (a vendor
  driver's version number shaped like an address among them);
  `192.168.x.x`, which MF allowed, is not;
- `house-subnet`: unchanged from the other two projects; it allows nothing;
- `mac-address`: outside the documentation range, the all-zero and
  broadcast addresses and two textbook examples; and `mac-address-bare`: the
  same MAC without separators or in dotted groups, on a line that names a
  MAC or Wake-on-LAN just before it;
- `account-email` (outside the documentation domains), `dev-key` and
  `dev-key-file`: MF's;
- `pjlink-password`: a value written beside a word that names a password
  (not the word alone, not prose about it), with the placeholder, the
  PJLink specification's and AWOL's published example passwords, and values
  that are visibly no password allowed;
- `pjlink-digest`: a 32- or 96-hex digest in front of a `%1` or `%2`
  command, since a real digest with the random number the greeting sends in
  the clear allows an offline guess of the password; the specification's
  test vectors and the placeholder's digest are allowed;
- `serial-number`: a value after "serial number", "S/N" or in a `%2SNUM=`
  answer; all-zero values and words without a digit pass;
- dropped: Hue's application-key, bridge-id and bridge-prefix rules and
  MF's fan rules.

The owner's private notes, probe output and vendor files live in `local/`,
which git ignores. Since `gitleaks dir` does not read `.gitignore`,
`.gitleaks.toml` allowlists the path `^local/`, which hides it from the
history scan too; so the `secrets` check of `tools/check.sh` fails on its
own when git tracks, or ever tracked, anything under `local/`.

### 2.4 After the port

`git grep -n -E 'c4-hue|C4_HUE|hue_|C:\\c4-hue|c4-modernforms|C4_MF|modernforms_|C:\\c4-mf|\b80(80|81)\b|\b809[0-2]\b'`
over the tree finds only deliberate references to the two upstream projects.

## 3. What was taken from which project

| Point | Taken from | Why |
| --- | --- | --- |
| A written contract for the port | MF | agents and later sessions build against one text |
| The start state `release: none` / `build: none`, with no drift issue while nothing is recorded | MF | a new project has no release; Hue's `deploy.py validate` refuses it |
| Prereleases before the first release | MF | the first build the house runs will be a beta; Hue's `changelog.py notes` refuses one |
| The private-data filter of `deploy.py` and `gh-discussion.py` | MF | generic (any IPv4 that is not a placeholder, MAC, e-mail), plus the projector's own shapes |
| gitleaks rules | MF | the same reason |
| The dev loop | MF, with Hue's random admin token | one driver polls for itself, no forwarding, no TLS listener; a token derived from the key let anyone holding a dev package drive the server |
| Serving a test build | Hue (`serve_install.py`) | only the named files, a random path, stops after the download: nothing to forget running |
| A dev build's identity | Hue (`<N>-dev`) | a dev build is never taken for the release with the same number |
| Parallel tooling | Hue (`parallel.py`) | one tool and one test file for luacheck, busted and unittest |
| The `lua-limits` and `doc-tabs` checks | Hue | cheap, and both came from real findings |
| The Release workflow | Hue's four jobs, with MF's byte comparison | each closes a different gap |
| `build.sh` integrity | both | Hue packs tracked files only and re-checks the Documentation tab; MF refuses symbolic links and compares each package with its stage |
| The codename blurb file | Hue (`codename-notes.json`) | the same function under Hue's name |
| `dispatch.lua` | MF | actions only as `LUA_ACTION`, a hardening finding |
| The fake runtime, `drivers_spec.lua` | MF | already free of Hue's devices; generic over every `src/*/driver.xml` |
| Learning the device | MF | read-only checks from the VM, then probes, then the v1 contract: facts before contract, with no driver code shipped for one-off reads |
| Replacing a stock driver | MF | a manual cutover in its own contract, a way back, no `<replaces>`, no migration report in the driver |
| Labels on GitHub | MF | exactly the file's labels; `labels_sync.py` never deletes, so GitHub's defaults the file lacks go by hand once |

Mistakes not to repeat, learned in one or both projects:

1. **Codenames: the name and its blurb, nothing more.** Each X.Y's name is
   in `.github/codenames.json` and its public meaning in
   `.github/codename-notes.json`; nothing else about codenames goes into the
   changelog, the README, the docs, the board, an issue, a Discussion or a
   commit message. Once published, history keeps it.
2. **No one-off tooling in the driver.** Reading the stock AWOL driver's
   settings, say, goes into VM scripts, the dev loop or Windows-session
   reads, never into a shipped action or property.
3. **No real data in history.** `.gitignore` with `local/` and
   `.gitleaks.toml` in place before the first `git add`, explicit paths in
   every `git add`, and the history scan (`gitleaks git --all`, the
   `secrets` check) before every push.
4. **No rule that drifts from what enforces it.** `CLAUDE.md` and the hooks
   and checks that enforce it say the same.
5. **No fork that stops learning.** Section 1 records the upstream commits;
   a fix made later in either project is carried over on purpose, in a pull
   request that names it.

## 4. Checks and CI

`tools/check.sh [--strict] [--only <name>...]` runs Hue's checks in Hue's
order, without `e2e` until the project has an end-to-end harness: `lua-lint
lua-test lua-limits shell python-lint python-test xml powershell workflows
secrets house changelog links doc-tabs`. `JOBS` caps the processes, as in
Hue. The four jobs of `.github/workflows/ci.yml` are the required status
checks on `main` and are named exactly:

1. `Lint and test (Lua 5.1)`
2. `Build the .c4z packages`
3. `Tooling checks (shell, Python, XML, workflows)`
4. `Secrets and private data`

Pins (actions by SHA, the luarocks list, the packager commit
`16eef8beb70303606f066524cda516b2aa7ce38d`, the hash-pinned
`tools/requirements-checks.txt`) are Hue's as they are at `215821c`. The
details are [`cicd-gitops-design.md`](cicd-gitops-design.md), sections 3
and 4.

## 5. Build, manifest, release

`tools/build.sh [--dev]` builds one package per `src/*/driver.xml` (today
one, `awol_projector.c4z`) with the packager in
`~/c4-tools/drivers-driverpackager/` (or `$DP3`), from the files git tracks;
stamps `<version>` with `git rev-list --count HEAD`; stages `src/common` as
`common/`; puts LICENSE and NOTICE in every package; renders `CHANGELOG.md`
in place of the manual's `<!-- CHANGELOG -->` line; writes
`build/manifest.json` (schema 1: `schema`, `tag`, `version`, `build`,
`commit`, `built_at`, `dev`, `packages {name: {sha256, bytes}}`). A dev
build's Driver Version reads `<N>-dev`. The Release workflow cuts releases
`vX.Y` (every build of X.Y moves the tag) and prereleases `vX.Y-beta.N`
(tags that never move), from `main` only, with `SHA256SUMS.txt`,
`manifest.json` and build-provenance attestations, the notes written from
`CHANGELOG.md`. Details: [`cicd-gitops-design.md`](cicd-gitops-design.md),
section 5, [`changelog-design.md`](changelog-design.md) and
[`prerelease-design.md`](prerelease-design.md).

## 6. Desired and observed state

`deploy/house.yaml`, flat `key: value` lines, starts as:

```yaml
environment: house
release: none            # no build of this driver is installed yet (the house runs AWOL's own driver)
build: none
drivers: awol_projector
debug_mode: Off
```

`release: none` with `build: none` is a valid state: `deploy.py validate`
accepts it, and the drift workflow opens no issue while the desired release
is `none` and nothing is recorded. The house keys the Windows session reads
back after an install are every device's `Driver Version` and `Debug Mode`;
a projector setting worth pinning becomes a key only when the driver has it,
with its range read from `driver.xml`. Details:
[`cicd-gitops-design.md`](cicd-gitops-design.md), sections 6 and 7.

## 7. GitHub conventions

- Labels: `.github/labels.json` is Hue's, with `hue-api` replaced by
  `projector-api` ("The projector's network control (PJLink and anything
  AWOL adds), models and firmware", colour `fbca04`) and `hardware` reading
  "Needs the controller, the projector, the receiver or a phone to close".
  They are synced before the first issue (`tools/labels_sync.py`, which
  never deletes); GitHub's default labels that the file lacks are removed by
  hand once.
- Discussions use GitHub's default categories: releases in Announcements,
  reports in Show and tell or General, decisions in Ideas
  (`tools/gh-discussion.py`, private data refused).
- The code-scanning triage issue is "Code scanning: N open alert(s) on
  main", labelled `security`; the deploy issue is labelled `deploy`. Both
  are opened with `GITHUB_TOKEN`, which cannot add them to a user board:
  the coordinator adds them to board 4.
- Branch protection of `main` (the four checks, the branch current,
  conversations resolved, administrators included) and CodeQL's default
  setup come after the scaffold merges, once its checks have reported. The
  tag ruleset "Protect release tags" exists from the start.

## 8. The scaffold driver

Until the v1 contract exists, `src/awol_projector/` is a skeleton that
proves the pipeline:

- a `driver.xml` using only documented elements, with the minimum OS 3.3.0
  as a stand-in and a comment saying so, `Driver Version` and `Debug Mode`
  properties, and the `Dev Server` row between DEV-ONLY markers, which a
  release strips ([`dev-loop.md`](dev-loop.md));
- no Control4 proxy: a combo driver (`<combo>true</combo>` and a proxy
  entry naming the driver itself, the documented way to have none, as MF's
  scaffold did). The `tv` or `projector` choice waits for a check of both in
  Composer and on a Navigator and the v1 contract, since a released driver
  can never change its proxy;
- a `driver.lua` wired through `common/dispatch` and `common/log`, its
  modules loaded under the `projector.` prefix, with the dev-loop hook:
  MF's, plus Hue's later hardening. The build kind
  (`common/build_kind.lua`) is read afresh at every load; a release build
  never requires `common/devloop.lua`, not even a copy an earlier dev build
  left behind on the controller; only a release build locks Composer's Lua
  command window (`C4:AllowExecute`, API docs
  `22_miscellaneous/_2-AllowExecute.md`); a dev build's Driver Version
  reads `<N>-dev`;
- a `www/documentation.html` that says the driver is not ready and carries
  exactly one `<!-- CHANGELOG -->` line;
- the specs of section 1.4.

It is never installed on the house.

## 9. What the scaffold does not include

- **Hue-only**: the certificate bundle and its generator, the TLS self-check
  and HTTPS modules, the bridge's offline notice, mDNS, the light and keypad
  machine (`device.lua`), the fake sync box and its end-to-end harness, the
  scene probe, the dev-loop probes, Hue's fixtures, specs, contracts and
  reviews. A projector on plain TCP has no certificate to pin.
- **MF-only**: the fan's probe tool, its migration report (removed there
  too), its fan and keypad modules and contracts.
- **Later, with the v1 work** (patterns kept): the dev-loop regression pass
  `tools/regress.sh` for the projector; a VM probe tool for the projector
  (reads free; a check that changes what the projector does runs only after
  the owner has been told and said the room is free, and restores what it
  found); a throwaway Composer probe package for what only Director can
  answer; a fake projector on the VM (section 2.1's ports) and an
  end-to-end check over TCP; `tools/make_icons.py` with its tests when the
  driver gets icons.

# Control4 driver for the AWOL Vision LTV-3500 Pro

[![CI](https://github.com/corytron/c4-awolvision-driver/actions/workflows/ci.yml/badge.svg)](https://github.com/corytron/c4-awolvision-driver/actions/workflows/ci.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/corytron/c4-awolvision-driver/badge)](https://scorecard.dev/viewer/?uri=github.com/corytron/c4-awolvision-driver)
[![Changelog](https://img.shields.io/badge/changelog-CHANGELOG.md-blue)](CHANGELOG.md)
[![License](https://img.shields.io/github/license/corytron/c4-awolvision-driver)](LICENSE)

**Documents:** [Changelog](CHANGELOG.md) · [Current state](docs/status.md) ·
[Design notes](docs/README.md) ·
[Contributing](CONTRIBUTING.md) · [Security policy](SECURITY.md) ·
[Code of conduct](CODE_OF_CONDUCT.md) · [License](LICENSE) and [notice](NOTICE)

> **Version 1.0 "Deckard" was released on 2026-12-03** and runs on the
> author's house. **Version 2.0 is in progress:** the driver becomes a
> projector in Control4, in a new file, `awol_ltv3500.c4z`, the successor of
> 1.0's `awol_projector.c4z` (issues #42, #43 and #40). A 1.0 device does not
> become a 2.0 device by an update: it moves by the manual's chapter "Moving
> from 1.0", step by step with the way back. Many of the driver's Composer
> checks are still to run; [`docs/status.md`](docs/status.md) says where it
> stands.

A Control4 DriverWorks driver for the AWOL Vision LTV-3500 Pro
ultra-short-throw laser projector, working over the projector's own local
network control: the PJLink protocol on TCP port 4352, a second control port
of AWOL's own, and Wake-on-LAN. One `.c4z` package, `awol_ltv3500.c4z`, makes
the projector an ordinary Control4 projector that you switch on and off, set
to an input and program in Composer Pro like any other display.
Everything stays on the local network: no cloud account and no internet
access are involved.

An independent personal project for one Control4 home, offered as is. It is
not affiliated with, endorsed by or supported by AWOL Vision or Snap One
(Control4); see
[License, trademarks and provenance](#license-trademarks-and-provenance).
It is meant to replace AWOL's own Control4 driver for the projector.

## What it does

### Why a new driver

The projector in the author's house ran on AWOL's own Control4 driver until
release 1.0 of this one, and that driver rarely does what it is asked the
first time: a command,
power on and off included, often lands only on the second press, with no
pattern to it. The cause was found in the research and confirmed on the
author's projector on 2026-12-03. The projector's PJLink server answers one
command per connection and serves one client at a time, while AWOL's driver
keeps a connection to it open: with AWOL's driver armed, a new connection
waited 13.0 and 27.5 seconds for the projector's greeting, and with its
address cleared the greeting came in a hundredth of a second. On the firmware studied, PJLink's own power-on command
does nothing and its power query always answers "on", so Wake-on-LAN is the
only way to switch the projector on over the network. This project's goal is
a driver whose every command lands the first time, every time, and which
knows whether it did.

### The driver

| Driver | Package | What it is in Control4 |
| --- | --- | --- |
| **AWOL Vision LTV-3500 Pro Projector (community)** | `awol_ltv3500.c4z` | The projector as a Control4 **projector** (the `projector` proxy), tagged IP in Composer's driver search, with its own picture on Navigators, the Control4 app and Halo remotes; from version 2.0. |
| **AWOL Vision LTV-3500 Pro (community)** | `awol_projector.c4z` | Version 1.0 only: the same driver as a TV-type device (the `tv` proxy). It gets no further build; a 1.0 device moves to `awol_ltv3500.c4z` by a new device, as the manual's chapter "Moving from 1.0" describes, never by Update Driver. |

A driver's proxy is fixed when a device is added and can never change in an
update, which is why the projector driver is a new file and not a new build
of 1.0.

### What it is meant to do (v1)

The details, and every name below, are in the v1 design contract
([`docs/v1-design.md`](docs/v1-design.md)); some of it waits for Composer
checks, and until they have run this is what the driver is built to do, not
what it has been seen to do in a room.

- **Power that lands.** On by Wake-on-LAN, then waiting until a control
  port of the projector answers (PJLink did, 41 to 43 seconds after the packet
  on the test projector, so a power-on lands in about 45 to 50 seconds), then
  the input; off by the projector's standby, confirmed with one press of OK
  on its power-off dialog so that the projector is off about 6 seconds after
  the command (Control4 is told after about 20 seconds, once it has stopped
  answering), from which Wake-on-LAN can wake it again. While the projector
  starts or shuts down, Control4 shows it, and commands sent meanwhile wait
  or are refused with a reason.
- **One command at a time, each confirmed.** Every command waits for the
  projector's own answer; a command counts as landed only when a read of
  the projector shows it, one that sets a value is repeated only after a
  read disagrees, and a key press or a toggle is never repeated. The driver
  shows whether a command landed.
- **Inputs**, the projector's menu keys and blanking the picture, as
  Control4 commands and in programming. No picture presets: nothing on the
  projector can confirm them.
- **Timing for the chain.** Two dealer settings, a delay before Control4 is
  told the projector is on and a delay before its input is switched, and a
  row that shows when each stage of a power-on happened.
- **The address.** The driver finds the projector's address when a device is
  added and follows the projector when it moves, as long as it can check
  that it is the same projector; an address typed in Composer always wins.
- **Live state.** What the projector reports by itself, plus a light poll;
  readable status properties in Composer; events, conditions and variables
  for programming.
- **Lifecycle.** The projector offline, protected by a PJLink password, or
  reset by a firmware update (with its network control switched off again):
  detected and said plainly in Composer. At a new address it is found and
  followed, with a click where the driver cannot be sure.
- **Local only.** The driver talks to the projector over your own network,
  never through a cloud service, so Control4 keeps working with the
  internet down.
- **Moving from AWOL's driver.** A written procedure: what to redo, in which
  order, and how to go back.
- **Moving from 1.0** (from 2.0 on). The same kind of procedure for a
  device of 1.0's `awol_projector.c4z`: a new projector device beside it,
  the room moved over, and the 1.0 device deleted at the end, with the way
  back at every step.

Control4 stays the source of truth: power, the signal path and volume are
Control4's to orchestrate, and nothing relies on HDMI CEC.

## Status and compatibility

Release 1.0 runs on the author's house since 2026-12-03, as a TV-type
device; 2.0, the projector driver, is being built and goes first to the
house as a prerelease.
[`docs/status.md`](docs/status.md) is the one-page current state: what the house runs,
what this repository has built, and what is open. Every open item is an
[issue](https://github.com/corytron/c4-awolvision-driver/issues); what each
release changed will be in the [changelog](CHANGELOG.md).

### What you need

Expected, to be confirmed by the v1 contract and by testing:

- A Control4 controller on OS 3.x or 4.x, and Composer Pro. The driver
  declares OS 3.3.0 as its minimum and checks it at run time, and uses only
  documented calls; it has been tested on no 4.x controller yet. The
  author's controller runs OS 3.4.3.
- An AWOL Vision LTV-3500 Pro, preferably on wired Ethernet, with PJLink and
  Wake-on-LAN switched on in its settings. Which firmware versions work is
  settled by testing; the author's projector runs build 20250506. Other AWOL
  models are not planned for v1.
- The projector on the same network segment as the controller (the
  Wake-on-LAN packet does not cross a router). A DHCP reservation for it in
  your router is recommended and no longer required: the driver finds the
  projector and follows it to a new address, on controller software that has
  been checked, and an address you type in Composer always wins.
- No internet access and no AWOL account.

### Limits

Expected for v1:

- One projector per driver device.
- No volume level or mute state: nothing on the projector reads them back.
  Volume steps and mute are built, but declared only if the hardware checks
  say they are safe for a room; the author's AV receiver owns the audio in
  his house.
- The projector's Android side (apps, the home screen) is not controlled
  beyond a home key.
- A personal project, offered as is: there is no support obligation, and
  your Control4 dealer may not support third-party drivers. Try it on a test
  system first and keep a Composer backup.

## Download

The releases are on the
[Releases page](https://github.com/corytron/c4-awolvision-driver/releases),
and the newest one, marked **Latest**, is the one to install. Release 1.0
carries `awol_projector.c4z`; from 2.0 on, every release carries
`awol_ltv3500.c4z`, a different driver file (see [The driver](#the-driver)).

### What a release contains

Releases are numbered `X.Y`, tagged `vX.Y` and named; each release's
notes open with what its name means. Every release is built and attached by
the repository's Release workflow
([`release.yml`](.github/workflows/release.yml)) from `main`, never by hand,
and carries the driver and four more files:

- `awol_ltv3500.c4z`: the driver (`awol_projector.c4z` in release 1.0).
- `SHA256SUMS.txt`: the package's checksum.
- `manifest.json`: what was built: `tag` and `version`, `build`, `commit`,
  `built_at`, `dev` (`false` in a release), and the package's `sha256` and
  size.
- `attestations.sigstore.json`: the Sigstore bundle of the build provenance
  the Release workflow signed for the package.
- `awol-drivers.intoto.jsonl`: the same provenance as in-toto JSON lines.

The **build number** is the integer the driver shows as **Driver Version**
in Composer once installed (Control4 needs an integer there); the release
notes and `manifest.json` name it. A version can be published again as a
newer build: the Release workflow then moves the tag `vX.Y` and replaces the
files, and Driver Version tells the builds apart.

### Verify a download

In the folder that holds the downloaded files, with GitHub CLI 2.102.0 or
newer (for release 1.0, name `awol_projector.c4z` instead):

```sh
sha256sum -c SHA256SUMS.txt
gh attestation verify awol_ltv3500.c4z --repo corytron/c4-awolvision-driver \
  --signer-workflow corytron/c4-awolvision-driver/.github/workflows/release.yml
```

The first command checks the file against its checksum; the second confirms
that the package was built and signed by this repository's Release workflow,
and fails otherwise. Add `--source-digest` with the `commit` from
`manifest.json` to confirm the commit as well, or
`--bundle attestations.sigstore.json` to check against the attached bundle
instead of the copy on GitHub. Older GitHub CLI versions match
`--signer-workflow` only as a prefix (advisory GHSA-wjmr-j3rp-mh2g). A
package that fails either check was not built by the Release workflow: do
not install it, and report it ([SECURITY.md](SECURITY.md)).

### Prereleases

Prereleases for testers (`X.Y-beta.N`) are on the same Releases page,
marked **Pre-release**. They are never **Latest** and their tags never
move. Their notes say how to install one, how to go back, and how to
report with the
[Beta feedback form](https://github.com/corytron/c4-awolvision-driver/issues/new?template=beta-feedback.yml).

## Install in Composer Pro

The driver's **Documentation** tab in Composer
([`src/awol_ltv3500/www/documentation.html`](src/awol_ltv3500/www/documentation.html))
is the owner's manual. It carries `PENDING` markers for what the Composer
checks have not settled. A few rules hold, as they do for the author's
other drivers:

- Install and update through **Driver > Add or Update Driver or Agent...**.
- This driver and AWOL's own are separate drivers, and so are 2.0's
  `awol_ltv3500.c4z` and 1.0's `awol_projector.c4z`: installing one never
  changes a device of another. The manual has a written procedure for
  moving a room from AWOL's driver, and one for moving a 1.0 device to 2.0,
  each step by step with the way back.
- **Never Update Driver a 1.0 device with `awol_ltv3500.c4z`** (a
  right-click Update Driver, or the file renamed): a device's proxy can never
  change, and the project would be damaged.

### Updating

An update goes **in place** onto the existing device through the same
**Add or Update Driver or Agent...** menu. **Never delete and re-add the
device:** its state, its connections and every programming line that names
it go with it.

If Composer asks **Restart Director?**, the new build changes the driver's
capabilities. Answer Yes, then **reboot the controller from System Manager**
(Tools > System Manager): the new code loads only with the reboot, and until
then the device keeps the old Driver Version. The release notes will say
when a release needs this. Builds that change only Lua or connections take
effect at once.

## Use it

Add the device to the projector's room, make it the room's video end point
and connect the source or receiver that feeds it; the manual's setup chapters
say how. From 2.0 the device is a projector in Control4, with its own
picture on Navigators, the Control4 app and Halo remotes; the
[list above](#what-it-is-meant-to-do-v1) says what it offers, and the
manual's Programming chapter lists its events, variables, conditionals and
commands.

## Documentation

- **In Composer.** The device's Documentation tab is the full owner's
  manual (`src/awol_ltv3500/www/documentation.html`); it ends with the full
  list of releases.
- **[`CHANGELOG.md`](CHANGELOG.md)**: every release and what it changed.
- **[`docs/status.md`](docs/status.md)**: what runs and what is open.
- **[`docs/`](docs/README.md)**: the design notes behind the driver: the
  engineering notebook ([`docs/design.md`](docs/design.md)), the contracts,
  and the research on the projector and the Control4 side.

## Help and security

### Troubleshooting

The manual's Troubleshooting chapter lists every Status and Attention text
the driver can show and what to do about it. Questions go to
[Discussions](https://github.com/corytron/c4-awolvision-driver/discussions).

### Reporting a problem

Open an issue with the
[bug report form](https://github.com/corytron/c4-awolvision-driver/issues/new?template=bug_report.yml),
or the [Beta feedback form](https://github.com/corytron/c4-awolvision-driver/issues/new?template=beta-feedback.yml)
for a prerelease. They ask for the **Driver Version**, the Control4 OS
version, the projector's model and firmware, how it is wired, the texts of
the driver's status properties, and the relevant lines of the Lua output
(the device's Lua tab in Composer; **Debug Mode** On if asked, and Off again
afterwards). Replace your LAN addresses, the projector's MAC address and its
serial number with placeholders ([CONTRIBUTING.md](CONTRIBUTING.md) lists
them), and never paste a PJLink password.

### Security

Report anything security-sensitive privately, never in a public issue:
[`SECURITY.md`](SECURITY.md) says how, what counts and what is checked
automatically.

## Contributing

Bug reports and pull requests are welcome;
[CONTRIBUTING.md](CONTRIBUTING.md) says what a contribution has to respect,
lists the checks, and has the pull request checklist. Everyone taking part
follows the [code of conduct](CODE_OF_CONDUCT.md).

### Build from source

[`tools/build.sh`](tools/build.sh) packages the driver with Snap One's
public driver packager, which you clone yourself (nothing of Snap One's is
vendored here):

```sh
git clone https://github.com/snap-one/drivers-driverpackager ~/c4-tools/drivers-driverpackager
tools/build.sh          # -> build/awol_ltv3500.c4z and build/manifest.json
tools/build.sh --dev    # development build: dev loop, Lua command window, the dev key; never install or share it as production
```

It needs bash, a full clone of this repository (the build number is the
commit count, so a shallow clone stamps the wrong one), Python 3 and `lxml`,
which the packager imports (`python3-lxml` on Debian and Ubuntu); set
`DP3=/path/to/dp3/driverpackager.py` if the packager lives elsewhere. CI and
the Release workflow fetch the packager at commit
`16eef8beb70303606f066524cda516b2aa7ce38d`. The package carries the
`LICENSE` and `NOTICE` files. A release build leaves out the development
modules and the `DEV-ONLY` parts of `driver.xml`, and `tools/build.sh`
refuses to package one that still has them.

Lint and tests run on Lua 5.1 with `luacheck`, `busted` and `dkjson` from
luarocks (the versions CI pins are in
[`.github/workflows/ci.yml`](.github/workflows/ci.yml)); the specs run the
driver against a fake DriverWorks runtime (`tests/helpers/fake_c4.lua`).
[`tools/check.sh`](tools/check.sh) runs every check CI runs, on every core;
[CONTRIBUTING.md](CONTRIBUTING.md#checks) lists them and how to install
their tools.

### Repository layout

```
src/common/          the author's shared Lua modules (log, num, dispatch; devloop for development
                     builds only), staged into the package as common/; build.sh adds
                     build_version.lua, and the dev key to a development build
src/awol_ltv3500/    the driver: driver.lua, driver.xml, projector/ (its modules), www/ (its
                     Documentation tab, its Composer icons and its Navigator pictures)
tests/               busted specs (spec/), the fake DriverWorks runtime and fake projector
                     (helpers/), and invented projector answers (fixtures/)
tools/               build.sh; check.sh (every check, as CI runs it) and setup-checks.sh (its
                     tools, the Python ones hash-pinned in requirements-checks.txt); parallel.py
                     (luacheck, busted and the Python tests on every core); lua_limits.py;
                     deploy.py (the house: release download and verification, the deployment
                     record, the brief) and serve_install.py; changelog.py; check_links.py and
                     check_doc_tabs.py; the dev loop (devserver.py, devctl.py); the fake
                     projector (fakepj.py), the hardware session's checks (hwcheck.py) and the
                     Composer probe drivers (probes/); make_icons.py (the device icon's checker) and
                     icons/render_device.py (its renderer, run by hand); the GitHub
                     tooling (labels_sync.py, code_scanning_issue.py, gh-discussion.py); the unit
                     tests of the Python tools in tests/; the Windows session's Composer
                     automation (composer/)
deploy/              house.yaml: the desired state of the author's house
docs/                status, design notes, contracts, research, checklists (see docs/README.md)
.github/             the workflows (CI, Release, drift, labels, Scorecard, code scanning triage,
                     Dependabot auto-merge), the labels, the release-note templates, the release
                     names and their meanings, Dependabot's settings, the issue and pull request
                     templates, CODEOWNERS
```

At the top level: [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE),
[`CHANGELOG.md`](CHANGELOG.md), [`CONTRIBUTING.md`](CONTRIBUTING.md),
[`SECURITY.md`](SECURITY.md), [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md),
[`CLAUDE.md`](CLAUDE.md) (the working rules of the AI sessions that
build and test the driver) and the settings of luacheck (`.luacheckrc`),
busted (`.busted`), ruff (`ruff.toml`) and gitleaks (`.gitleaks.toml`).

### How a change reaches the house

The author's house is the one installation, and it is run from the
repository ([`docs/cicd-gitops-design.md`](docs/cicd-gitops-design.md)):

1. A change is a pull request that closes an issue. Four checks must pass
   before it can merge: *Lint and test (Lua 5.1)*, *Build the .c4z
   packages*, *Tooling checks (shell, Python, XML, workflows)* and *Secrets
   and private data*; the branch must be up to date with `main` and every
   review conversation resolved. `main` takes nothing else, and the rule
   binds the maintainer too.
2. A release is cut from `main` by the Release workflow (Actions ▸ Release ▸
   Run workflow ▸ version, or a pushed `vX.Y` tag on a commit of `main`): it
   lints, tests, builds, writes the notes from `CHANGELOG.md`, and attaches
   the package, the checksum, the manifest and the attestations described
   above.
3. [`deploy/house.yaml`](deploy/house.yaml) says which release and build the
   house should run, and which packages. Changing it is a pull request of
   its own.
4. The `house` environment on the repository's
   [Environments page](https://github.com/corytron/c4-awolvision-driver/deployments/house)
   records what was actually installed. A workflow compares the two and keeps
   one issue labelled `deploy` open while they differ.
5. `python3 tools/deploy.py start` downloads the release, verifies the
   checksum, the manifest and the attestations, records the deployment and
   writes a brief; the author's Windows Composer session installs the
   package from the GitHub release URL through *Add or Update Driver or
   Agent...* (the controller has no install API, so this click is never
   automatic); `python3 tools/deploy.py done` records the result, which
   closes the issue.

What the house runs is therefore read off the Environments page, not off
this file.

## License, trademarks and provenance

Licensed under the **Apache License, Version 2.0**; see [`LICENSE`](LICENSE)
and [`NOTICE`](NOTICE). The software is provided "AS IS", without warranties
or conditions of any kind. It is meant to switch a laser projector on and
off and change its settings through a Control4 controller; try it on a test
system first, keep a Composer backup, and understand that your dealer may
not support third-party drivers.

AWOL Vision is a trademark of Safe Space Scan Technology LLC, registered in
the United States. PJLink is a registered trademark of the Japan Business
Machine and Information System Industries Association (JBMIA). Control4,
Composer and DriverWorks are trademarks of Snap One, LLC. This project is
not affiliated with, endorsed by or supported by AWOL Vision, Snap One or
JBMIA; "for the AWOL Vision LTV-3500 Pro" describes compatibility and
nothing more. The driver speaks the PJLink protocol; it uses no PJLink logo
and claims no conformance or certification, and no logo of AWOL Vision or
Snap One is used either.

What the driver relies on comes from the PJLink specification (JBMIA's
public documents), AWOL's published control documents, a study of the
projector's publicly released firmware made for interoperability, and
queries of the author's own projector, each cited in the design notes.
Nothing of AWOL's (documents, pictures, firmware or anything extracted from
it, its Control4 driver) and no text of the PJLink specification is
included here; AWOL's own driver was read only to understand how it
behaves. Composer Pro and DriverWorks are licensed by Snap One to Control4
dealers; the driver is written against Snap One's DriverWorks documentation
as published on GitHub, and nothing from Snap One's SDK repositories (code,
libraries or documentation text) is included here. The shared modules in
`src/common/` are the author's own, shared with his Hue and Modern Forms
drivers under the same license.

Written by Cory Fair with AI pair-programming (Anthropic's Claude, through
Claude Code; see the `Co-Authored-By` trailers in the history). The
copyright is Cory Fair's.

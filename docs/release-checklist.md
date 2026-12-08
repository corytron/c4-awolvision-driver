# Release checklist: what a build must pass before it is called good

Written 2026-12-02 with the scaffold (#1), from the Hue project's release
checklist ([corytron/c4-hue-driver](https://github.com/corytron/c4-hue-driver),
`docs/release-checklist.md`), adapted to one projector driver. The owner's
rule: after any code change that is more than a text, test for functional
regressions on the dev loop **and** on the real system before the code is
called good. Three passes, in this order (then section 4 once after each
firmware update of the projector, and section 5 once after each controller
OS upgrade); every line is a check with its expected result. Results go into
the build's issue (hardware findings as comments), and
[`status.md`](status.md) sums them up.

**Filled in from the v1 contract (2026-12-02, #10).** Section 0, "Naming",
"How a release is cut", "Deploy to the house" and "Prerelease" are the
tooling the scaffold ships; sections 1 to 5 are the projector's, written
from [`v1-design.md`](v1-design.md) (sections 1.3, 3, 10, 11.4 and 11.5),
with the exact texts in [`composer-checklist.md`](composer-checklist.md),
whose step numbers they cite. No v1 build has been installed yet, and the
house runs AWOL's own driver until the cutover (composer-checklist section
H).

**Amended 2026-12-03** for the amendments of the contract (power-on timing
#24, address finding and following #25, audio built dormant #26, the device
icon #27): five actions, the pending rows of the frame, two dev-loop passes
(power-on timing and the address), the controller-OS pass for the address
features and the samples the cutover adds for the timing rule. Where the
checks of the amended contract and this file differ, the contract's section
11.5 wins.

**Amended 2026-12-04 for release 2.0** ([`projector-driver-design.md`](projector-driver-design.md), #42, #43, #40). From 2.0 every release
ships one package, `awol_ltv3500.c4z`, on the `projector` proxy; release 1.0's `awol_projector.c4z` (`tv`)
gets no further build. The commands below name the new file. The first install of 2.0 on a house that runs
1.0 is a **cutover**, not an update: a new device, then the 1.0 device deleted
([`composer-checklist.md`](composer-checklist.md) section J, the contract's §7), and the deploy brief says
so. The frame of the new package is the contract's §2 to §4, settled before its first device anywhere.

Two rules hold for every pass on the house (`CLAUDE.md`): nothing that needs
more than about a minute of waiting blocks a build (the projector's boot and
shutdown are designed around, not waited out; questions only time answers
are parked for the next major release); and anything that changes what the
projector does (power, input, a key, blanking the picture, Wake-on-LAN) runs
only after the owner has said the room is free, and puts the projector back
as it found it.

## 0. On this VM

- `tools/check.sh --strict --only lua-lint lua-test lua-limits shell
  python-lint python-test xml workflows secrets house changelog links
  doc-tabs` passes (every check but `powershell`, which needs `pwsh`; CI
  runs that one): `luacheck src tests tools` clean, `busted tests` green, no
  Lua function over 180 locals or 50 upvalues, the shell and Python tooling
  clean, every `driver.xml` well-formed, the workflows clean under
  actionlint and zizmor, gitleaks clean over the tree and the history of
  every local ref (branches, tags, stashes, remote-tracking refs: on the VM
  the check reads `git log --all`, so a stale ref holding old history fails
  it until it is removed) and nothing tracked under `local/`,
  `deploy/house.yaml` valid, `CHANGELOG.md` and the codename files valid,
  every link in the Markdown files and the Documentation tab working, and
  nothing in the Documentation tab that runs or fetches from outside the
  package. `tools/setup-checks.sh` first if a tool is missing.
- `tools/build.sh` (release) and `tools/build.sh --dev`: no release package
  holds `common/devloop.lua` or `common/devkey.lua` or a development-only
  module, and no release `driver.xml` a `DEV-ONLY` block (`tools/build.sh`
  refuses to package a release stage that still has one). Each dev package
  has the dev loop, carries the dev key as `common/devkey.lua` and is
  written 0600. A release build shows the five actions of the v1 contract
  (`unzip -p build/awol_ltv3500.c4z driver.xml | grep -c '<action>'` is
  5: Test Connection, Find Projector, Use This Address, Use This Projector,
  Use Previous Projector).
  `build/manifest.json` names the build, the commit, `"dev": false` or
  `true`, and each package's checksum and size. Afterwards run
  `tools/build.sh` once more, so that no dev package stays in `build/`.
- `unzip -l build/awol_ltv3500.c4z` lists `LICENSE` and `NOTICE` (Apache
  2.0, section 4), and `unzip -p build/awol_ltv3500.c4z
  www/documentation.html | grep -c '<!-- CHANGELOG -->'` is 0: the
  Documentation tab ends with the changelog rendered in place of its marker
  line.
- No LAN address, MAC address, serial number, PJLink password, room or
  project name, key or certificate in `src/`, `docs/`, `tools/`, `tests/`:
  the `secrets` check (gitleaks with `.gitleaks.toml`) covers the tree and
  the history; the placeholders of [`scaffold-design.md`](scaffold-design.md),
  section 2.2 (projector 10.0.2.160, controller 10.0.2.10, receiver
  10.0.2.170, VM 192.0.2.7, MAC 00:00:5e:00:53:01, password
  `TEST-PASSWORD-NOT-REAL`), RFC 7042's documentation range of MACs, and
  e-mail addresses at the documentation domains are the only ones allowed
  (`.gitleaks.toml` names every exception and why).
- The ledger spec (`tests/spec/ledger_spec.lua` with
  `tests/fixtures/ledger.lua`) passes: the frame of the v1 contract's
  section 3 (proxy, connection ids and classes, capabilities, event ids and
  names, variable order, conditional and command names and LIST items,
  writable properties and their types) matches `driver.xml`. Adding to the
  frame is allowed; a change or removal fails it, and never ships.

### The frame, before the first install of a version

What the first device on the house freezes can never be changed afterwards
([`v1-design.md`](v1-design.md#3-the-release-1-frame) section 3), so before
the first install of v1 (its first beta included), and of any later version
that adds to the frame:

1. Every row the v1 contract marks pending in section 3 is settled by its
   check, or left out where adding it later is allowed, in one pull request
   that also sets `projector/config.lua` from the hardware session (section
   6.4) and the off path (section 6.6): the proxy (K12), connection 6001's
   ports (K1), the audio connections and the eARC output 4001 (K13, K20; a
   connection can never be removed after the first install), the audio
   frame and its capabilities (H30, H31, K19, K13), the `Send Key` items
   (G1), the Navigator transports (K12 and G1), the Navigator icon set
   (K17), the `Power Off Method` property (H7), the input codes (H23), the
   `Power On Delay (s)` property (PTK1: shipped, replaced by `Powered On
   Delay (s)` or withheld) and the `Input Switch Delay (s)` property or its
   native element (PTK2), both ranges re-confirmed, the readiness and input
   constants (PTH2 and PTH3) and the address features' flags and measured
   controller software (K3, K8, K16, AFK1). No build of the real driver is
   installed before this pull request (v1 V55): the probes measure the
   frame, and the first device is created under the settled frame with the
   icon pair already declared. For 2.0's new package the proxy, the binding
   class, the capabilities and the Navigator icon set are the 2.0
   contract's F1 to F4 (the owner's decisions, not K12 and K17), in its
   first build, and the beta's checks B1 to B4 read them
   ([`composer-checklist.md`](composer-checklist.md) steps 60 to 63).
   2.0's frame was fixed by beta 1's install with some of these checks
   not run (PTK1, PTK2, G1, K13, K20, K3, K16, AFK1): for the release
   (#75) those rows ship as built, their `PENDING` comments stay in
   `driver.xml`, the manual and the changelog's Known limits say what was
   not measured, and [`status.md`](status.md) records the decision.
2. The Documentation tab carries no stale `PENDING` marker: `grep -n
   'PENDING' src/awol_ltv3500/www/documentation.html` lists only markers
   whose check is still open, and a release (not a beta) has none. Each
   settled marker's text was made true to its check's result, and so were
   the `## Unreleased` lines of [`CHANGELOG.md`](../CHANGELOG.md) that
   depend on it (the off path, the 30-second guard after a Director
   start, the two delays and the Sequencing paragraph of the manual, the
   address features, and a line for audio if the gate passed). A check
   that will not run before the release is settled too: its marker's text
   describes the behaviour as built and says plainly what was not
   measured, and the changelog's Known limits say the same (2.0, #75,
   where most of part A never ran).
3. A build that changes `<capabilities>` is deployed with `tools/deploy.py
   start --note` naming the reboot, and the changelog says so for dealers.

## 1. Dev loop on the house (a dev build)

Build the `--dev` package with `tools/build.sh --dev` from the commit under
test and install it through the Windows session the way `CLAUDE.md`
(Deploy) describes for a dev build: served by `python3 -I
tools/serve_install.py build/awol_ltv3500.c4z` (only that file, under a
random path, on port 8093 until it was downloaded; never `http.server` over
`build/` or `build/release/`), briefed with the URL and sha256 it prints,
recorded afterwards with `python3 tools/deploy.py record ... --no-manifest`
(or `--build <N>-dev`) as a development build ("Deploy to the house"
below). The device's `Driver Version` reads `<N>-dev`. `tools/devserver.py`
running (port 8082), the device's `Dev Server` set to the `host:port` it
prints, and `tools/devctl.py status` showing the driver polling
([`dev-loop.md`](dev-loop.md)).

This pass never talks to the projector
([`v1-design.md`](v1-testing.md#114-dev-loop-checks) section 11.4). The dev
device sits in a scratch room, never in the room of AWOL's device or of the
release device, and is addressed to the VM's live fake projector:
`tools/fakepj.py serve --live --bind 192.0.2.7 --notify 10.0.2.10:4352
--wol-port 8096` ([`fake-projector-design.md`](fake-projector-design.md)
section 7.2), `WOL_PORTS` set to `{ 8096 }` through `tools/devctl.py set`
in the dev build only, and `MAC Address Override` set to the fake's MAC, so
the controller's ARP table (the VM's MAC) and the fake's search reply
disagree and the identity check's second source is exercised. The fake
answers PJLink searches on the LAN, so the pass runs with the room free.
Then, through `tools/devctl.py run`, with the shipped log and the fake's own
log as the evidence:

1. **Startup.** `Status` `Reading the projector at 192.0.2.7…`, then the
   fake's state; `MAC Address` `… (typed in MAC Address Override)`;
   `Control Ports` `PJLink: answering · 4660: answering · UDP 4352:
   listening …`. With `Debug Mode` On the log shows each exchange with its
   outcome and times. The fake's log shows no driver connection on 4352
   that ended without a line, and nothing state-changing.
2. **Power on.** A source pick in the scratch room with the fake off: in
   the fake's log one Wake-on-LAN burst on port 8096, probes, then one
   `%1INPT 3x` and one `%1INPT ?`; `Last Action` `<hh:mm> On: landed in <n>
   s (HDMI <n> confirmed)`; the event Powered On once. The first press
   lands.
3. **Power off.** Room Off: one off in the fake's log (the 4660 standby
   frame, or `%1POWR 0` when `POWER_OFF_PATH` is `shutdown`) and never a
   second; `Last Action` `<hh:mm> Off: landed in <n> s`.
4. **During a power change.** Room Off while waking, a pick while turning
   off, a key while starting: as composer-checklist step 15; every command
   ends with one outcome.
5. **The other commands.** An input, each key of the `Send Key` list, and
   Picture Blank On, Off and Toggle: one exchange each in the fake's log;
   keys never sent twice, also with the fake's `lose_reply` fault on
   (`<hh:mm> Key <name>: no answer in 5 s: it may have been pressed; not
   repeated`).
6. **Another client holds PJLink.** The fake's `holder` fault on: an input
   goes through 4660 within 5 s and ends `accepted by the projector, not
   confirmed (PJLink held by another system)`; Picture Blank fails with the
   reason; `Attention` names the holder; fault off: the item clears after
   PJLink answers twice.
7. **A reset projector.** The fake's `factory_reset` event: `Attention`
   with the settings-reset item, Needs Attention once; nothing re-applied
   to the fake.
8. **A restart.** An update in place of the same dev build: nothing
   state-changing in the fake's log; `Last Action` `<hh:mm> Updated to
   build <N>; projector …`.
9. **No error line** in the log through the whole session.
10. **Power-on timing** (v1 PTA1 to PTA7, composer-checklist steps 39 to
    41). `Power On Delay (s)` 15 through `tools/devctl.py set`, a source pick
    with the fake off: `Status` names the time Control4 is told, `Power
    State`, `IS_ON` and Powered On do not wait, `Last Action` ends `(…;
    Control4 told after the 15 s Power On Delay)`, `Power-On Timing` lists
    the stages; Room Off 7 s after the first answer ends the power-on off
    and no late `ON` is sent. With the fake's late TV app and lost input
    sets (its `input.from_android` `ignored`) the power-on lands by repeats
    no closer than 5 s inside the window, and no set goes out when the fresh
    read already shows the input.
11. **The address** (v1 section 11.4; address-follow section 13.7;
    composer-checklist steps 43 to 47). `MAC Address Override` set to the
    fake's MAC first, then the address features turned on through the Lua
    command window: an empty device adopts the fake; the fake's `address`
    event moves it to the VM's alias and the device follows (`Last Action`
    `Followed the projector from … to … (MAC …:53:01)`, no Powered Off, no
    Attention); an address changed by hand is not overwritten when the fake
    moves again; a cleared address stays empty (`none (stopped)`); the
    switch `Find And Follow Address` `Off` stops every search; two devices
    share the port when the hub is on. The real projector answers a search
    too: with the override set it is never adopted, and the room is free.
12. **Ending.** `MAC Address Override` cleared (or Use Previous Projector),
    the address cleared, `WOL_PORTS` back to its default and the address
    features off again; the scratch device deleted (it never becomes the
    house device, v1 V55); then a release build ends the dev loop, and
    `deploy.py record` says what was installed.

## 2. Release build on the house (Windows session, Composer)

Install the release files from the GitHub release through `tools/deploy.py
start` and the brief it writes ("Deploy to the house" below); no "Restart
Director?" unless a capability changed (then the owner reboots the
controller from System Manager). The first install of the driver is not an
update: it adds the device beside AWOL's own and follows the cutover of
[`composer-checklist.md`](composer-checklist.md) section H (the v1
contract's section 9.2), which disarms AWOL's device before this one is
tested. Neither is the first install of 2.0 where 1.0 runs: it adds a
device of `awol_ltv3500.c4z` beside the 1.0 device and follows section J
of the same checklist (the 2.0 contract's §7), which disarms the 1.0
device before the new one is armed and deletes it at the end. Never
right-click ▸ Update Driver a 1.0 device with `awol_ltv3500.c4z`. Read:

1. `Driver Version` on every device of this driver = the build (a value
   ending in `-dev` is a development build, not the release); `Debug Mode`
   reads Off (a dev-loop session often leaves it On, and Director keeps the
   value through the release install).
2. The Properties page: no development-only rows (those between the
   `DEV-ONLY` markers of `driver.xml`, `Dev Server` among them); the rows of
   composer-checklist step 7, in that order (`Find And Follow Address`,
   `Power On Delay (s)`, `Input Switch Delay (s)` and `Power-On Timing` after
   `Inputs`); after an update, `MAC Address`
   still the learned one and `Projector Address` unchanged.
3. The Actions tab: the five actions of section 0, in that order.
4. The Documentation tab opens, shows the manual and ends with the
   changelog.
5. The Lua tab of the device during the install: no `[ERROR]` line.
6. Connections and programming: every binding and every programming line
   that names the device are still there after the update in place, and
   the update sent the projector nothing (it does not change; `Last Action`
   `<hh:mm> Updated to build <N>; projector …`).

## 3. The owner, on the remote, the Navigator and the projector

With the room free:

1. Power on and off from a Navigator, from a Control4 remote and from
   programming, then three cycles of a source pick and Room Off with random
   pauses (the v1 contract's AC9, composer-checklist steps 12 to 14): each
   lands the first time, `Last Action` shows each landed, and the screen
   agrees with what Control4 shows.
2. The input after a power-on, the Home key and back to the source, and
   the keys of the `Send Key` list from the Navigator and the remote
   (composer-checklist steps 17 and 18): each key accepted once, the menu
   moving once per press.
3. The projector's own remote: power off, power on and an input change
   each show in Control4 (composer-checklist steps 21 to 23), and the
   driver switches nothing back.
4. The receiver's sources and volume still work as before (composer-checklist
   step 20): the projector driver does not take them over.
5. The two delays and the timing row on the real chain (composer-checklist
   steps 39 to 41): `Power On Delay (s)` 15 shows the time Control4 is told
   and nothing else waits; the cutover's three cycles' `Power-On Timing`
   rows go into the issue as extra samples of PTH2's rule (v1 V41).

## 4. After a projector firmware update

A projector on plain TCP has no certificate to pin, so the Hue project's
after-upgrade pinning check has no counterpart here. What a projector
firmware update can break instead: AWOL's updates have been reported to
reset the projector to its factory settings, which would switch PJLink off,
empty its remote IP and password, and perhaps switch Wake-on-LAN off (the
research notes in `docs/research/`; that the switches go off is assumed
until seen). Once per new firmware, before a build is called good on it:

1. Before anyone touches the projector, the device's rows
   (composer-checklist step 28): with PJLink switched off by the update,
   the `Attention` PJLink switched-off item and the event Needs Attention,
   the projector shown on, never merely off (the firmware is read over
   PJLink, so a reset cannot be told from PJLink switched off until PJLink
   answers again); with PJLink on, `Projector` shows the new firmware, and
   a reset adds the settings-reset item.
2. The projector's menu, read and put back by the owner: PJLink on, its
   remote IP the controller, no password unless the owner set one,
   Wake-on-LAN, Default Source, CEC off, the sleep timer off (the
   Documentation tab's section 2). The owner's hands, or a photo of the
   menu.
3. Once PJLink answers again, `Projector` shows the new firmware (and,
   after a reset, `Attention` the settings-reset item until the menu is
   put back); Test Connection reports the new firmware, and `Attention`
   reads `None` once PJLink answers and a datagram arrives.
4. Section 3 on the new firmware, power on from the projector's off state
   first; then section 1 if the firmware changed anything the fake
   projector models (its profile is updated first,
   [`fake-projector-design.md`](fake-projector-design.md) section 8.5).
5. The firmware build and the result go into the build's issue and
   [`status.md`](status.md).

## 5. After a controller OS upgrade

Once per new controller OS version, before a build is called good on it:

1. `Driver Version` shows the build, not `<N>: needs controller OS 3.3.0 or
   later`.
2. The controller-side checks of the v1 contract's section 11.5 again,
   with the throwaway probe `awol_probe_net` in a scratch room (deleted
   afterwards): K14 (a `C4:CreateTCPClient` write, a read and a close, and
   the `OnError` codes), K9 (a driver can listen on UDP 4352 and a datagram
   arrives), K15 (MD5 among the controller's digests) and K16 (Wake-on-LAN
   and the PJLink search reach the VM).
3. K3b and K3d (a driver's `SetBindingAddress` on an addressed and on an
   empty binding, and whether `GetDeviceMAC` follows the write) on both
   probe shapes, `awol_probe_net` and `awol_probe_tv`: only then is the new
   OS version added to `MEASURED_OS` (a one-line change, address-follow
   AF24). Until then the driver on that OS searches and offers, and moves
   the address only on a click.
4. Sections 1 to 3 on the new OS.
5. The OS version and the result go into the build's issue and
   [`status.md`](status.md).

A build passes when every line reads as expected; anything else becomes an
issue naming the build number ([`status.md`](status.md) "Open" points at
it), and the release waits.

## Naming

- **Versions and tags.** A release is a version `X.Y`, tagged `vX.Y`,
  published as a GitHub release titled `X.Y "<codename>"` with the Release
  workflow's assets: every package of the manifest (from 2.0
  `awol_ltv3500.c4z`; 1.0 shipped `awol_projector.c4z`), `SHA256SUMS.txt`, `manifest.json` and the
  provenance in two forms ("How a release is cut" below). A later build of
  the same version is cut by running the workflow with that version again:
  it moves the tag and replaces the attached files. When a new version
  number starts is the owner's decision. A prerelease is `X.Y-beta.N`,
  whose tag never moves ("Prerelease" below).
- **Codenames.** Each X.Y has a codename, kept by every build and beta of
  that X.Y, in [`.github/codenames.json`](../.github/codenames.json), and a
  public blurb, one line that opens the notes of every build of the X.Y and
  says what the name means, in
  [`.github/codename-notes.json`](../.github/codename-notes.json). Both are
  added in one pull request before the first build of the X.Y, its first
  prerelease included. Both files start as `{}`: the Release workflow
  refuses every version whose X.Y they do not name, so nothing is released
  before 1.0 has its name and blurb.
- **Build numbers.** The driver file carries the build number, the commit
  count, as `Driver Version` (Control4 needs an integer there; a dev build
  shows `<N>-dev`); it is named in the release's `manifest.json`, in the
  release notes (step 4 below) and in `deploy/house.yaml` (`build:`). The
  README names no build and links to the Releases and Environments pages,
  and [`status.md`](status.md) names the build it describes.

**How a release is cut** ([`.github/workflows/release.yml`](../.github/workflows/release.yml);
contract [`cicd-gitops-design.md`](cicd-gitops-design.md), section 5):

1. Merge the code into `main`. Nothing is edited for the release itself.
2. Start the Release workflow: on the repository's Actions page, **Release ▸
   Run workflow**, enter the version (`1.0`, `1.1`, ...). The workflow
   builds `main`'s head and, once the packages are built and attested, tags
   it `v<version>` itself, force-moving an existing tag, in the same run (a
   run that fails earlier leaves the tag where it was). Pushing the tag by
   hand (`git tag -f -a vX.Y -m "X.Y" <commit on main>`, `git push --force
   origin vX.Y`) starts the same build; a tag that is not on `main` is
   refused.
3. The workflow's tag job checks the tag; its test job lints and tests with
   the pinned luarocks tools; its build job, on a fresh runner where no rock
   was installed, builds with read-only access and the pinned packager; its
   publish job, which runs no third-party code, checks what the build job
   handed over, compares every packaged file with the commit, signs the
   provenance and attaches to the release of the tag, creating it when
   missing, with the title and notes written from `CHANGELOG.md` (step 4):
   every package of `manifest.json`, `SHA256SUMS.txt`, `manifest.json` (tag,
   version, build, commit, build time, each package's sha256 and size),
   `attestations.sigstore.json`, the signed build provenance, and
   `awol-drivers.intoto.jsonl`, the same provenance as in-toto JSON lines.
   A run for a moved tag replaces every file.
4. The release's title and notes come from [`CHANGELOG.md`](../CHANGELOG.md)
   on every run ([`changelog-design.md`](changelog-design.md)): before
   dispatching, make sure its `## Unreleased` entry lists what this build
   changes (a run with an empty entry fails in the build job, before
   anything is published), and for the first build of a new X.Y that its
   codename and blurb are in the two codename files (the workflow's first
   job refuses a run without them, before anything is built). Before the
   first
   release, read the "What you get" and "Requirements" of
   [`.github/release-notes.md`](../.github/release-notes.md) against the
   driver and the v1 contract (the scaffold wrote them before either
   existed) and add the OS and Composer versions section 2 passed on. Check
   the release page: five assets with one package, the title `<version>
   "<codename>"`, the notes' first heading with this build and the blurb as
   their first paragraph. After the release, the desired-state pull request
   also runs `python3 tools/changelog.py stamp --version X.Y --build N
   --date YYYY-MM-DD`, so `CHANGELOG.md` names the build that was
   published, and the Documentation tab ends with the same list.
5. Nothing is built on the VM for an install: the house gets these same
   files, downloaded from the release by `tools/deploy.py start` (next
   section).

## Deploy to the house

The house installation is run from the repository (contract
[`cicd-gitops-design.md`](cicd-gitops-design.md), sections 6 and 7):
[`deploy/house.yaml`](../deploy/house.yaml) is the desired state, a GitHub
Deployment on the environment `house` is the observed state, and the
Composer click stays with the Windows session and is never automatic, since
the controller has no install API. Until the first install the file says
`release: none` and `build: none` (the house runs AWOL's own driver), and
with no Deployment recorded that is no drift: the drift workflow opens no
issue. After a release exists:

1. **Say what the house should run.** A pull request edits
   `deploy/house.yaml`: `release:` to the tag, `build:` to the release's
   build number (from its `manifest.json`), `drivers:` to exactly the
   packages of that manifest, `debug_mode: Off`. CI's `house` check
   validates the file offline (`python3 tools/deploy.py validate`;
   `validate --online` also compares `build:` and `drivers:` with the
   release's `manifest.json`); merge the pull request.
2. **The drift issue appears.** On the merge the drift workflow
   (`.github/workflows/drift.yml`) compares the file with the newest
   successful deployment and opens one issue labelled `deploy`, `Deploy
   vX.Y (build N) to the house`, or updates the one already open; it never
   opens a second. Add it to the project board by hand (`gh project
   item-add 4 --owner corytron --url <issue url>`); the workflow's token
   cannot.
3. **Prepare and record the intent.** On the VM, `python3 tools/deploy.py
   start`, with `--note "changes <capabilities>: the owner reboots the
   controller from System Manager after the install"` when the build changes
   a `driver.xml` `<capabilities>` block, and `--supersede` when an earlier
   deployment is still in progress. It downloads `manifest.json`,
   `SHA256SUMS.txt` and every package the manifest names from the release
   into `build/release/<tag>/`, verifies every sha256 against both files;
   that the manifest names this tag, says `dev: false`, and carries the
   file's build and the tag's commit; that the tag's commit is on `main`
   (GitHub's compare of the commit with `main`); and that each package's
   provenance attestation verifies with `gh attestation verify <file>
   --repo corytron/c4-awolvision-driver --signer-workflow
   corytron/c4-awolvision-driver/.github/workflows/release.yml
   --source-digest <commit> --deny-self-hosted-runners --format json`, its
   certificate naming `refs/heads/main` or `refs/tags/<tag>` and the tag's
   commit, so the Release workflow and nothing else signed it, from that
   commit and nothing older. It then creates the Deployment with status
   `in_progress` and writes `build/release/<tag>/BRIEF.md` (which names the
   signer and the gh that checked it) and `deployment.json`. A build the
   release does not carry, a manifest whose `tag` is not this tag or whose
   `dev` is not `false`, a commit off `main`, a package without an
   attestation or whose attestation fails, and a deployment of `house`
   still in progress (without `--supersede`) are refused. The check needs
   gh 2.102.0 or newer (2.51.0 to 2.101.0 match only the start of the
   workflow path, GHSA-wjmr-j3rp-mh2g; Ubuntu's own gh has no `gh
   attestation`), and `start` refuses an older one. `--tag` names another
   release than `deploy/house.yaml`'s.
4. **Send the brief.** `BRIEF.md` goes to the Windows Composer session as it
   is ([`composer-remote.md`](composer-remote.md)): the GitHub download URL
   and sha256 of every file, the PowerShell that fetches them into
   `C:\c4-awol\drivers\<tag>\` and checks them with `Get-FileHash`, the
   Composer steps (Driver ▸ "Add or Update Driver or Agent…", every package
   at once, in place, never delete and re-add a device; "Overwrite Driver or
   Agent?" with "Current version is newer", once per package, answered Yes
   when the house runs a newer dev or feature-branch build), what to read
   back, the note, and the standing-approval sentence. It carries no LAN
   address, MAC address or serial number.
5. **What the Windows session reads back.** Every device's `Driver Version`
   equals the build (a value ending in `-dev` is a development build, not
   the release), and no `Dev Server` row; `Debug Mode` and the other
   properties `deploy/house.yaml` names match it; no `[ERROR]` line in a
   device's Lua tab during the install; and whether Composer asked "Restart
   Director?". If it did, the build changed capabilities: answering Yes
   loads nothing, the owner **reboots the controller from System Manager**
   (it runs elevated; the Windows session cannot operate it), and the
   session reads `Driver Version` again afterwards.
6. **Record the result.** `python3 tools/deploy.py done --devices <count>`
   (with `--note` for anything worth keeping) re-reads the release's
   manifest, refuses when its assets changed since `start`, sets the
   deployment to `success` and closes the deploy issue with a comment
   naming the deployment; `python3 tools/deploy.py failed --note "<what the
   session saw; which build the house still runs>"` sets it to `failure`
   and adds the note to the deploy issue, which stays open. Both read
   `build/release/<tag>/deployment.json`; `--deployment ID` names the
   deployment instead.
7. **Check.** `python3 tools/deploy.py status` exits 0 when desired and
   observed agree (3 on drift, 1 on an error), and the `house` environment
   on the
   [Environments page](https://github.com/corytron/c4-awolvision-driver/deployments/house)
   lists every install, newest first. [`status.md`](status.md) and the
   README point there rather than naming the build.

An install made any other way is recorded after the fact with `python3
tools/deploy.py record --tag vX.Y --build N --at <ISO 8601 time with
offset, such as 2026-12-20T21:04:00-05:00> --note "..."`, so that the
observed state stays true. Without `--no-manifest` that is the release's
own packages installed by hand: its manifest must carry build N. A build
the release does not carry (a `--dev` build for the dev loop, a
feature-branch build for a hardware test; served by
`tools/serve_install.py`) takes `--no-manifest`, or `--build N-dev` as its
device shows it, and `--commit <sha>` names its commit (before the first
release, `--commit` without `--tag`): it is recorded as a development build
with no package hash, whatever its build number, and `status` and the drift
run show the house off its desired state until a release is installed
again (`CLAUDE.md`, Deploy).

## Prerelease

A prerelease puts a build in a tester's hands, or on the house, before the
release that carries it (contract [`prerelease-design.md`](prerelease-design.md)).
It is built, checked, attested and published as a release is ("How a
release is cut" above), from `main` only. What differs:

1. **Version and tag.** `X.Y-beta.N`: `X.Y` is the version still to come,
   later than every version in `CHANGELOG.md`, and `N` counts from 1, a new
   number for every build a tester gets. Start the Release workflow with
   that version (Release ▸ Run workflow ▸ `1.0-beta.1`): it tags `main`'s
   head `v1.0-beta.1`. The tag never moves, so a version whose tag exists
   fails before anything is built; take the next `N`. A prerelease carries
   its X.Y's codename and blurb; a new X.Y needs both in the codename files
   first, or the workflow refuses it. A prerelease may come before the first
   release, as `1.0-beta.N`: its notes then follow no release, and they
   send a tester back to AWOL's own driver rather than to release files
   ([`prerelease-design.md`](prerelease-design.md#7-a-prerelease-before-the-first-release)).
2. **Changelog.** Nothing changes in `CHANGELOG.md`: the notes come from the
   same `## Unreleased` entry, which holds everything since the last
   release, and a prerelease is never stamped (`changelog.py stamp` refuses
   one); the release lists it all later. An empty `Unreleased` fails the
   run, as for a release.
3. **What GitHub shows.** The release is marked Pre-release and never
   Latest, so `releases/latest` and the README's download links keep serving
   the release (before 1.0 they have none to serve). Check the title,
   `1.0 beta 1 "<codename>" (build N)`, the Pre-release mark, and the
   assets: every package, `SHA256SUMS.txt`, `manifest.json` and the two
   provenance files. The notes come from
   [`.github/prerelease-notes.md`](../.github/prerelease-notes.md): the
   blurb of its X.Y, what it is, the release it follows (or that there is
   none yet), the changes, how to install, how to go back, where to report,
   how to verify, the license.
4. **Feedback.** The tester gets the release page's link. Reports come
   through the "Beta feedback" issue form
   ([`.github/ISSUE_TEMPLATE/beta-feedback.yml`](../.github/ISSUE_TEMPLATE/beta-feedback.yml),
   label `beta-feedback`); feedback that arrives another way is filed with
   the same form, with "Reported another way" filled in. A fix is an
   ordinary pull request, then the next beta number.
5. **The house**, when it runs the prerelease too: a desired-state pull
   request sets `deploy/house.yaml` to it (`release: v1.0-beta.1`, its
   build, and `drivers:` exactly the packages of its `manifest.json`), then
   "Deploy to the house" above runs as for a release: the drift issue reads
   `Deploy v1.0-beta.1 (build N) to the house`, and the brief says it is a
   prerelease. Going back to the release is another desired-state pull
   request; before 1.0 the way back is the migration contract's return to
   AWOL's own driver, which the Windows session does.
6. **The release.** When testing is done, cut `X.Y` itself ("How a release
   is cut"): its notes carry the same `Unreleased` entry, and its
   desired-state pull request stamps `CHANGELOG.md`.

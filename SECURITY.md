# Security policy

This is a personal project for one Control4 home, offered as is under the
Apache License 2.0. Security reports are welcome all the same and are
handled in good faith, on a best-effort basis.

## Supported versions

Only the **latest release** on the
[Releases page](https://github.com/corytron/c4-awolvision-driver/releases)
is supported: the package attached to it, identified by the build number it
shows as **Driver Version** in Composer. Older builds get no fixes; update
in place through Composer's *Add or Update Driver or Agent...*
([README, Updating](README.md#updating)). From release 2.0 on, the package
is `awol_ltv3500.c4z`. Release 1.0's `awol_projector.c4z` is another driver
file (the `tv` proxy) and gets no further build, not even for a security
fix: a 1.0 device takes a fix by moving to `awol_ltv3500.c4z` as the
manual's chapter "Moving from 1.0" describes, since a device can never be
updated to a file of another proxy. Prereleases for testers
(`X.Y-beta.N`) are not supported versions: what you find in one goes to its
Beta feedback form, or, when it is security-sensitive, privately as below.
Development builds (`tools/build.sh --dev`) are for the developer's own test
system, carry the developer's dev-loop key, and are never supported as a
production driver; their Driver Version reads the build number followed by
`-dev`, so one can be told from the release of the same number.

## Reporting a vulnerability

Please do not open a public issue for anything security-sensitive. Use
GitHub's private vulnerability reporting on this repository (**Security >
Report a vulnerability**, or
<https://github.com/corytron/c4-awolvision-driver/security/advisories/new>).
If that is not available to you, contact the author privately through his
GitHub profile, [@corytron](https://github.com/corytron), instead of
posting details anywhere public.

Include the build number (Driver Version), the Control4 OS version, the
projector's model and firmware, what you found and how to reproduce it.
Replace your LAN addresses, MAC addresses and serial number with the
placeholders ([CONTRIBUTING.md](CONTRIBUTING.md) lists them). Never send
your PJLink password, nor a recording of a PJLink exchange made with it:
the digest in it is enough to find the password offline.

## The threat model

The v1 contract and its amendments of 2026-12-03 settle what the driver
sends and accepts, and this section follows them (release 1.0 runs on the
author's house since 2026-12-03; the 2.0 contract,
[`docs/projector-driver-design.md`](docs/projector-driver-design.md),
changes the proxy and adds read-only checks of other devices of this
driver, and nothing the driver sends to the projector). What is known from
the research that set the project up and from read-only queries of the
author's projector is what the projector itself offers.

### The projector's own protection is the network's

The AWOL Vision LTV-3500 Pro is controlled over plain TCP and UDP on the
local network. Nothing is encrypted, and the driver cannot add protection
the projector does not have:

- **PJLink, TCP 4352** (switched on in the projector's menu). Commands and
  answers travel in the clear. A PJLink password is optional: when one is
  set, the projector's greeting carries a random number, and the controller
  proves that it knows the password by sending a digest of that number and
  the password in front of its first command. The password itself never
  crosses the network, but the random number and the digest do, so anyone
  who records one exchange can try passwords offline, and nothing protects
  the commands that follow. It keeps out a casual client, not someone on
  the network. AWOL's own integration notes ask for no password at all.
- **A second control server, TCP 4660.** The projector also runs a control
  server of AWOL's own, which AWOL does not document and which the firmware
  studied so far keeps switched on. No authentication was found in that
  firmware: anyone on the network can send it commands, with or without
  this driver.
- **Wake-on-LAN.** The projector is powered on by a broadcast packet that
  carries its MAC address and no secret: anyone on the same network segment
  can wake it, and the packet tells the segment the MAC, which the
  projector also gives to anyone who sends the PJLink search.
- **UDP 4352.** The projector answers the PJLink search with its MAC
  address and sends its status messages to the address in its "remote IP"
  setting. That setting is not an access list: the projector answers other
  hosts as well.

So what someone on your network can do by talking to the projector directly
is the projector's own threat model, not this driver's. If that matters to
you, keep the projector on a network segment only the controller can reach.

### Finding and following the address

The driver can now **accept an address from the network**: the status message
the projector sends when it joins the network (a datagram on UDP 4352) or the
answer to a search the driver broadcasts on the controller's own segment. It
uses one only like this ([`docs/address-follow-design.md`](docs/address-follow-design.md)
has the full rules):

- **Following.** The driver moves its projector's address (the one on the
  Network tab) only to an address from which the projector itself announced
  the stored MAC, only while the old address has stopped answering as that
  projector, and only after it has read three standard identity strings at
  the new address (no command, no key and no PJLink digest) and seen the
  stored MAC in the controller's ARP table twice after the write. If that
  check fails it moves the address back.
- **Adopting.** A device that has never held an address takes the one
  LTV-3500 Pro that answers, only when it is the project's only device of
  this driver, only on controller software that has been checked, and
  never an address another device of this driver uses. Several answers,
  another model, a PJLink password or a second device make it offer and
  never pick.
- **The dealer wins.** An address changed under Connections ▸ Network is
  never overwritten, clearing it stops the search for good, and the setting
  **Find And Follow Address** Off removes the whole feature: no search, no
  read, no change.
- **Bounds.** A search is one broadcast on the controller's own /24, at most
  one a minute and twelve an hour; at most three candidates are read at a
  time and six checks of one address an hour; a candidate must be a private
  address in the same /24; at most three follows an hour and six a day.

**What this does not protect against, said plainly.** The checks identify
the projector; they do not authenticate it, because its MAC address is
announced in the clear (in every status message, search answer and ARP
table). A host on the same network segment that can make the controller's ARP
table show the projector's MAC at the host's own address, by setting its own
interface's MAC or by poisoning ARP, passes every check and can steer the
driver to itself, which a fixed address would not allow: it would then
receive the driver's control lines (power, input and key commands, and a
PJLink password's digest if one is set, which it could guess offline; the
digest is sent only after the confirmation). A host that imitates an
LTV-3500 Pro and answers a search while the real projector is in standby can
be adopted by a device that has no address yet, and Last Action names the
address and MAC at once. The setting **Find And Follow Address** `Off`, or a
projector on a network segment only the controller can reach, removes the
exposure; with more than one projector, switch every one on or type the
address (the manual says so). The devices of this driver in one project may
also send each other commands inside Director (sharing the one UDP port,
off until it has been checked); they are Director-internal, as the next
section explains, and a message can at worst make a device ask again or pass
on a datagram, whose consequences still go through the same checks.

### What counts already

- **The PJLink password**, once the driver supports one. A release build
  sends only the digest, only to the configured projector, and never shows
  the password back: not in a property, not in the Lua output (Debug Mode
  On included), not in `Last Action` or an error text; nor does it log a
  digest or the line that carries one. Any way to read the password, or a
  digest made with it, out of a release build is a vulnerability. How the
  password is stored on the controller is settled by the v1 contract:
  Composer shows a password property as asterisks, but that alone does not
  protect it.
- **What the driver talks to.** A release build is meant to talk to the
  projector the owner configured and nowhere else: its control ports, the
  Wake-on-LAN packets for its MAC address on the controller's own network
  segment, the projector's status messages (UDP 4352 on the controller) and,
  while it looks for or follows the projector, one search broadcast on the
  controller's own segment and three standard identity queries at each
  address that answered (never a command or a digest). Nothing goes to AWOL,
  to a cloud service or anywhere on the internet. A way to make a release
  build talk to anything else, to open a port on the controller that the
  contract does not name, or to send a command or a PJLink digest to an
  address that has not been identified counts.
- **The address on the Network tab.** The driver writes it only by the rules
  above. A way to make it move the address without the checks, take an
  address another device of this driver uses, overwrite an address the
  dealer changed or cleared, or search without the limits counts.
- **Other devices in the project.** The driver reads the project's other
  devices of this driver, of both files (`awol_ltv3500.c4z` and 1.0's
  `awol_projector.c4z`), to see a shared address or MAC, and reads its own
  device's proxy to refuse to run on a device of another type. It never
  binds, unbinds, renames, adds or changes another device, and never reads
  another device's settings. A way to make it do any of that counts.
- **What the driver accepts from the network.** Anything on the local
  network can answer at the projector's address. What the driver takes in
  is to be bounded before it is used (lengths, characters, numbers) and
  cleaned before it reaches a Composer row or the log, so that an answer
  cannot forge a log line. A crafted answer that crashes or hangs the
  driver, or that it lets through unbounded, counts.
- **What reaches the driver from inside Control4.** Control4 does not tell
  a driver which driver sent it a command, so any driver in the same
  project, or programming, can send the projector device commands, and the
  driver cannot authenticate them. The controller, and whoever can change
  its project in Composer, are inside the trust boundary. Composer's
  actions run only when they arrive as Composer sends them
  (`LUA_ACTION`); a bare command of the same name runs nothing. No command
  may read out the password or make the driver send a line of the caller's
  choosing to the projector.
- **The development loop.** Development builds (`--dev`) fetch driver code
  from a developer's machine (`tools/devserver.py`, port 8082, plain HTTP on
  the LAN) and run actions queued with `tools/devctl.py`. The controller
  acts only on bundles and command lists signed with HMAC-SHA256 under the
  developer's dev key, which never crosses the wire, and the server's admin
  token is new at every start; but each development package carries the
  key, so a development package is never handed to anyone and never
  installed as the production driver. A development or test package is
  served to the controller only for the one download of its install, from a
  temporary folder under a random path (`tools/serve_install.py`). A
  release build carries none of it: not the dev-loop module, the key, the
  development commands or the development-only parts of `driver.xml`, and
  `tools/build.sh` refuses to package a release build that still has one,
  or a call that opens Composer's Lua command window; a release build
  locks that window when it starts (`C4:AllowExecute(false)`), since
  Director leaves it open otherwise. A released package
  that carries any of it, a release build whose Lua command window runs
  code, or a way to make a release build fetch or run code from the network
  is a vulnerability.
- **Private data leaving the house.** The projector's address, MAC address
  and serial number, and any PJLink password, are the owner's. The project's
  own tooling refuses LAN addresses, MAC addresses, e-mail addresses and
  passwords written beside their name in what it posts to GitHub (`tools/gh-discussion.py`, `tools/deploy.py`), the
  screenshot tooling in what it lets out of the Windows machine
  (`tools/composer/Shots.ps1`), and the `secrets` check in the repository.
  A way past any of them counts.
- **The release packages.** A package attached to a release that was not
  built and attested by the Release workflow from `main`, or a way to make
  that workflow build from anything else, counts.

Not covered here: Control4 OS, Composer Pro and Director belong to Snap
One, and the projector's firmware, its apps and AWOL's own Control4 driver
to AWOL Vision; report problems in them there.

## What is checked automatically

Set up with the repository on 2026-12-02; [`docs/status.md`](docs/status.md)
says which of it is switched on today.

- **Secrets and private data.** Every pull request and every push to `main`
  runs `gitleaks` with the repository's rules (`.gitleaks.toml`) over the
  working tree and the git history of the commit under test; locally,
  `tools/check.sh` runs the same rules over the tree and the history of
  every local branch and tag, and fails if git tracks anything under
  `local/`, where the author keeps his private notes. A real key, token,
  private key, LAN address, MAC address, e-mail address, PJLink password or
  digest, or serial number written beside its name fails it. GitHub's
  secret scanning and push protection are on as well.
- **The Documentation tab.** Composer shows the driver's Documentation tab
  in a web view, so the `doc-tabs` check (in `tools/check.sh` and CI's
  tooling job) refuses a script, a frame, an embedded object, an `on…=`
  attribute, or a source or stylesheet that is not a relative path in it.
- **Code scanning.** GitHub's CodeQL default setup scans the Python tooling
  and the workflows on every pull request, every push to `main` and weekly,
  and OpenSSF Scorecard's findings land beside them on the Security tab.
  After each push to `main` the code scanning triage workflow waits for the
  scans of that commit and keeps one issue labelled `security`, *Code
  scanning: N open alert(s) on main*: opened when alerts appear, updated
  when the set changes, closed when none remain. It never dismisses an
  alert: the maintainer fixes each through a pull request or dismisses it
  with its reason, and checks secret scanning alerts separately, since the
  workflow's token cannot read them. CodeQL has no Lua support: the driver
  is covered by luacheck and the busted specs.
- **Pinned dependencies.** Every GitHub Action in the workflows is pinned to
  a full commit SHA. Dependabot proposes updates once a week, grouped, no
  sooner than 7 days after an upstream release (its cooldown; security
  updates are not delayed), and Dependabot security updates are on. Action
  updates merge on their own once the four required checks pass; updates of
  the Python check tools, pinned with the sha256 of every file in
  `tools/requirements-checks.txt`, are reviewed by hand. Snap One's packager
  and the luarocks tools are pinned in the workflows (a commit, exact
  versions) and moved by hand after reading their changes.
- **OpenSSF Scorecard** rates the repository's practices (pinned actions,
  branch protection, token permissions, signed releases) on every push to
  `main`, when branch protection changes, and weekly:
  <https://scorecard.dev/viewer/?uri=github.com/corytron/c4-awolvision-driver>.
- **Build provenance.** The Release workflow checks the tag, lints and tests
  in one job, and builds the package from a clean checkout in another,
  which installs none of the lint and test tools; all of them have
  read-only access. A last job, which runs no third-party code, compares
  every packaged file with the commit it was built from, then signs one
  build-provenance attestation for the package; the bundle is also attached
  to the release as `attestations.sigstore.json`, and its in-toto envelope
  as `awol-drivers.intoto.jsonl`. Verify a download with

  ```sh
  gh attestation verify awol_ltv3500.c4z --repo corytron/c4-awolvision-driver \
    --signer-workflow corytron/c4-awolvision-driver/.github/workflows/release.yml \
    --source-digest <commit> --signer-digest <commit> --deny-self-hosted-runners
  ```

  where `<commit>` is the `commit` from the release's `manifest.json`, and
  check the checksum against `SHA256SUMS.txt`. The two digests tie the
  package to the commit it was built from and to that commit's own Release
  workflow. Use GitHub CLI 2.102.0 or newer: `--signer-workflow` is what
  makes the Release workflow the only accepted signer, and older versions
  either lack it or match only the start of the workflow's path
  (GHSA-wjmr-j3rp-mh2g). `tools/deploy.py start` runs the same check before
  an install on the author's house, checks that the tag's commit is on
  `main`, and refuses a package that fails any of it. A package that fails
  either check was not built by this repository's Release workflow: do not
  install it, and report it.

## What to expect

A personal project: no service level, no bounty. The author reads reports
as soon as he can, confirms receipt, and fixes a confirmed problem in a new
build on the Releases page, with a release note saying what changed. You are
credited there if you want to be. Please allow a reasonable time before
publishing details.

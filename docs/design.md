# Design notes

**Current state:** [`status.md`](status.md) is the one page that says what
runs on the house, what the driver does now and what is open; where this
notebook and `status.md` disagree about the present, `status.md` and the
code win. This file is the engineering record: dated sections stay as
written, and where behaviour changes later a dated "Superseded (date): …"
line says so at that spot, and a "Current (date, build N): …" note marks
where the code has moved on from what a section first recorded.

On 2026-12-02 this is a skeleton: the method and the targets are written;
the sections after them are headings that the v1 research and the v1
contract fill, each with the questions it has to answer. The research notes
(in the folder `docs/research/`, starting with its `00-summary.md`) join
the repository in their own pull request after the scaffold; they hold the
first answers, each marked with how it was learned. A decision is recorded
here when the v1 contract makes it, not before.

## Method

**Status key.** **[verified]** = checked in a primary source, named at the
claim; **[verified on hardware]** = observed on the author's house (the
controller or the projector), with the date and the build or firmware;
**[assumed]** = not yet confirmed, to be tested on the controller or the
projector. The research notes mark their claims as seen on the unit, read
in the firmware, documented, or open; here the first is **[verified on
hardware]**, the next two **[verified]** with the source named, and an open
one **[assumed]**. What counts as a primary source:

- **Control4:** Snap One's DriverWorks documentation, cloned under
  `~/c4-tools/reference/` (API, Fundamentals, XML, and the proxy protocol
  with the `tv` and `projector` proxies). A claim names the file by its
  path below that folder, for example
  `docs-driverworks-api/source/includes/32_serial_network_device/_22-SendWOL.md`;
  it is never quoted, since the repository is public and the text is Snap
  One's. Snap One's public drivers count for how an API behaves in
  practice, marked as such.
- **The projector:** a command, an answer or a behaviour is verified by the
  PJLink specification (JBMIA's public documents), by what AWOL publishes
  (its PJLink sheet, IR codes and setup notes), by the firmware analysis of
  the research notes, or by a query of the projector itself (date, model
  string and firmware build named, the answer reduced to the placeholders of
  [`scaffold-design.md`](scaffold-design.md), section 2.2). A command
  nobody has verified is not used. Nothing of the specification, of AWOL's
  materials or of AWOL's own Control4 driver is copied: they are cited, by
  document and section.
- **The house:** a measurement on the controller (OS 3.4.3, Composer Pro
  3.4.2) through the dev loop ([`dev-loop.md`](dev-loop.md)) or the Windows
  session ([`composer-remote.md`](composer-remote.md)), or on the projector,
  with the date and the build; hardware findings also go into the issue as
  comments. A query of the projector reads only, and on its PJLink port
  opens a connection, sends one line, reads the reply and closes; anything
  that changes what the projector does waits until the owner has said the
  room is free, and puts the projector back as it found it (`CLAUDE.md`).

**Dated sections.** Every section carries the date it was written. A later
finding never rewrites an earlier section in place: it adds a dated
"Superseded" or "Current" line there and its own dated section below.

**How the work gets done** (process, not architecture): every change that
can be split into parts touching disjoint files is built by parallel agents
against a contract written first, with one coordinator integrating, testing
and committing (`CLAUDE.md`, "Working with agents"); anything that acts on
its own over the life of the system starts with its lifecycle edge cases
and a decision per case (automatic, offered, or never without a click).
Testing on the controller goes through the dev loop, so a change can be
pushed, reloaded and exercised on hardware without Composer; what only
Composer can show goes to the Windows session.

## Targets (2026-12-02)

- **Controller.** OS 3.4.3 at the house, managed with Composer Pro 3.4.2;
  the driver must also work on OS 4.x and with the date-versioned Composer
  Pro releases, so it uses documented APIs only and nothing that is
  4.x-only. Which APIs the design needs, and since which OS version each
  exists, is the research's to list.
- **Minimum OS.** `driver.xml` declares a minimum OS; the scaffold's 3.3.0
  is a stand-in ([`scaffold-design.md`](scaffold-design.md), section 8)
  until the v1 contract picks the value and justifies it, and the driver
  checks it at run time. Known so far: `C4:SendWOL` is documented as
  available from 2.10.0 [verified: API docs,
  `32_serial_network_device/_22-SendWOL.md`].
- **Lua.** With `jit="1"` on its `<script>` element the driver is loaded by
  LuaJIT, which follows the Lua 5.1 language standard [verified:
  `docs-driverworks-fundamentals/source/includes/7_driverworks_and_luajit/_1-OS3LUAJIT.md`;
  the attribute in
  `docs-driverworks-xml/source/includes/15_common_xml/_71-script.md`]. No
  Lua 5.2+ features, no C modules, no `require` of anything not packaged in
  the driver; the specs run under `lua5.1` against the fake DriverWorks
  runtime (`tests/helpers/fake_c4.lua`).
- **The projector.** The AWOL Vision LTV-3500 Pro, controlled over the
  local network only, in plain TCP and UDP, with no TLS: PJLink on TCP
  4352, a second control server on TCP 4660, Wake-on-LAN for power-on, and
  UDP 4352 for the projector's own notifications, as the research reports
  them (`CLAUDE.md`, Targets) [assumed here until the v1 contract records
  them with their sources]. Control4 must keep working with the internet
  down, so nothing of the design may depend on a cloud.
- **The goal.** Every command lands the first time, and the driver knows
  whether it did (`CLAUDE.md`): the reason for the project, since AWOL's
  own driver often needs a second press.

## Driver structure (open, 2026-12-02)

To be filled by the v1 research and contract. Questions:

- The `tv` proxy or the `projector` proxy: what each offers this projector
  (`docs-driverworks-proxyprotocol/source/includes/`, the folders
  `28_tv_proxy_commands/` to `30_tv_capabilities/`,
  `17_projector_protocol_notifications/` and `18_projector_proxy_commands/`),
  what Composer and the Navigators show for each, and the proxy best
  practices (`116_proxy_and_protocol_best_practices/`). The choice cannot
  change after the first release; two skeletons compared in Composer and a
  Navigator decide it.
- One driver, one device per projector (the scaffold's `awol_projector`);
  its name, manufacturer and model texts told apart from AWOL's own driver
  in Composer's Items search.
- How a projector is added (its address in Composer) and identified (its
  MAC, learned from the projector and kept for Wake-on-LAN, never typed),
  so that a new address of the same projector is followed or reported, and
  never taken for another projector.
- The connections the driver declares (a static network connection or none)
  and what Composer shows of them.
- Replacing AWOL's own driver: a manual step in its own contract, with a
  way back; `<replaces>` is not used (`CLAUDE.md`, Scope).

## Transport (open, 2026-12-02)

To be filled by the v1 research and contract. Questions:

- Which control server is primary, TCP 4660 or PJLink on TCP 4352, and
  which is the fallback; the hardware tests that decide it.
- Which DriverWorks networking call opens and closes one connection per
  command on OS 3.x and 4.x. The candidates are documented under
  `docs-driverworks-api/source/includes/32_serial_network_device/` (among
  them `_1-CreateNetworkConnection.md`, `_23-NetConnect.md`,
  `_24-NetDisconnect.md`, `_20-SendToNetwork.md`,
  `_15-ReceivedFromNetwork.md` and `_27-OnConnectionStatusChanged.md`) and
  `14_lua_tcp_client/`; none is chosen yet, and what each does on the
  controller is [assumed] until read and measured.
- One command in flight: how each command waits for the projector's reply,
  its timeout, the one retry, and what the driver does when a reply never
  comes.
- Power-on from the projector's off states: Wake-on-LAN through
  `C4:SendWOL`, the wait for the control port, then the input; and power-off
  by the standby that Wake-on-LAN can undo. The standby matrix (what
  answers in each off state, what Wake-on-LAN wakes, how long each takes)
  is the hardware tests'.
- The projector's UDP 4352 notifications: whether a driver can listen on
  that port on the controller, and what it receives.
- Authentication: a PJLink password, when the projector has one (the
  house's has none), and the trust boundaries of a plain-TCP protocol on
  the LAN ([`SECURITY.md`](../SECURITY.md)).
- Living beside AWOL's own driver during the move, since the projector's
  PJLink server takes one client at a time.

## State model (open, 2026-12-02)

To be filled by the v1 research and contract. Questions:

- The one state the driver keeps per projector: power (off, booting, on,
  shutting down, unknown), the input, laser blank, the picture mode; and
  where each value comes from: the projector's own answer, or a command the
  driver sent and the projector has not yet confirmed.
- How the driver knows whether a command landed, and how it shows it in
  Composer and to programming.
- Commands that arrive while the projector boots or shuts down: queued or
  refused, and with which reason.
- What the projector reports by itself and what is polled, how often, and
  what the projector tolerates.
- What the proxy is told and when (its notifications), so that the
  Navigators and programming follow the projector.
- The projector offline, an address change, a PJLink password set, a
  firmware update that resets the projector's settings, a projector
  replaced or reset: what the driver sees of each and what it shows in
  Composer; each of them decided per case (automatic, offered, or never
  without a click) in an edge-case note first.

# Changelog

Every release of the AWOL Vision LTV-3500 Pro driver for Control4
(`awol_projector.c4z` in 1.0, `awol_ltv3500.c4z` from 2.0 on), newest
first, with what changed since the release
before it, written for the people who install and use it. A version X.Y is
the GitHub release tagged `vX.Y` and has its own name, which every build of
it keeps; the release notes say what the name means. A version can be
published as several builds: the build number is the commit count of the
released commit and the Driver Version that Composer shows for the device,
and a newer build of a version replaces the files of its release. Unreleased
collects what the next release changes. Prereleases for testers
(X.Y-beta.N), development builds and builds installed only for tests are not
listed; what a prerelease brought is in the release that follows it.

## Unreleased

### Changed
- Status says when a power-off is waiting for the projector:
  "On, HDMI 1; Off awaits PJLink", or "Turning off; projector not
  ready" (#124).
- Another power-off during that wait starts its time limit again, since
  you asked again (#124).
- A power-off that was still waiting when the driver or Director restarted
  is recorded in Last Action as dropped. It is not sent after the restart,
  because it could turn the projector on (#124).

### Fixed
- An update of the driver could record "On: not sent in time" for a
  power-on nobody had asked for. Two possible causes are fixed: the driver
  no longer saves a power-on that is over at once, and a power-off always
  clears a saved one (#127).
- After a Director restart while the projector was at another address,
  Powered On no longer fires when it answers again, if it was on all along
  and announced its new address after the restart, less than ten minutes
  before (#102).
- With Follow Address Off, the "Now at ...? Follow is Off" notice for a
  projector that moved could vanish a few seconds after it came, and the
  projector then showed Off while it was on. The notice now stays until the
  address changes, the projector answers at its old address again, or ten
  minutes pass, and the log says why it went (#94). After those ten
  minutes a projector still silent at its old address shows Off, as before
  (#133).
- Find Projector no longer makes that notice disappear, and a projector that
  is silent after a search found it at another address shows Not Answering
  instead of Off, for the same ten minutes (#102).
- Turning Follow Address Off, or typing or clearing the address, now also
  ends at once a search the driver started by itself. Before, it could keep
  reading a projector that was still starting for up to 90 seconds (#79).

## 2.2 "Spider", build 137 (2026-12-14)

### Fixed
- A power-off that comes while the projector's PJLink port has stalled
  (it can take connections and answer no one for a few minutes after a
  quick off and on) now waits, up to 10 minutes, and is sent as soon as
  the projector answers again. Before, it was dropped and the projector
  stayed on (#55).
- A power-off soon after a power-on now waits up to 5 minutes, instead of
  90 seconds, for the projector's second control port, which can take
  that long to open after a start (#55).
- A power-off sent exactly 3 seconds after the projector's last answer
  could expire unsent in the driver's own queue and fail; the timing
  edge is closed (#55).
- Attention no longer blames another client for a stalled PJLink port:
  it reads "PJLink held: other client or stalled".

## 2.2 "Spider", build 126 (2026-12-13)

### Fixed
- The sockets of attempts to reach a projector that is off are now freed as
  soon as the controller is done with them. Build 116 freed them only
  slowly, and not at all for PJLink, so they still built up, about half as
  fast as before (#110).

## 2.2 "Spider", build 116 (2026-12-13)

### Fixed
- With the projector off, the driver left one network socket open on the
  controller for every attempt to reach it (about one a minute). After about
  three days the controller ran out, and every network driver on it stopped
  working until the controller was restarted. Each attempt now closes its
  socket once the controller is done with it (#110).

## 2.1 "Owl", build 104 (2026-12-09)

### Changed
- A projector that moves to a new address the driver does not follow by
  itself (Follow Address Off, for example) is no longer reported Off, or
  Turned Off Outside Control4, while it is still on: Power State reads Not
  Answering, Control4 is not told the projector is off, and Use This Address
  brings it back to On with no power event (#95).

## 2.0 "Rachael", build 90 (2026-12-08)

### Added
- Navigators, the Control4 app and Halo remotes show the driver's own picture
  of the projector instead of a stock symbol: a crisp, symmetric low-poly
  drawing of the LTV-3500 Pro in two tones of dark grey, drawn for each size
  Control4 asks for (70 to 1024 pixels); choose File ▸ Refresh Navigators
  after adding the device (#40, #50).
- A device counts a 1.0 device in the project as a device of the same
  driver: Attention reads "1.0 device N runs it too: clear one" (with that
  device's number, and its room where it fits) when the 1.0 device has the
  same address on its Network tab and Control4 reports that address (a 1.0
  device is matched by its address only). Status and Attention call a 1.0
  device "1.0 device N" wherever they name one. The driver only reports
  this and never changes the other device (#42, #48).
- A device made by another file, such as a 1.0 device updated with the new
  file by mistake, sends nothing to the projector, and Attention names the
  file it was made with and the way back (#42).
- At every start, and each time Follow Address changes, the Lua log says
  which of the driver's automatic address changes are on and whether this
  controller's software is one they were checked on, for example
  `address: automatic writes: follow on, adopt on, controller OS <version> measured`
  (`off` and `not measured` where that is so): the line to read when a move
  of the projector was not followed (#77).

### Changed
- Following was tested with the real projector: a projector whose address
  is changed by hand while it is on is followed within about 15 seconds
  without ever showing Off, and one that moved while in standby is followed
  during the next Control4 power-on, which then lands in about 50 seconds.
  The Documentation tab's "Not yet checked" says what was shown (#77).
- The driver is now a projector in Control4: a new file, `awol_ltv3500.c4z`,
  listed in Composer as **AWOL Vision LTV-3500 Pro Projector (community)**.
  It succeeds 1.0's `awol_projector.c4z`, a TV-type driver that gets no
  further build. Control4 never lets an update change a device's type, so a
  1.0 device moves to the new file by a new device: the Documentation tab's
  new chapter "Moving from 1.0" gives the steps, one sitting with the room
  free, and the way back. Never Update Driver a 1.0 device with the new
  file, and never delete and re-add a device to fix it. Events, commands,
  variables and conditionals keep their names, so each programming line is
  the same item on the new device; three properties have shorter names and
  the HDMI audio inputs are gone (both below). Seen at the house's move:
  adding the device to the room left the room's video end point as it was,
  so make the device the room's video end point in the room's properties, as
  the chapter says; and Navigators, the Control4 app and Halo remotes list
  the projector in the room's Watch list with its own picture (#42, #40).
- The driver now sets and follows the projector's address by itself on
  controller OS 3.4.3, the first controller software checked for it (1.0
  only searched and offered). Checks on a controller of that version, with
  test drivers, showed that Control4 keeps an address a driver writes on the
  Network tab and that the controller's network table (ARP) shows the
  device at the new address from its first reading. A device added with no
  address that is the project's only device of this driver takes the
  address of the one LTV-3500 Pro that answers its search; a projector that
  moves is followed, usually within about a minute while it is on, or
  during the next Control4 power-on when it moved in standby. Before each
  change the driver reads the projector at the new address, and after it
  checks in the network table that the projector's MAC is there; if not, it
  puts the old address back (a new device's is taken off again) and
  Attention reads `Not followed to 10.0.2.161: no ARP`. An address you
  type is never overwritten, clearing it stops the device, a projector is
  followed at most 3 times an hour and 6 times a day, and Follow Address Off
  turns it all off. On other controller software (OS 4.x, another 3.x) the
  driver searches and offers: click Use This Address, or type the address
  under Connections ▸ Network (#77).
- A projector that moved to a new address while in standby is followed
  during the next Control4 power-on without waiting for the driver's
  search: when it announces itself at its new address while it boots, the
  driver tries it there again after 10, 30 and 90 seconds instead of giving
  up while its control port is not yet open, so in the driver's tests the
  power-on lands about a minute after the press instead of close to its
  2-minute limit (#77).
- After two follows in a row that the controller's network table could not
  confirm, the driver stops changing the address by itself until it
  restarts (a Director restart, a controller reboot or a driver update), so
  that it never keeps writing an address it cannot check. When the
  projector then shows up at another address, Attention reads
  `Now at 10.0.2.161? ARP failed`, and Use This Address still works (#77).
- Clearing the address on the Network tab stops the device in every case,
  also right after the driver has set a new device's address and is still
  checking it: Projector Address reads `none (stopped)` until you type an
  address. Type it rather than running Find Projector and clicking Use This
  Address: an address the driver writes after a clear works, but is missing
  from project backups made afterwards (#77).
- A held key is one press on the projector device, never a repeat:
  Control4's projector type documents how a hold starts but not how it
  ends. On the house, Navigators and Halo remotes offered no arrow keys for
  the projector device, so whether Control4 sends a projector the end of a
  hold was never seen, and holding to scroll a menu is not offered (#42).
- UDP 4352, where the projector's status messages arrive: a device with no
  address leaves the port to a device of this driver that has one, when
  Control4 reports that device's address; a device takes it as soon as it
  gets an address; and a device that could not take it tries again after 2,
  10 and 60 seconds and then every minute, no longer every hour. After a move
  from 1.0, the new device listens within about a minute of the 1.0 device's
  deletion (9 seconds on the house). Until then, while the new device cannot take the port and
  another device of this driver is in the project, Control Ports ends
  "UDP held" and Attention "UDP 4352 held by 1.0 device N?" (naming the
  first of those devices); while the new device also has no address and
  Follow Address is On, Status reads "No address: type it (see Attention)".
  Where Control4 reports the 1.0 device's address (it did not on the first
  controller moved), a new device with no address leaves the port to it
  instead: Control Ports ends "UDP left", Status, while Follow Address is
  On, "UDP left to 1.0 device N: type IP", and Attention says nothing of the
  port. Once the new device has
  an address and the 1.0 device still holds the port, Control Ports and
  Attention read as in the first case (#42, #48, #52).
- The device's icon in Composer is redrawn in the style of its Navigator
  picture: a crisp, symmetric low-poly figure in two tones of dark grey (#50).
- Every property value the driver writes is at most 40 characters, so it
  shows whole in a Composer window 1280 pixels wide, whose value field holds
  about 41 (fewer in capitals): Status, Last Action, Attention, Control
  Ports, Power-On Timing, Inputs, Projector, MAC Address, Found Projectors
  and the other rows are short and are no longer cut off. Each row says
  what happened, why and what to do in short words, for example Control
  Ports "PJLink ok, 4660 ok, UDP listen", Projector "LTV-3500Pro · fw
  20250506", MAC Address "00:00:5e:00:53:01 ARP 2026-12-03", Inputs "HDMI 2:
  AV Receiver · 3 free" (short labels H1, H2, H3 and AV when two or more
  inputs are connected), Power-On Timing "21:02 C4 up 31s ready 41s HDMI 2
  42s" and Last Action "21:02 On: landed in 46 s, HDMI 2"; the reasons at
  the end of a Last Action line are at most 20 characters ("PJLink in
  use"). A name the driver shows (a connected device's, a room's, a model)
  is cut to fit with "…", shorter when it is in capitals. Found Projectors
  and Attention keep as many items as fit and count the rest ("+2 more"),
  and Attention with several items names them by short titles ("PJLink held
  · Wake-on-LAN failed"). The moment Control4 is told the projector is on
  moved from Status to Power-On Timing ("told"). The Documentation tab has a
  table of the short words and says what each text means and what to do;
  the Lua log has the full detail (times, device numbers, the whole firmware
  string, every port, every Attention item) each time a row changes (#55,
  #61).
- Three properties have shorter names, so that they show whole in
  Composer's label column: 1.0's MAC Address Override is MAC Override, Find
  And Follow Address is Follow Address, and Input Switch Delay (s) is Input
  Delay (s). When moving a 1.0 device, type its values into the new names.
  A device of 2.0 beta 1, 2 or 3 updated in place keeps what was typed: at
  its first start the driver copies each value set under an old name into
  the new one, once, and logs it ("properties: carried …"), as the house's
  MAC Override showed. The old names stay in the driver, hidden, and are
  kept holding the same values, so that one of those betas installed again
  shows what was set last (not tried on a controller); a value set under a
  new name always wins (#61).
- The HDMI inputs HDMI 1, HDMI 2 and HDMI 3 are listed once in Composer's
  Connections, as video inputs: an HDMI input carries the picture and the
  sound in one cable, as Control4's own example of a TV driver declares
  it, so there are no separate HDMI audio inputs of the same names (1.0
  and the first four 2.0 betas had them). AV In keeps its stereo audio
  input, and the outputs and the room connection are unchanged. Connect a
  source's HDMI output to the projector's HDMI input only. When moving
  from 1.0, an audio connection into one of the 1.0 device's HDMI audio
  inputs has no counterpart on the new device: move the HDMI output only.
  A device of 2.0 beta 1 to 4 updated in place loses the three inputs and
  any connection made to them, which Control4 advises against for an
  update; read the device's Connections before updating, and afterwards
  connect such a source's HDMI output to the HDMI input of the same name.
  That update changes the driver's capabilities, so reboot the controller
  from System Manager once after it (Composer's "Restart Director?" is not
  enough), then choose File ▸ Refresh Navigators; a device of beta 5 needs
  neither. On the house, Composer listed the three inputs until that
  reboot; after it they were gone and every other connection kept its
  binding. A source pick or programming line that still names one of the
  old HDMI audio inputs selects that HDMI input (#68).

### Fixed
- A projector the driver follows to a new address is no longer reported Off
  for a moment when Composer puts the old address back during the follow:
  the driver now treats the silence at the old address as out of date in
  that case too, and Off is sent only once the projector really stops
  answering (#78).
- Attention no longer reads "PJLink held by another client" while the
  projector is only starting: it is raised only when PJLink is still busy
  after the driver's second rest, about a minute later (Status still says
  "(PJLink busy)"). A connection still being opened to a projector in
  standby is no longer taken for a held port, so the log no longer warns
  every two minutes that a connection of the driver's own may still have
  been open; such a cancelled connection is logged at debug, and one that
  completes after all gets the harmless query and is closed at once, and is
  still counted as possibly open, so the next busy answer retries once
  before it blames another system. A refusal or a silent connect (standby,
  a boot) starts the count of rests again, so a rest from an earlier wake
  never raises the Attention at the next one (#55, #61).
- Attention no longer reads "Set PJLink remote IP to …" after a power-off
  Control4 sent: only two changes from one input to another, seen by reads
  while the projector was on and not announced by it, raise it (#61).
- The picture blank: a power-on no longer logs a warning when the picture
  was already shown, and when PJLink was busy at the end of a power-on, the
  check that unblanks a picture left blanked waits for PJLink, at most 2
  minutes, and runs once, instead of being dropped; any power command
  received meanwhile cancels it, and it checks again just before it sets
  the picture (#55, #61).
- After a power-on the projector's only PJLink session could stay busy
  until the driver restarted; the driver then reported that another system
  held the port, and inputs failed with "connection refused". It has not
  happened since: from beta 3 on, the house saw no lasting hold. The cause
  was never measured, and the check on the controller that would have
  shown it was dropped. It is assumed to be a connection the driver gave up
  on while it waited for the projector's greeting, closed with nothing
  written on it, which the controller may keep open, so that the projector
  greets it later and waits for its line for ever. The driver no longer
  depends on how the controller closes such a connection: before it gives
  up on one it writes a harmless status query on it (`%1CLSS ?`), so the
  projector, as its firmware reads, answers and closes it itself. Every PJLink connection the driver closes, once it is open,
  carries a line first, the command or that query (except one the
  projector refuses at once with PJLINK ERRA, where it waits for no line), and is closed so that
  the line goes out before the close; a connection whose greeting the driver
  does not answer with its command gets the query too: one that asks for a
  password the driver does not send there (a projector with a password set
  refuses the query and closes), and one greeted at an address the driver
  has since moved away from, where nothing else is sent. As a safety net
  the driver keeps at most one PJLink connection per host (per projector
  address) at a time, ends each one on its answer, on an error or at a hard
  time limit, and before it reports the port busy or held by another system
  it looks for connections of its own that it closed with nothing on them,
  closes them again and tries once more (#55).
- The log line that records what Control4 reports of another device's
  Network page prints only the field names Control4 documents; any other
  name, which could be a room's or a device's, is printed as its length
  only (#52).
- Composer's driver search tags the driver **IP**, as it does other network
  drivers (#43).
- From a Room Off until the off lands, Power State reads only Turning Off and
  then Off. An Off that arrives while a power-on is still under way, or soon
  after one has landed, no longer makes Power State alternate between Turning
  Off and On. An Off that cancels a power-on after the Wake-on-LAN went out
  turns the projector off once it can take the standby, by the usual standby
  and OK, and is not reported as turned on outside Control4. An off from a
  projector that is on still lands in about 20 seconds. The standby goes
  through the projector's second control port, which in a power-on opens 15
  seconds or more after the projector first answers, so an Off during a
  power-on, or just after one, goes once that port is open and lands about
  20 seconds after that (#47).
- Opening the device in Composer no longer writes "Not supported: choose an
  input" into Last Action: Composer asks for a default input naming no input
  each time it loads the device's page, and the driver now only logs that, so
  Last Action keeps the real last action (#48).
- The Inputs row follows a change of connections in Composer: it is read
  again when Control4 announces the change and each time Composer opens the
  device's page, and otherwise at the driver's next look at the projector
  once the last read is a minute old, instead of at the next power-on: within
  about a minute and a half while the projector is on, about two minutes
  while it is off (in standby too: the driver still looks every minute), and
  up to about five minutes while it is not answering (#48, #52).

### Known limits
- The driver sets and follows the projector's address by itself only on
  controller OS 3.4.3, the software the checks ran on; on OS 4.x or another
  3.x it searches and offers, and you click Use This Address or type the
  address under Connections ▸ Network. The search reaches only the
  controller's own network segment, and finds a projector only while it is
  on with PJLink switched on. A DHCP reservation for the projector is still
  recommended: it spares the minute or so in which Control4 cannot reach a
  moved projector, and the cases the driver does not follow by itself
  (#25, #77).
- So far the controller's side of finding and following was checked with
  test drivers only. Following a real move of the projector, Find Projector
  and Use This Address with the projector answering have run in the
  driver's tests and not yet on a controller, and a new device setting its
  address by itself has been shown only by the test drivers and the
  driver's own tests (#77).
- Not yet checked: whether an address the driver wrote stays through a
  Director restart or a controller reboot, and whether a project backup
  keeps an address the driver wrote into a new device's connection that
  never had one. Seen with test drivers: an address a driver writes into a
  connection whose address was cleared on the Network tab works at once but
  is missing from project backups made afterwards, while one written over a
  typed address is kept. Use This Address writes the address the same way,
  so after clearing an address, type the new one on the Network tab rather
  than clicking Use This Address (#77).
- With two projectors on one controller, only the device that listens on
  UDP port 4352 searches for its projector and follows it: type each
  device's address, or its projector's wired MAC in MAC Override, and
  reserve both addresses in the router (#77).
- After the projector is replaced, a MAC typed in MAC Override still names
  the old unit: change it to the new unit's wired MAC, or clear it, as well
  as running Use This Projector, which otherwise says it landed while the
  driver goes on waking and checking the old unit (#77).
- No volume or mute in Control4: the projector's volume steps stay switched
  off, since the Composer checks of its audio paths have not run. AV In's
  audio input, Optical Out and HDMI 2 eARC Out are in Connections but have
  not been tried; let the room's receiver or soundbar own the sound (#26).
- Power On Delay (s) holds back only the message that tells Control4 the
  projector is on. Whether Control4 waits for that message before it powers
  the room's other devices, and whether a Room Off sent meanwhile still
  reaches them, has not been measured: keep it at 0 unless you have watched
  what it does in your room, and sequence the room with programming on
  Powered On instead (#24).
- Of the projector's menu keys, Settings, Back, Home and OK have been seen
  working; Up, Down, Left, Right and Menu are sent the same way and have not
  been seen. HDMI 3 and AV In are selected by the codes the projector's
  firmware gives them, not yet checked on a projector (#10).
- Run so far only on controller OS 3.4.3, managed with Composer Pro 3.4.2;
  OS 4.x has not been tried (#2).

## 1.0 "Deckard", build 40 (2026-12-03)

### Added
- The driver, `awol_projector.c4z`, controls an AWOL Vision LTV-3500 Pro over
  the local network: it speaks the PJLink protocol on the projector's port
  4352, uses the projector's second control port (4660), wakes it with
  Wake-on-LAN, and never needs the internet. Add the device to the
  projector's room; the driver finds the projector's address by itself when
  it can, or you type it under Connections ▸ Network, and the Documentation
  tab says what to switch on in the projector's menu first (#10).
- Every command lands the first time and says so: one command at a time,
  each on its own short connection, and Last Action shows whether it
  landed, was accepted, failed, was refused or was cancelled by a later
  one, with the reason (#10).
- Power on by Wake-on-LAN, then the input Control4 asked for, read back
  from the projector; power off by the standby of the remote's power key,
  sent once and confirmed when the projector stops answering. Power State
  shows Waking, Starting and Turning Off while they last, and commands sent
  meanwhile wait their turn (#10).
- A quick power-off: the standby raises the projector's own power-off dialog,
  which would turn the projector off by itself after about 23 seconds, so the
  driver presses OK on it, once (only when the projector says an Android
  screen is in front; never twice, never over PJLink), and the projector is
  off about 6 seconds after Room Off. Control4 is told it is off once the
  projector has stopped answering, about 20 seconds after Room Off (about 38
  seconds when the OK was not pressed). Last Action names the OK when it was
  pressed (#30).
- Timings measured on a real projector: it answers PJLink about 41 to 43
  seconds after the Wake-on-LAN packet and shows the receiver's picture about
  10 seconds before that. The driver looks at both of the projector's control
  ports while it waits and takes the first answer, so a power-on lands in
  about 45 to 50 seconds; it waits up to 2 minutes for the first answer, and
  sends the input a second after it instead of after a longer settling wait
  (#30).
- The inputs HDMI 1, HDMI 2, HDMI 3 and AV In, chosen by Control4's routing
  and each confirmed by reading the projector's input back; an Android
  screen in front of the picture reads as such, not as an error (#10).
- The keys of the projector's own menus (Up, Down, Left, Right, OK, Back,
  Menu, Settings, Home) from Navigators, remotes and the Send Key command,
  one at a time and never repeated, and the Picture Blank command, which
  turns the laser off and on. Settings, Back, Home and OK have been seen
  working on a real projector; Up, Down, Left, Right and Menu are sent the
  same way and still wait for that check (#10).
- The device knows its projector by its MAC address: it learns it the
  first time the projector answers, holds every command when another device
  answers at the address, and offers Use This Projector and Use Previous
  Projector; Find Projector lists the projectors on the network (#10).
- Status, Attention, Power State, Current Input, Picture, Control Ports and
  the projector's model and firmware on the Properties page; Attention says
  what to do when PJLink is switched off or held by another system, a
  password is needed, Wake-on-LAN gets no answer, or a firmware update has
  reset the projector's settings (#10).
- Ten events (Powered On, Powered Off, Turned On Outside Control4, Turned
  Off Outside Control4, Power On Failed, Power Off Failed, Input Changed,
  Command Failed, Needs Attention, Attention Cleared), five variables and
  four conditionals for programming. Changes made with the projector's own
  remote show in Control4 and are never switched back (#10).
- Power-on timing for a chain of devices that Control4 powers on together.
  Two new settings, both 0 until you change them: Power On Delay (s) holds
  back, in a power-on Control4 started, the message that tells Control4 the
  projector is on (the Power State row, the variables and the Powered On
  event never wait), and Input Switch Delay (s) adds seconds before the
  driver switches the input. A new read-only row, Power-On Timing, shows
  each stage of the last power-on with its time, so you can choose them
  (#24).
- The input after a power-on is more reliable: the driver reads the input
  first and sends nothing when the projector already shows it, switches
  only when a read says it must, repeats after every read that disagrees
  (up to 12 times in 60 seconds, no faster than every 5 seconds) and ends
  the power-on as failed, with the reason, when the projector switches
  away by itself afterwards. Setting the projector's Default Source to the
  room's input, now in the manual's setup steps, makes it land soonest
  (#24).
- The driver finds the projector's address by itself when a device is added
  with no address and it is the project's only device, and follows the
  projector when its address changes, as long as it can check that it is
  the same projector. An address changed under Connections is never
  overwritten, clearing it stops the search, and the new setting Find And
  Follow Address turns it all off. It acts by itself only on controller
  software that has been checked; elsewhere it offers. Find Projector lists
  every projector with its class, and a new action, Use This Address, sets
  the address the driver offers on your click (#25).
- The device has its own icon in Composer's tree and lists, a grey figure of
  the projector itself, in place of Control4's stock TV icon (#27).
- The Documentation tab is the manual: setting up the projector, adding it
  in Composer, the connections, every property, action and programming
  item, troubleshooting, and moving from AWOL's own driver step by step,
  with the way back (#10).

### Known limits
- No volume or mute, no picture presets or modes and no laser brightness:
  nothing on the projector reads them back, and most of its commands for
  them do nothing. Let the room's receiver or soundbar own the sound (#10).
- Volume steps and mute are built but switched off in this release: they will
  be offered only after Composer checks of the projector's audio paths, which
  have not run (#26).
- The projector cannot say it is in standby: Off means it does not answer,
  so a standby, a power cut and an unplugged cable look the same (#10).
- A projector in standby is silent, so the driver finds it only while it is
  on with PJLink switched on, and only on the controller's own network
  segment. One that moved while in standby and was then switched on with
  its own remote is found at the next power-on from Control4 or Find
  Projector. A DHCP reservation for the projector is recommended, no longer
  required (#25).
- A power-on in the first 30 seconds after a Director restart does not wake
  a projector that is off, so a power cut at night never switches it on
  (#10).

# Changelog

Every release of the AWOL Vision LTV-3500 Pro driver for Control4
(`awol_projector.c4z`), newest first, with what changed since the release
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

### Added
- A first, empty driver, `awol_projector.c4z`: it shows its Driver Version
  and a Debug Mode setting, and its Documentation tab says that it is not
  ready for use. It does not talk to a projector yet (#1).
- The driver controls an AWOL Vision LTV-3500 Pro over the local network:
  it speaks the PJLink protocol on the projector's port 4352, uses the
  projector's second control port (4660), wakes it with Wake-on-LAN, and
  never needs the internet. Add the device to the projector's room and type
  the projector's address under Connections ▸ Network; the Documentation
  tab says what to switch on in the projector's menu first (#10).
- Every command lands the first time and says so: one command at a time,
  each on its own short connection, and Last Action shows whether it
  landed, was accepted, failed, was refused or was cancelled by a later
  one, with the reason (#10).
- The device has its own icon in Composer, a pixel-art take on the film's
  Voight-Kampff machine whose eye-lens throws a projector's beam, and four
  new settings, inactive until the features behind them land: Find And
  Follow Address, Power On Delay (s), Input Switch Delay (s) and a
  read-only Power-On Timing (#10).
- Power on by Wake-on-LAN, then the input Control4 asked for, read back
  from the projector; power off by the standby of the remote's power key,
  sent once and confirmed when the projector stops answering. Power State
  shows Waking, Starting and Turning Off while they last, and commands sent
  meanwhile wait their turn (#10).
- The inputs HDMI 1, HDMI 2, HDMI 3 and AV In, chosen by Control4's routing
  and each confirmed by reading the projector's input back; an Android
  screen in front of the picture reads as such, not as an error (#10).
- The keys of the projector's own menus (Up, Down, Left, Right, OK, Back,
  Menu, Settings, Home) from Navigators, remotes and the Send Key command,
  one at a time and never repeated, and the Picture Blank command, which
  turns the laser off and on (#10).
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
- The Documentation tab is the manual: setting up the projector, adding it
  in Composer, the connections, every property, action and programming
  item, troubleshooting, and moving from AWOL's own driver step by step,
  with the way back (#10).

### Known limits
- No volume or mute, no picture presets or modes and no laser brightness:
  nothing on the projector reads them back, and most of its commands for
  them do nothing. Let the room's receiver or soundbar own the sound (#10).
- The projector cannot say it is in standby: Off means it does not answer,
  so a standby, a power cut and an unplugged cable look the same (#10).
- The driver does not follow the projector to a new address by itself; it
  says where the projector answers now. Give the projector a DHCP
  reservation (#10).
- A power-on in the first 30 seconds after a Director restart does not wake
  a projector that is off, so a power cut at night never switches it on
  (#10).

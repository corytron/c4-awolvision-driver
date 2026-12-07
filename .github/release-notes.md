## {version} "{codename}" (build {build})

{codename_note}

Released {date}.

Install every `.c4z` file of the release through Driver ▸ "Add or Update Driver or Agent…" in Composer Pro, updating every device of this driver in place (a device of 1.0 is not one of them: see below); never delete and re-add a projector device (that loses its settings and every connection and programming line that names it). When the changes below say the driver's capabilities changed, reboot the controller from System Manager afterwards: on OS 3.x, Composer's "Restart Director?" does not load them.

**A device of 1.0 is not updated by this install.** Version 1.0 was another driver file, listed in Composer as "AWOL Vision LTV-3500 Pro (community)", and its devices are TV-type devices; Control4 never lets an update change a device's type. So never Update Driver a 1.0 device with this release's file, nor a device of this driver with 1.0's. A 1.0 device moves to a new device of this driver by the steps of the Documentation tab's section 6, "Moving from 1.0": one sitting with the room free, the 1.0 device's address cleared before the new device gets it, and the 1.0 device deleted only at the end. The way back: until that deletion, clear the new device's address first, then undo the steps in reverse, the 1.0 device's address last, so that two devices never drive the projector at once; after it, load the project backup made just before it, or add a 1.0 device from the [1.0 release](https://github.com/corytron/c4-awolvision-driver/releases/tag/v1.0) and run the steps the other way round.

### New in build {build}

{this_build}

### What you get

- **AWOL Vision LTV-3500 Pro Projector (community)** driver: the AWOL Vision LTV-3500 Pro ultra-short-throw laser projector as a Control4 projector device over the local network. Power on by Wake-on-LAN and off by the projector's standby, inputs read back from the projector, its menu keys and the picture blank; **Last Action** says whether each command landed, was only accepted (a key, or an input while PJLink is unavailable), failed or was refused. What it does in detail, its properties and its actions are in the owner's manual on its Documentation tab, which also says how to replace AWOL's own Control4 driver by hand and how to move a 1.0 device to it.

The driver's Documentation tab ends with the full list of releases.

### Requirements

- A Control4 controller on OS 3.3.0 or newer, the minimum the driver declares (on an older controller its Driver Version and Status say so), managed with Composer Pro. Run so far on OS 3.4.3 only, managed with Composer Pro 3.4.2; OS 4.x and the newer date-versioned Composer Pro releases have not been tried.
- An AWOL Vision LTV-3500 Pro on the controller's network segment, preferably on wired Ethernet with a DHCP reservation; the projector settings the driver needs are listed on its Documentation tab. Run so far with the projector's firmware build 20250506. The driver talks to the projector directly: no internet access and no AWOL account are needed.

### Verify a download

```sh
sha256sum -c SHA256SUMS.txt
for f in *.c4z; do gh attestation verify "$f" --repo corytron/c4-awolvision-driver --signer-workflow corytron/c4-awolvision-driver/.github/workflows/release.yml; done
```

`gh` 2.102.0 or newer, in the folder that holds every file of the release. `manifest.json` names the build, the commit and each package's sha256.

### Earlier builds of {version}

{history}

Every release so far: [CHANGELOG.md](https://github.com/corytron/c4-awolvision-driver/blob/main/CHANGELOG.md).

### License

Apache License 2.0 (LICENSE and NOTICE travel inside each `.c4z`). AWOL Vision and PJLink are trademarks of their respective owners; Control4, Composer and DriverWorks are trademarks of Snap One, LLC. This project is not affiliated with, endorsed by or supported by AWOL Vision or Snap One.

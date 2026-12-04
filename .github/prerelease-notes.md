## {release} beta {beta} "{codename}" (build {build})

{codename_note}

**A prerelease for testing**, not a release: version {version}, built {date}, with what is coming in {release}, published so that it can be tried before it is released.
<!-- if stable -->
GitHub marks it Pre-release and never Latest, so the project's download links keep serving the stable release.
<!-- end if -->
<!-- if no stable -->
GitHub marks it Pre-release and never Latest; the project has no stable release yet.
<!-- end if -->

<!-- if stable -->
It follows the stable release [{stable}](https://github.com/corytron/c4-awolvision-driver/releases/tag/v{stable_version}). The changes below are everything since then: they are what to try.
<!-- end if -->
<!-- if no stable -->
It comes before the first release of this project: there is no stable release to compare it with, and the way back is AWOL's own Control4 driver ("Going back" below). The list below is everything the driver does so far: it is what to try.
<!-- end if -->

<!-- if stable -->
### Changes since {stable_version}
<!-- end if -->
<!-- if no stable -->
### What to try
<!-- end if -->

{this_build}

### Install

Install every `.c4z` file of this prerelease through Driver ▸ "Add or Update Driver or Agent…" in Composer Pro, updating every device of this driver in place; never delete and re-add a projector device (that loses its settings and every connection and programming line that names it). When the changes above say the driver's capabilities changed, reboot the controller from System Manager afterwards: on OS 3.x, Composer's "Restart Director?" does not load them.
<!-- if stable -->

**A device of 1.0 is not updated by this install.** Version 1.0 was another driver file, listed in Composer as "AWOL Vision LTV-3500 Pro (community)", and its devices are TV-type devices; Control4 never lets an update change a device's type. So never Update Driver a 1.0 device with this prerelease's file, nor a device of this driver with 1.0's. A 1.0 device moves to a new device of this driver by the steps of the Documentation tab's section 6, "Moving from 1.0": one sitting with the room free, the 1.0 device's address cleared before the new device gets it, and the 1.0 device deleted only at the end ("Going back" below says how to undo it).
<!-- end if -->
<!-- if no stable -->
The first time there is no device to update yet: add a projector device with this driver beside the device of AWOL's own driver for the same projector, and leave the stock device in the project with its programming disabled rather than deleted, so that the way back stays open. The driver's Documentation tab says how to move the connections and the programming over by hand, and how to keep the two devices from both controlling the projector meanwhile.
<!-- end if -->

### Going back

<!-- if stable -->
- **A device of this driver that ran a stable release of it before this prerelease** (2.0 or later): install every `.c4z` file of the [latest stable release](https://github.com/corytron/c4-awolvision-driver/releases/latest) the same way: through "Add or Update Driver or Agent…", in place, never deleting a projector device. Going back to an older build has not been tested yet, so afterwards read the projector device's properties and try power on and off and each input rather than assume. A driver that only this prerelease has is not among those files: delete its devices in Composer if you go back for good. Programming lines that use a command, an event, a variable or a condition that only this prerelease has point at nothing after going back: disable or delete them first.
- **A device added for this prerelease in the place of a 1.0 device**: 1.0 has no file of this driver to update it to, so it goes back by the way back of section 6 of the Documentation tab, "Moving from 1.0", never by Update Driver in either direction. Until the 1.0 device is deleted, clear the new device's address first, then undo the steps in reverse, the 1.0 device's address last, so that two devices never drive the projector at once. After the deletion, load the project backup made just before it, or add a 1.0 device from the [1.0 release](https://github.com/corytron/c4-awolvision-driver/releases/tag/v1.0) and run the steps the other way round. Then delete the new device, or keep it with no address. Afterwards try power on and off and each input rather than assume.
<!-- end if -->
<!-- if no stable -->
There is no stable release to go back to yet: the way back is AWOL's own Control4 driver, whose device stays in the project with its programming disabled while you test (the driver's Documentation tab says how). Move the connections back to the stock device (the video output of the receiver or source that feeds the projector, and the room's video endpoint), enable its programming again and undo anything else done to quiet it; then delete this driver's projector device, or keep it unused. Afterwards try power on and off and each input rather than assume.
<!-- end if -->

### Feedback

Report what you tried and what you saw with the [Beta feedback form](https://github.com/corytron/c4-awolvision-driver/issues/new?template=beta-feedback.yml), or tell the person who sent you this link. Replace LAN addresses, the projector's MAC address and its serial number with placeholders, and never paste a PJLink password. Report a security problem privately, as the [security policy](https://github.com/corytron/c4-awolvision-driver/security/policy) says, never in an issue.

### Verify a download

```sh
sha256sum -c SHA256SUMS.txt
for f in *.c4z; do gh attestation verify "$f" --repo corytron/c4-awolvision-driver --signer-workflow corytron/c4-awolvision-driver/.github/workflows/release.yml; done
```

`gh` 2.102.0 or newer, in the folder that holds every file of the prerelease. `manifest.json` names the build, the commit and each package's sha256.

### License

Apache License 2.0 (LICENSE and NOTICE travel inside each `.c4z`). AWOL Vision and PJLink are trademarks of their respective owners; Control4, Composer and DriverWorks are trademarks of Snap One, LLC. This project is not affiliated with, endorsed by or supported by AWOL Vision or Snap One.

# Composer checklist

What only Composer, a Navigator, a Control4 remote or the projector itself
can show, as steps for the owner and the Windows session
([`composer-remote.md`](composer-remote.md)); each step is also a brief for
that session. A **Done** line under a step says when it was checked on the
house and what it showed, in the words of that day; **Open** means it has
not been checked yet. Step numbers never change once written, because
issues and Discussions cite them. What runs on the house and what is open
overall is [`status.md`](status.md); the engineering record behind each
result is [`design.md`](design.md).

**A skeleton (2026-12-02), to be completed by the v1 contract.** No build of
this driver exists to check yet. Section A holds the steps every driver
needs; the sections after it say what the projector's steps will check, and
the v1 contract writes them as numbered steps, with the property names,
action names and exact texts to expect.

## Before you start

- **Release builds.** A release reaches the house from GitHub
  ([`release-checklist.md`](release-checklist.md#deploy-to-the-house)):
  `tools/deploy.py start` writes the brief, and the Windows session
  downloads the package of the release from its GitHub URL (checksum
  checked) and installs it (step 1). A development build goes on the house
  only when the developer asks for a test (its `Driver Version` ends in
  `-dev`), and a release replaces it afterwards.
- **Capability changes need a reboot.** If an install makes Composer ask
  "Restart Director?", answer Yes, but it does not restart Director: the
  device keeps its old capabilities until you reboot the controller from
  System Manager (Tools > System Manager; it runs elevated, so only you can
  operate it). Then choose File » Refresh Navigators. Builds that change
  only Lua or connections take effect at once. Composer has no "Restart
  Director" command of its own.
- **Logs.** A device's Lua output is in its **Lua** tab in Composer. When a
  step asks for it, set that device's `Debug Mode` to On first and back to
  Off afterwards. A release build ships nothing to the VM; a development
  build ships its log to the dev server ([`dev-loop.md`](dev-loop.md)).
- **The projector is the house's.** A step that switches it (power, input,
  a key, blanking the picture) runs only when you have said the room is
  free, and ends with the projector as it was found.
- A quoted property or result text is the exact text to expect; `<…>`
  stands for a value that varies, or for a text the v1 contract has not
  written yet. Where a step does not quote, paste what you see.

The house on 2026-12-02 ([`status.md`](status.md)): the projector on AWOL's
own Control4 driver, and nothing of this driver installed.

## A. Install and update

1. Driver » "Add or Update Driver or Agent…", select `awol_projector.c4z`
   of the release, Open. For an update, expect "Update Succeeded: Drivers or
   agents were successfully updated: awol_projector.c4z" (the text Composer
   Pro 3.4.2 shows for the owner's other drivers), and within a minute every
   device of this driver showing the new `Driver Version`; what Composer
   shows for the first install is recorded at the first install. A
   right-click "Update Driver" is only for reloading the same version
   ("Versions are equal. Do you want to overwrite…?").
   - **Open.**
2. The update is **in place**. Never delete and re-add the device: a
   re-added device has a new device id and an empty store, and its
   connections and every programming line that names it are gone. Expect
   the device's properties to read as before the update, `Debug Mode`
   unchanged.
   - **If Composer asked "Restart Director?"**: reboot the controller as
     described under "Before you start", wait until Composer has Director
     again, choose File » Refresh Navigators, then check this step again.
   - **Open.**

## To come with the v1 contract

The v1 contract numbers these steps from 3 on, under the sections below.

- **B. Adding the projector:** the device added to its room and given the
  projector's address the way the v1 contract says; the projector's
  identity read from it (model, firmware, the MAC kept for Wake-on-LAN,
  shown with the placeholders of [`scaffold-design.md`](scaffold-design.md),
  section 2.2); the name told apart from AWOL's own driver in the Items
  search.
- **C. Properties:** `Driver Version` (the build number, as on the Releases
  page) and `Debug Mode` (Off), and the status rows the v1 contract adds,
  each with its text.
- **D. Power:** on from the projector's off state and off again, from the
  Navigator and a Control4 remote: each lands the first time, the booting
  and shutting-down states show while they last, and a command during them
  is queued or refused with the reason the contract gives.
- **E. Inputs and the projector's keys:** the input, the navigation keys
  of the projector's own menus, laser blank and picture mode, as the v1
  scope lists them; the receiver's sources and volume untouched.
- **F. Changes made elsewhere:** the projector's own remote and menu: each
  change reaches Control4, and Control4 programming on the driver's events
  fires for it.
- **G. Offline, address and firmware:** the projector unplugged and back,
  a new address, a PJLink password set, a firmware update that resets the
  projector's settings: what the device reads for each, and that it is
  never taken for another projector.
- **H. Moving from AWOL's own driver:** the migration contract's steps, in
  its order: the connections and programming redone on the new device, the
  stock device kept quiet, then removed. Until that contract exists,
  nothing of the stock driver's setup is touched.

## What to paste back

For each step: the property texts as shown, what the Navigator, the remote
and the projector did, the times where asked, and the Lua output of the
device a step names (its Lua tab in Composer). When something differs from
the expectation, the exact wording matters: it tells us which code path
ran. Replace addresses, MAC addresses, the serial number and room names
with the placeholders of [`scaffold-design.md`](scaffold-design.md),
section 2.2.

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

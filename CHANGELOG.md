# Changelog

What each release adds, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[semver](https://semver.org/) as it applies to the driver itself (`src/`).
Pre-1.0, a minor bump means the driver gained features, and a patch bump
means driver fixes, or a release that changes no driver code at all
(packaging, scripts, CI or docs), even if it adds features there.
"HIL-verified" means confirmed against a real SInput device over BLE; see
[`docs/research.md`](docs/research.md) for each run.

## [Unreleased]

## [0.4.6] - 2026-12-17

### Fixed

- The gamepad, IMU and touchpad input devices now carry the HID device's
  `uniq` (over BLE, the gamepad's address), as `hid-input` and
  `hid-playstation` set it. It was unset, so `EVIOCGUNIQ` failed with
  `ENOENT` on all three, and SDL's evdev backend, which pairs a
  motion-sensor device with its gamepad by `uniq`, found no IMU: SDL apps
  on the evdev path (HIDAPI off) saw no accelerometer or gyro.
  HIL-verified on a Raspberry Pi 4 (6.18.65+rpt-rpi-v8, SDL 3.4.18).
- `scripts/release.sh` checks a `--remote` with `git remote get-url`, and
  `scripts/build-source-deb.sh` copies with `cp -R`: shellcheck 0.12
  flagged both lines.

## [0.4.5] - 2026-11-28

### Added

- `sinput-modules-<release>-dbgsym` packages, next to every module
  package whose kernel was built with debug info (so far, Ubuntu's): the
  module's debug info, under `/usr/lib/debug` where gdb and `crash` look
  for it, for tracking down a problem in the module. Built by
  `scripts/build-binary-deb.sh` and attached to releases with the module
  package. See [`docs/ubuntu.md`](docs/ubuntu.md#debug-symbols).
- "New kernel .debs" workflow: every Monday, attaches module packages
  for any new Raspberry Pi (rpi-v8) and Ubuntu 26.04/24.04 kernel to the
  newest release, so a kernel update no longer waits for a release or a
  hand-run workflow. A week with no new kernel builds nothing.
- `--resolve` for `scripts/build-rpi-debs.sh` and
  `scripts/build-ubuntu-debs.sh`: prints the exact kernel releases the
  arguments name and exits without building. Build dependencies are now
  installed only once there is something to build, so `--list` is
  faster too.
- `scripts/kernel-debs-to-build.sh`: given exact kernel releases, prints
  the ones a GitHub Release doesn't have a module package for yet.

### Changed

- Ubuntu module packages ship `sinput.ko` without its debug info: about
  15 KB instead of 470 KB. Ubuntu's kernels are built with debug info,
  which made every module built against their headers carry about 2.3 MB
  of DWARF. Raspberry Pi packages are unchanged (their kernels have none).
- The "Raspberry Pi targeted .debs" and "Ubuntu targeted .debs" workflows
  skip kernels the release already has a module package for. They resolve
  `latest`/`previous`/`first` first and check the release's assets before
  building, and a run with nothing missing ends green without building.
  A new `force` input rebuilds anyway and, with `attach`, replaces the
  attached module packages.

## [0.4.4] - 2026-11-16

### Changed

- Ubuntu module packages carry the Ubuntu version in their version and
  file name, e.g. `sinput-modules-7.0.0-43-generic_0.4.4-ubuntu26.04_amd64.deb`.
  Ubuntu 24.04's HWE kernels can have the same release name as 26.04's
  own (both have a `7.0.0-43-generic`), but they're different builds: a
  module built for one doesn't load on the other (36 of the 61 symbol
  versions sinput uses differ), and the two packages used to get the
  same file name. Raspberry Pi packages are unchanged.
- Ubuntu releases are picked by version number instead of codename: the
  "Ubuntu targeted .debs" list reads `26.04 LTS (resolute)` etc., and
  `scripts/podman-build-ubuntu-debs.sh -r` takes `24.04` (codenames still
  work).
- CI fetches `checkpatch.pl` from kernel.org, pinned to Linux v7.3, with
  retries. Downloading it from raw.githubusercontent.com failed on
  GitHub's runners, apparently rate limited.

### Added

- `docs/ubuntu.md` has a one-line install or upgrade straight from a
  GitHub release, run on the target.

## [0.4.3] - 2026-11-15

### Added

- Releases ship three module packages per target instead of one:
  - Raspberry Pi OS: the first kernel of the current series, the previous
    one and the latest (e.g. 6.18.29, 6.18.50, 6.18.60).
  - Ubuntu 26.04 and 24.04 LTS (amd64, new): the kernel each shipped with,
    the previous one and the latest (e.g. 7.0.0-14, 7.0.0-42, 7.0.0-43).
    Built on GitHub and GitLab.
  One `sinput-common` serves them all.
- `scripts/build-rpi-debs.sh` and `scripts/build-ubuntu-debs.sh` accept
  `latest`, `previous` and `first` as well as kernel releases.

### Changed

- The ad-hoc GitHub workflows are now "Raspberry Pi targeted .debs"
  (was "Extra kernel .debs") and "Ubuntu targeted .debs" (was "Ubuntu
  kernel .debs").

## [0.4.2] - 2026-11-10

### Added

- `scripts/podman-build-ubuntu-debs.sh` builds precompiled packages for an
  exact Ubuntu kernel in an `ubuntu:<codename>` podman container and copies
  them to a local directory. `-t HOST` reads the target's Ubuntu release,
  arch and running kernel over ssh and builds for that; `-H HOST` runs
  podman on another machine. `scripts/build-ubuntu-debs.sh` does the build
  inside the container, as `scripts/build-rpi-debs.sh` does for Raspberry
  Pi OS. Verified on Ubuntu 26.04 with kernel `7.0.0-43-generic`.
- A GitHub "Ubuntu kernel .debs" workflow runs the same build by hand from
  the Actions tab, for one of the three newest supported Ubuntu releases
  and any of its kernels, optionally attaching to a release.
- `docs/ubuntu.md`: building, a one-line install on the target with `apt`,
  Secure Boot, kernel upgrades and removal.

## [0.4.1] - 2026-11-10

### Fixed

- Precompiled `sinput-modules-<kernel>` packages for different kernels can
  now be installed at the same time, e.g. across a Raspberry Pi OS kernel
  upgrade. Installing a second one used to fail with `trying to overwrite
  '/etc/sinput/ids.conf'`, because every package (and `sinput-dkms`) shipped
  its own copy of the udev rule, helper script and `ids.conf`. Those now
  live in a new `sinput-common` package that the others depend on. It takes
  the files over from an installed older `sinput-dkms` or published
  `sinput-modules-6.18.50+rpt-rpi-v8`, keeping local `ids.conf` edits; an
  older ad hoc build for any other kernel has to be removed first (see
  `docs/rpi-hil.md`).

### Added

- `scripts/build-rpi-debs.sh` builds Raspberry Pi packages for any kernel
  release(s) in the Raspberry Pi archive, not just the current one. CI on
  all three platforms accepts a kernel list when run by hand, and a new
  GitHub workflow ("Extra kernel .debs") builds packages for new kernels
  from a release tag and attaches them to that release.

### Testing

- CI installs two kernels' module packages side by side with
  `sinput-common` and removes one (`scripts/test-deb-coexist.sh`).
- The CI check that `dpkg -r sinput-dkms` really unregisters the module
  from dkms could never fail (a `!`-negated command doesn't trip `set -e`);
  it now does.

## [0.4.0] - 2026-10-05

### Added

- Back paddles, power and misc 4-10 buttons are now reported instead of
  silently dropped. Paddles map to `BTN_GRIPL`/`BTN_GRIPR`/`BTN_GRIPL2`/
  `BTN_GRIPR2` (the codes `hid-steam` uses for the Steam Deck's back levers;
  `BTN_TRIGGER_HAPPY9`-`12` on kernels whose headers predate them). Power and
  misc map to `BTN_TRIGGER_HAPPY1`-`8`, deliberately not `KEY_POWER`, so a
  gamepad button can't shut the host down through systemd-logind.
- `make check` verifies that every SInput button bit is mapped exactly once.

### Fixed

- The `SInput IMU` input device now carries the HID vendor/product/version
  (it showed as `0000:0000`), so userspace can pair it with its gamepad.

### Testing

- First live module load/unload HIL run on the RPi 3B+ rig: 5 `modprobe` /
  `modprobe -r` cycles under a live BLE connection, `dmesg` clean, and first
  hardware coverage of every mapped button, all axes, IMU, touchpad, battery
  and rumble. It found the two issues fixed above.

## [0.3.0] - 2026-09-25

### Added

- Touchpad support: one input device per pad, or one shared multi-touch pad,
  depending on what the device advertises, with pad click as `BTN_LEFT`.
  HIL-verified.
- Touchpad devices are rebuilt live if a late `FEATURES` response changes
  the touchpad shape.
- Runtime VID/PID registration for DIY controllers, with no module rebuild:
  list IDs in `/etc/sinput/ids.conf` and a udev rule rebinds the device to
  `sinput`. Both `.deb` packages install it.
- Diagnostics through the kernel's dynamic debug facility: probe, raw report
  hex dumps, decoded state, touchpad reconcile decisions and every outgoing
  command.

## [0.2.2] - 2026-09-25

### Added

- IMU axes are scaled to physical units using the device's advertised
  accelerometer and gyro ranges.
- At probe, the driver checks the HID report descriptor's report sizes
  against the sizes it assumes, and logs a warning on any mismatch.
  HIL-verified: all three sizes match.

### Fixed

- `FEATURES` negotiation over BLE was unreliable because `probe()` never
  called `hid_device_io_start()` (issue #8). The request is now also retried
  rather than waited on once.

## [0.2.1] - 2026-09-23

### Added

- Rumble as a standard `FF_RUMBLE` force-feedback device. HIL-verified.
- Contact info and driver version in the module and package metadata.

## [0.2.0] - 2026-09-23

### Added

- Four player LEDs (`led_classdev`) and an RGB indicator
  (`led_classdev_multicolor`). HIL-verified. LEDs are optional: if one fails
  to register (for example on a kernel without
  `CONFIG_LEDS_CLASS_MULTICOLOR`), the controller still binds.
- GitLab release automation, matching GitHub's.

### Changed

- `sinput.c` split into one source file per subsystem.

## [0.1.3] - 2026-09-22

### Added

- Battery and charge state as a standard `power_supply` device.
  HIL-verified.

## [0.1.2] - 2026-09-22

### Fixed

- CI checks and DKMS scripts no longer hardcode the package version.

## [0.1.1] - 2026-09-22

### Added

- Button registration is gated on the device's advertised usage mask, like
  axes and IMU already were.

### Fixed

- The driver didn't bind over Bluetooth LE. Found on the first real-hardware
  run.
- Face buttons were mapped to the wrong evdev codes.
- A race with a late `FEATURES` response, and a window where a state report
  could reach a NULL input device.

## [0.1.0] - 2026-09-18

First release.

### Added

- HID driver for the SInput generic test VID/PID (`2E8A:10C6`) over USB and
  Bluetooth: `FEATURES` capability discovery with a fallback, state report
  decoding, an evdev gamepad (buttons, D-pad, sticks, triggers) and a
  separate IMU input device.
- `make check`: host-side protocol decode tests.
- Source DKMS `.deb` and precompiled Raspberry Pi 3 binary `.deb` packaging.
- CI on Gitea, GitHub and GitLab, and release tooling (`scripts/release.sh`
  plus release workflows that attach both `.deb` files).

[Unreleased]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.4.6...HEAD
[0.4.6]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.4.5...v0.4.6
[0.4.5]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.4.4...v0.4.5
[0.4.4]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.4.3...v0.4.4
[0.4.3]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.4.2...v0.4.3
[0.4.2]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.4.1...v0.4.2
[0.4.1]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.4.0...v0.4.1
[0.4.0]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.2.2...v0.3.0
[0.2.2]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.2.1...v0.2.2
[0.2.1]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.1.3...v0.2.0
[0.1.3]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.1.2...v0.1.3
[0.1.2]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/LeeNX/linux-hid-sinput/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/LeeNX/linux-hid-sinput/releases/tag/v0.1.0

# Handover

## State

- Version: `1.0.0-beta.1` (see `VERSION`). It is a pre-release.
- Production release: none. Make one only when the owner asks for it.
- Open item: test the image on a real Pi with the 1024x600 display and the Chito touchscreen.
- Open item: test the OpenWrt NetBird packages on a real router. The release workflow does not build them.

## Owner rules

1. Publish every fix or change as a pre-release version with a tag.
2. Release production only when the owner asks. Collect all pre-release notes in `releases.md`.
3. After each change, update this file, commit, and push to `main`.
4. Use GitHub-hosted runners while the repository is public. Use self-hosted runners if it is private.
5. Reply in English, in Simplified Technical English. Answer first, then reason, then steps. Maximum 15 lines.

## Release steps

1. Change `VERSION`, for example to `1.0.0-beta.2`.
2. Add a `## vVERSION (date)` section to `releases.md`. The workflow uses it as release notes.
3. Update this file. Commit and push to `main`.
4. `.github/workflows/release.yml` builds and tests the image. Then it creates the tag and the release.

The workflow does nothing if the tag of `VERSION` exists. Claude cloud sessions cannot push tags, so the workflow makes them.
A version with a hyphen becomes a pre-release. A version without a hyphen becomes the latest production release.

## Files

| Path | Function |
| --- | --- |
| `build.sh` | Builds the image. Needs root, x86-64 and `qemu-user-static`. |
| `config.env` | Pins the OS image and the Flutter version with SHA-256. |
| `boot/` | Lines for `config.txt` and `cmdline.txt`, and the `user-data` file. |
| `rootfs/` | Files copied into the image: service, udev, modprobe, GTK. |
| `tools/` | Make the 1024x600 EDID and the transparent cursor. |
| `app/` | Demo Flutter application. Keep `app/linux` when you replace the application. |
| `openwrt/netbird/` | NetBird and LuCI packages for OpenWrt 21.02. Independent of the Pi image. See its `README.md`. |
| `tests/check_image.sh` | Checks the image contents. |
| `tests/boot_qemu.sh` | Boots a copy, records the screen, and sends two-finger touch. |

## Design decisions

- **Embedder:** the official Flutter GTK engine runs in `cage` (a Wayland kiosk on KMS). `flutter-pi` was not used, because the first build host could not download its engine binaries.
- **Build:** Dart compiles on x86-64. The ARM64 `gen_snapshot` runs through QEMU. The C++ runner compiles in an overlay, so the compiler packages do not enter the image.
- **Dark boot:** the console is `tty3`, which is not visible. `getty@tty1` and `userconfig` are masked.
- **Fast start:** `kiosk.service` and `seatd.service` do not wait for cloud-init or the network. An application must accept a late network.
- **Display:** the kernel loads a fixed EDID for both HDMI ports. The panel EDID is ignored. HDMI-A-1 is always on.
- **Touch:** the exact USB IDs are not known. The rule uses the device name. The kernel driver is `hid-multitouch`.
- **Undervoltage:** `avoid_warnings=1` and a block on `raspberrypi_hwmon`. `vcgencmd get_throttled` still shows the true state.

## Limits of the QEMU test

- It uses the Debian kernel and a virtio GPU, not the Pi kernel and `vc4`.
- It cannot test the firmware stage: rainbow screen, warning symbol, bootloader logo.
- `rpi-eeprom-update.service` fails in QEMU, because there is no Pi EEPROM.

## If the real hardware fails

- No picture: remove the `drm.edid_firmware=...` item from `cmdline.txt`, then try again.
- No touch: run `lsusb` and `sudo libinput list-devices` (package `libinput-tools`). Then correct `90-chito-touch.rules`.
- Application log: run `journalctl -b -u kiosk`.

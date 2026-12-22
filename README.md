# Raspberry-Pi-Flutter

This repository builds a Raspberry Pi OS Lite image that shows one Flutter application on a 1024x600 HDMI display.

| Item | Value |
| --- | --- |
| Operating system | Raspberry Pi OS Lite 64-bit, Debian 13 (trixie), 2026-12-18 |
| Boards | Pi 3, Pi 4, Pi 5, Zero 2 W |
| Flutter | 3.50.4, release mode |
| Display path | Flutter, `cage`, KMS, HDMI. There is no desktop and no X server. |
| Touch | Chito.Electronics I2CTouch (USB HID) |

## Install

1. Download the `.img.xz` file from [Releases](../../releases).
2. Write the file to an SD card with Raspberry Pi Imager. Select **Use custom**.
3. To enable login, edit `user-data` on the `bootfs` partition before the first boot.
4. Connect the display to the first HDMI port. Connect the touch USB cable.
5. Apply power.

The image has no password, and SSH is off until you edit `user-data`.

## Use your own application

1. Replace `app/lib`, `app/pubspec.yaml` and your asset folders.
2. Keep `app/linux`. It contains the full-screen setting.
3. Put the build packages of your plugins in `APP_BUILD_PACKAGES`.
4. Add the runtime packages of your plugins to the `apt-get` line in `build.sh`.
5. Run `sudo ./build.sh`. The image goes to `out/`.

The build host must be x86-64 Linux with `qemu-user-static` and `binfmt_misc`.

## Undervoltage

The image hides the warning. It does not correct the power supply.
Low voltage can still slow the Pi or damage SD card data.
Run `vcgencmd get_throttled` to read the true state.

## Pi 4 and Pi 5 bootloader screen

The bootloader is in the board, not in the image. It can show a logo if the SD card does not start.
To hide it, run `sudo rpi-eeprom-config --edit` on the Pi and add `DISABLE_HDMI=1`.

## Tests

```bash
sudo tests/check_image.sh out/IMAGE.img
```

```bash
sudo tests/boot_qemu.sh out/IMAGE.img boot-test
```

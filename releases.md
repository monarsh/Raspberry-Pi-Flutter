# Releases

Versions follow Semantic Versioning. A production release collects the changes of its pre-releases.

# Production releases

There is no production release yet.

# Pre-releases

## v1.0.0-beta.1 (2026-12-22)

- Add an image build from Raspberry Pi OS Lite 64-bit, 2026-12-18 (Debian 13 trixie).
- Start one Flutter 3.50.4 application on HDMI at 1024x600. There is no desktop.
- Support the Chito.Electronics I2CTouch USB touchscreen.
- Hide the undervoltage symbol and block the undervoltage message.
- Remove the rainbow screen, the Raspberry Pi logo, the boot text and the cursor.
- Keep the screen black until the application draws its first frame.
- Add a demo application that shows each touch.

Known limits:

- QEMU tests pass. A test on a real Raspberry Pi with the real display and touchscreen is not done.
- The image has no password, and SSH is off. Edit `user-data` before the first boot to enable login.

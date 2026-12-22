#!/usr/bin/env bash
# Check the contents of a built image. Usage: sudo tests/check_image.sh IMAGE
set -uo pipefail
IMG=$1
TMP=$(mktemp -d)
trap 'umount "$TMP/root" 2>/dev/null; rm -rf "$TMP/"{boot.fat,config.txt,cmdline.txt,user-data}; rmdir "$TMP/root" "$TMP"' EXIT
mkdir "$TMP/root"
start() { parted -sm "$IMG" unit B print | awk -F: -v n="$1" '$1==n{print $2+0}'; }
b=$(start 1); r=$(start 2)
dd if="$IMG" of="$TMP/boot.fat" bs=4M iflag=skip_bytes,count_bytes skip="$b" count=$((r - b)) status=none
mcopy -n -i "$TMP/boot.fat" ::config.txt ::cmdline.txt ::user-data "$TMP/"
mount -o "ro,noload,loop,offset=$r" "$IMG" "$TMP/root" || exit 1
R=$TMP/root
failed=0
check() { local name=$1; shift; if "$@"; then echo "ok    $name"; else echo "FAIL  $name"; failed=1; fi; }
has() { grep -qE -- "$2" "$1"; }
not() { ! "$@"; }
check "base is Debian trixie" has "$R/etc/os-release" 'VERSION_CODENAME=trixie'
check "no desktop or X server" not test -e "$R/usr/bin/Xorg" -o -e "$R/usr/bin/labwc" -o -e "$R/usr/sbin/lightdm"
check "vc4 KMS driver" has "$TMP/config.txt" '^dtoverlay=vc4-kms-v3d'
check "no rainbow splash" has "$TMP/config.txt" '^disable_splash=1'
check "no warning symbols" has "$TMP/config.txt" '^avoid_warnings=1'
check "undervoltage driver blocked" has "$R/etc/modprobe.d/kiosk.conf" '^blacklist raspberrypi_hwmon'
check "cmdline is one line" test "$(wc -l < "$TMP/cmdline.txt")" = 1
check "no console on tty1" not has "$TMP/cmdline.txt" 'console=tty1'
check "messages go to hidden tty3" has "$TMP/cmdline.txt" 'console=tty3'
check "no kernel logo" has "$TMP/cmdline.txt" 'logo\.nologo'
check "no cursor" has "$TMP/cmdline.txt" 'vt\.global_cursor_default=0'
check "1024x600 mode" has "$TMP/cmdline.txt" 'video=HDMI-A-1:1024x600M@60D'
check "EDID present" test "$(stat -c %s "$R/usr/lib/firmware/edid/1024x600.bin")" = 256
check "login prompt masked" test "$(readlink "$R/etc/systemd/system/getty@tty1.service")" = /dev/null
check "user dialog masked" test "$(readlink "$R/etc/systemd/system/userconfig.service")" = /dev/null
check "kiosk enabled" test -L "$R/etc/systemd/system/multi-user.target.wants/kiosk.service"
check "seatd enabled" test -L "$R/etc/systemd/system/multi-user.target.wants/seatd.service"
check "kiosk user in input group" has "$R/etc/group" '^input:.*kiosk'
check "touch module present" test -n "$(find "$R/lib/modules/" -name 'hid-multitouch.ko*' -print -quit)"
check "touch rule present" test -f "$R/etc/udev/rules.d/90-chito-touch.rules"
app=$(readlink "$R/opt/flutter-app/app")
check "app is ARM64" has <(file "$R/opt/flutter-app/$app") 'aarch64'
check "app code is AOT ARM64" has <(file "$R/opt/flutter-app/lib/libapp.so") 'aarch64'
check "first boot is pending" has "$R/etc/machine-id" '^uninitialized$'
check "no SSH host keys" test -z "$(ls "$R"/etc/ssh/ssh_host_* 2>/dev/null)"
check "no unlocked password" test -z "$(awk -F: '$2 ~ /^\$/ || $2 == ""' "$R/etc/shadow")"
check "no build files" not test -e "$R/usr/sbin/policy-rc.d" -o -e "$R/etc/build-ca.crt" -o -e "$R/etc/apt/apt.conf.d/99build" -o -e "$R/usr/include/gtk-3.0"
exit $failed

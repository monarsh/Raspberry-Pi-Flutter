#!/usr/bin/env bash
# Boot a copy of the image in QEMU and record the screen from power-on.
# Usage: sudo tests/boot_qemu.sh IMAGE RESULT_DIR [SECONDS]
# QEMU has no Raspberry Pi GPU. The copy uses the Debian kernel and a virtio GPU.
set -euo pipefail
HERE=$(dirname "$(readlink -f "$0")")
IMG=$1; OUT=$(mkdir -p "$2" && readlink -f "$2"); LIMIT=${3:-300}
TMP=$(mktemp -d "$OUT/tmp.XXXXXX")
QEMU=
cleanup() {
  set +e
  [ -n "$QEMU" ] && kill "$QEMU" 2>/dev/null
  for p in "$TMP/root/dev" "$TMP/root/proc" "$TMP/root"; do mountpoint -q "$p" && umount "$p"; done
  grep -q " $TMP/" /proc/mounts || rm -rf "$TMP"
}
trap cleanup EXIT
start() { parted -sm "$IMG" unit B print | awk -F: -v n="$1" '$1==n{print $2+0}'; }
at=$(start 2); boot_at=$(start 1)
cp --sparse=always "$IMG" "$TMP/disk.img"
dd if="$IMG" of="$TMP/boot.fat" bs=4M iflag=skip_bytes,count_bytes skip="$boot_at" count=$((at - boot_at)) status=none
mtype -i "$TMP/boot.fat" ::cmdline.txt > "$TMP/cmdline.txt"
mkdir "$TMP/root"; R=$TMP/root
mount -o "loop,offset=$at" "$TMP/disk.img" "$R"
mount -t proc proc "$R/proc"; mount --bind /dev "$R/dev"
rm -f "$R/etc/resolv.conf"; cat /etc/resolv.conf > "$R/etc/resolv.conf"
echo 'MODULES=most' > "$R/etc/initramfs-tools/conf.d/test"
{ [ -z "${HTTPS_PROXY:-}" ] || echo "Acquire::https::Proxy \"$HTTPS_PROXY\";"
  [ -z "${SSL_CERT_FILE:-}" ] || { cp "$SSL_CERT_FILE" "$R/etc/ca.crt"; echo 'Acquire::https::CAInfo "/etc/ca.crt";'; }
} > "$R/etc/apt/apt.conf.d/99test"
printf '#!/bin/sh\nexit 101\n' > "$R/usr/sbin/policy-rc.d"; chmod +x "$R/usr/sbin/policy-rc.d"
run() { chroot "$R" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin DEBIAN_FRONTEND=noninteractive "$@"; }
sed -i 's|http://|https://|' "$R"/etc/apt/sources.list.d/*.sources
{ run apt-get -qq update
  run apt-get -qq install -y --no-install-recommends linux-image-arm64; } > "$OUT/apt.log" 2>&1
cp "$R"/boot/vmlinuz-*-arm64 "$TMP/kernel"
cp "$R"/boot/initrd.img-*-arm64 "$TMP/initrd"
cp "$HERE/fake_touch.py" "$R/opt/fake_touch.py"
mkdir -p "$R/etc/systemd/system/kiosk.service.d"
printf '[Service]\nEnvironment=WLR_RENDERER_ALLOW_SOFTWARE=1\n' > "$R/etc/systemd/system/kiosk.service.d/qemu.conf"
cat > "$R/etc/systemd/system/test-touch.service" <<'U'
[Unit]
After=kiosk.service
[Service]
ExecStartPre=/usr/sbin/modprobe uhid
ExecStart=/usr/bin/python3 /opt/fake_touch.py
[Install]
WantedBy=multi-user.target
U
cat > "$R/etc/systemd/system/test-log.service" <<'U'
[Unit]
DefaultDependencies=no
After=systemd-journald.service
[Service]
ExecStart=/bin/sh -c 'journalctl -b -f -n all -o short-monotonic > /dev/ttyAMA0'
[Install]
WantedBy=sysinit.target
U
cat > "$R/etc/systemd/system/test-state.service" <<'U'
[Unit]
After=multi-user.target
[Service]
Type=oneshot
ExecStart=/bin/sh -c 'sleep 15; (echo "@@ STATE"; systemctl --failed --no-legend; for d in /sys/class/input/event*; do echo "INPUT $(cat $d/device/name)"; udevadm info -q property $d | grep ID_INPUT; done; echo "MODE $(cat /sys/class/drm/card*-*/modes | tr "\\n" " ")"; df -h /; cat /sys/class/tty/tty0/active; echo "@@ END") > /dev/ttyAMA0'
[Install]
WantedBy=graphical.target multi-user.target
U
run systemctl enable test-touch test-log test-state >/dev/null 2>&1
sync; umount "$R/dev" "$R/proc" "$R"
truncate -s +1G "$TMP/disk.img"

# QEMU names its connector Virtual-1. Use it to test the EDID file too.
cmdline=$(sed 's/HDMI-A-1/Virtual-1/g' "$TMP/cmdline.txt")
qemu-system-aarch64 -M virt -cpu cortex-a72 -smp 4 -m 2048 -accel tcg,thread=multi \
  -kernel "$TMP/kernel" -initrd "$TMP/initrd" -append "$cmdline" \
  -drive "file=$TMP/disk.img,format=raw,if=virtio,cache=unsafe" \
  -device virtio-gpu-pci,xres=1024,yres=600 -device virtio-tablet-pci \
  -display none -serial "file:$OUT/serial.log" -monitor "unix:$TMP/mon,server,nowait" \
  -nic none > "$OUT/qemu.log" 2>&1 &
QEMU=$!
rm -f "$OUT"/frame-*.ppm
begin=$SECONDS
while [ $((SECONDS - begin)) -lt "$LIMIT" ] && kill -0 "$QEMU" 2>/dev/null; do
  t=$(printf %04d $((SECONDS - begin)))
  echo "screendump $OUT/frame-$t.ppm" | socat - "unix-connect:$TMP/mon" >/dev/null 2>&1 || true
  grep -q '@@ END' "$OUT/serial.log" 2>/dev/null && [ -z "${stop:-}" ] && stop=1 && LIMIT=$((SECONDS - begin + 6))
  sleep 1
done
python3 "$HERE/check_frames.py" "$OUT"

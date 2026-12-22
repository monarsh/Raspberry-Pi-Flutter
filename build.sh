#!/usr/bin/env bash
# Build the kiosk image. Run as root on an x86-64 Linux host.
# Usage: sudo ./build.sh
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
REPO=$PWD
# shellcheck source=config.env
source config.env
VERSION=$(<VERSION)
CACHE=${CACHE:-$REPO/work}
OUT=$REPO/out
NAME=raspberry-pi-flutter-v$VERSION
[ "$(id -u)" = 0 ] || { echo "Run as root." >&2; exit 1; }
[ "$(uname -m)" = x86_64 ] || { echo "Use an x86-64 host." >&2; exit 1; }
for tool in curl xz parted resize2fs e2fsck mcopy zerofree python3 unzip git; do
  command -v "$tool" >/dev/null || { echo "Missing tool: $tool" >&2; exit 1; }
done
grep -qs enabled /proc/sys/fs/binfmt_misc/qemu-aarch64 ||
  { echo "Install qemu-user-static and enable binfmt_misc." >&2; exit 1; }
step() { printf '\n== %s\n' "$*"; }

mkdir -p "$CACHE" "$OUT"
TMP=$(mktemp -d "$CACHE/build.XXXXXX")
ROOT=$TMP/root
BUILDER=$TMP/builder
cleanup() {
  set +e
  for point in "$BUILDER/src" "$BUILDER"/{dev,proc} "$BUILDER" "$ROOT"/{dev,proc} "$ROOT"; do
    mountpoint -q "$point" && umount "$point"
  done
  # Do not delete through a mount that is still active.
  grep -q " $TMP/" /proc/mounts || rm -rf "$TMP"
}
trap cleanup EXIT

fetch() { # url sha256 file
  [ -f "$3" ] || { curl -fL --retry 3 -sS -o "$3.part" "$1" && mv "$3.part" "$3"; }
  echo "$2  $3" | sha256sum -c --quiet
}
in_chroot() { # root command...
  local dir=$1; shift
  chroot "$dir" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root \
    LC_ALL=C DEBIAN_FRONTEND=noninteractive "$@"
}

step "Download the OS and Flutter $FLUTTER_VERSION"
fetch "$OS_URL" "$OS_SHA256" "$CACHE/${OS_URL##*/}" &
fetch "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_$FLUTTER_VERSION-stable.tar.xz" \
  "$FLUTTER_SHA256" "$CACHE/flutter-$FLUTTER_VERSION.tar.xz" &
wait -n; wait -n
SDK=$CACHE/flutter-$FLUTTER_VERSION
if [ ! -e "$SDK/.ready" ]; then
  rm -rf "$SDK"; mkdir -p "$SDK"
  tar xJf "$CACHE/flutter-$FLUTTER_VERSION.tar.xz" -C "$SDK" --strip-components=1
  # A x86-64 SDK has no ARM64 engine. Add the official one.
  engine=$(<"$SDK/bin/internal/engine.version")
  url=https://storage.googleapis.com/flutter_infra_release/flutter/$engine
  for pair in linux-arm64/artifacts.zip:linux-arm64 \
              linux-arm64-release/linux-arm64-flutter-gtk.zip:linux-arm64-release; do
    curl -fL --retry 3 -sS -o "$SDK/engine.zip" "$url/${pair%%:*}"
    unzip -qo "$SDK/engine.zip" -d "$SDK/bin/cache/artifacts/engine/${pair##*:}"
  done
  rm "$SDK/engine.zip"
  touch "$SDK/.ready"
fi

step "Prepare the image"
IMG=$TMP/$NAME.img
xz -dcT0 "$CACHE/${OS_URL##*/}" > "$IMG"
truncate -s "+${EXTRA_MB}M" "$IMG"
parted -s "$IMG" resizepart 2 100%
start() { parted -sm "$IMG" unit B print | awk -F: -v n="$1" '$1==n{print $2+0}'; }
BOOT_AT=$(start 1); ROOT_AT=$(start 2)
# Work on the root filesystem as a separate file, so no loop partitions are necessary.
dd if="$IMG" of="$TMP/root.ext4" bs=4M iflag=skip_bytes skip="$ROOT_AT" conv=sparse status=none
e2fsck -fp "$TMP/root.ext4" >/dev/null || [ $? -le 1 ]
resize2fs "$TMP/root.ext4" >/dev/null 2>&1
mkdir "$ROOT"
mount -o loop "$TMP/root.ext4" "$ROOT"
mount -t proc proc "$ROOT/proc"
mount --bind /dev "$ROOT/dev"

step "Install runtime packages"
mv "$ROOT/etc/resolv.conf" "$TMP/resolv.conf.orig" 2>/dev/null || true
cat /etc/resolv.conf > "$ROOT/etc/resolv.conf"
# Do not start services in the chroot.
printf '#!/bin/sh\nexit 101\n' > "$ROOT/usr/sbin/policy-rc.d"
chmod +x "$ROOT/usr/sbin/policy-rc.d"
# Pass the proxy of the build host to apt, if there is one.
APT_CONF=$ROOT/etc/apt/apt.conf.d/99build
echo 'Acquire::Retries "3";' > "$APT_CONF"
if [ -n "${HTTPS_PROXY:-}" ]; then
  echo "Acquire::https::Proxy \"$HTTPS_PROXY\";" >> "$APT_CONF"
fi
if [ -n "${SSL_CERT_FILE:-}" ]; then
  cp "$SSL_CERT_FILE" "$ROOT/etc/build-ca.crt"
  echo 'Acquire::https::CAInfo "/etc/build-ca.crt";' >> "$APT_CONF"
fi
# Use HTTPS during the build. The stock source files come back at the end.
cp -a "$ROOT/etc/apt/sources.list.d" "$TMP/sources.orig"
sed -i 's|http://|https://|' "$ROOT"/etc/apt/sources.list.d/*.sources
in_chroot "$ROOT" apt-get -qq update
in_chroot "$ROOT" apt-get -qq install -y --no-install-recommends \
  cage seatd libgtk-3-0t64 libgl1-mesa-dri libegl1 libgles2 fonts-roboto-unhinted fonts-dejavu-core \
  > "$TMP/apt.log" 2>&1 || { tail -30 "$TMP/apt.log"; exit 1; }

step "Compile the Dart code"
export PATH=$SDK/bin:$PATH CI=true PUB_CACHE=$CACHE/pub-cache
git config --global --get-all safe.directory | grep -qxF "$SDK" ||
  git config --global --add safe.directory "$SDK"
APP=$TMP/app
mkdir "$APP"
tar c -C app --exclude=./build --exclude=./.dart_tool --exclude=./linux/flutter/ephemeral . | tar x -C "$APP"
( cd "$APP"
  flutter config --no-analytics --enable-linux-desktop >/dev/null
  flutter pub get
  # The ARM64 gen_snapshot runs through QEMU with the libraries of the image.
  QEMU_LD_PREFIX=$ROOT flutter assemble --no-version-check --output=build \
    -dTargetPlatform=linux-arm64 -dBuildMode=release -dTargetFile=lib/main.dart \
    -dTreeShakeIcons=true release_bundle_linux-arm64_assets )

step "Compile the Linux runner"
# The overlay keeps the compiler out of the image.
mkdir -p "$TMP"/upper "$TMP"/overlay "$BUILDER"
mount -t overlay overlay -o "lowerdir=$ROOT,upperdir=$TMP/upper,workdir=$TMP/overlay" "$BUILDER"
mount -t proc proc "$BUILDER/proc"
mount --bind /dev "$BUILDER/dev"
# shellcheck disable=SC2086
in_chroot "$BUILDER" apt-get -qq install -y --no-install-recommends \
  g++ cmake ninja-build pkg-config libgtk-3-dev ${APP_BUILD_PACKAGES:-} \
  > "$TMP/apt-builder.log" 2>&1 || { tail -30 "$TMP/apt-builder.log"; exit 1; }
mkdir "$BUILDER/src"
mount --bind "$APP" "$BUILDER/src"
# CMake calls the Flutter tool. The Dart step is complete, so use an empty tool.
mkdir -p "$APP/.stub/packages/flutter_tools/bin"
printf '#!/bin/sh\nexit 0\n' > "$APP/.stub/packages/flutter_tools/bin/tool_backend.sh"
chmod +x "$APP/.stub/packages/flutter_tools/bin/tool_backend.sh"
app_version=$(sed -n 's/^version: *//p' "$APP/pubspec.yaml")
app_name=${app_version%%+*}
IFS=. read -r major minor patch <<< "${app_name%%-*}"
cat > "$APP/linux/flutter/ephemeral/generated_config.cmake" <<CMAKE
file(TO_CMAKE_PATH "/src/.stub" FLUTTER_ROOT)
file(TO_CMAKE_PATH "/src" PROJECT_DIR)
set(FLUTTER_VERSION "${app_version:-0.0.0}")
set(FLUTTER_VERSION_MAJOR ${major:-0})
set(FLUTTER_VERSION_MINOR ${minor:-0})
set(FLUTTER_VERSION_PATCH ${patch:-0})
set(FLUTTER_VERSION_BUILD 0)
list(APPEND FLUTTER_TOOL_ENVIRONMENT "PROJECT_DIR=/src")
CMAKE
mkdir -p "$APP/build/native_assets/linux"
in_chroot "$BUILDER" cmake -S /src/linux -B /src/build/arm64 -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DFLUTTER_TARGET_PLATFORM=linux-arm64
in_chroot "$BUILDER" cmake --build /src/build/arm64 --target install

step "Configure the system"
binary=$(sed -n 's/^set(BINARY_NAME "\(.*\)")/\1/p' "$APP/linux/CMakeLists.txt")
mkdir -p "$ROOT/opt/flutter-app"
cp -r "$APP/build/arm64/bundle/." "$ROOT/opt/flutter-app/"
ln -sfn "$binary" "$ROOT/opt/flutter-app/app"
cp -r --no-preserve=ownership rootfs/. "$ROOT/"
mkdir -p "$ROOT/usr/lib/firmware/edid"
python3 tools/make_edid.py "$ROOT/usr/lib/firmware/edid/1024x600.bin"
python3 tools/make_blank_cursor.py "$ROOT/usr/share/icons/blank"
in_chroot "$ROOT" useradd --system --user-group --home-dir /var/lib/kiosk --create-home \
  --shell /usr/sbin/nologin --groups video,render,input,audio kiosk
in_chroot "$ROOT" systemctl enable seatd.service kiosk.service
# These units draw text on the screen.
in_chroot "$ROOT" systemctl mask getty@tty1.service userconfig.service
echo "$VERSION" > "$ROOT/etc/kiosk-version"

step "Edit the boot partition"
dd if="$IMG" of="$TMP/boot.fat" bs=4M iflag=skip_bytes,count_bytes skip="$BOOT_AT" count=$((ROOT_AT - BOOT_AT)) status=none
mcopy -n -i "$TMP/boot.fat" ::config.txt ::cmdline.txt "$TMP/"
cat boot/config.append.txt >> "$TMP/config.txt"
{ sed 's/ *console=tty1//' "$TMP/cmdline.txt" | tr -d '\n'; printf ' '; cat boot/cmdline.append.txt; } > "$TMP/cmdline.new"
mcopy -o -i "$TMP/boot.fat" "$TMP/config.txt" ::config.txt
mcopy -o -i "$TMP/boot.fat" "$TMP/cmdline.new" ::cmdline.txt
mcopy -o -i "$TMP/boot.fat" boot/user-data ::user-data

step "Clean and pack"
umount "$BUILDER/src" "$BUILDER/dev" "$BUILDER/proc" "$BUILDER"
in_chroot "$ROOT" apt-get clean
rm -rf "$ROOT"/var/lib/apt/lists/* "$ROOT"/etc/apt/apt.conf.d/99build "$ROOT"/etc/build-ca.crt \
  "$ROOT"/usr/sbin/policy-rc.d "$ROOT"/etc/resolv.conf
if [ -e "$TMP/resolv.conf.orig" ] || [ -L "$TMP/resolv.conf.orig" ]; then
  mv "$TMP/resolv.conf.orig" "$ROOT/etc/resolv.conf"
fi
cp -a "$TMP/sources.orig/." "$ROOT/etc/apt/sources.list.d/"
umount "$ROOT/dev" "$ROOT/proc" "$ROOT"
e2fsck -fp "$TMP/root.ext4" >/dev/null || [ $? -le 1 ]
zerofree "$TMP/root.ext4"
dd if="$TMP/root.ext4" of="$IMG" bs=4M oflag=seek_bytes seek="$ROOT_AT" conv=notrunc status=none
dd if="$TMP/boot.fat" of="$IMG" bs=4M oflag=seek_bytes seek="$BOOT_AT" conv=notrunc status=none
mv "$IMG" "$OUT/$NAME.img"
( cd "$OUT" && xz -T0 -6 -kf "$NAME.img" && sha256sum "$NAME.img.xz" > "$NAME.img.xz.sha256" )
ls -lh "$OUT"

#!/bin/bash
# Build the NetBird and LuCI packages for OpenWrt 19.07.
#
#   ./build.sh                       all architectures
#   ./build.sh mipsel_24kc x86_64    only these OpenWrt architectures
#   ./build.sh --no-kmod aarch64_cortex-a53 aarch64_generic
#                                    for custom firmware (NanoPi R2S): no kernel module dependencies
#
# The Go compiler of the 19.07 SDK (1.13) is too old for NetBird. The client is a
# static Go program, so this script uses the Go of the host and packs the ipk files itself.
set -euo pipefail

VERSION=0.85.2
SUM=h1:kbiQ85i7wPIbWm3FqvpRTrZfhL0JVSGP3cKl6D9Ivi0=
RELEASE=2
OPENWRT=19.07.5
export SOURCE_DATE_EPOCH=1797514812

cd "$(dirname "$0")"
WORK=$PWD/work
OUT=$PWD/out
MODULE=github.com/netbirdio/netbird

# Go settings and the OpenWrt 19.07.5 architectures that use the same binary.
# Go has no compiler for arc and no 32-bit compiler for powerpc.
TARGETS="
GOARCH=amd64|x86_64
GOARCH=386,GO386=sse2|i386_pentium4
GOARCH=386,GO386=softfloat|i386_pentium
GOARCH=arm64|aarch64_cortex-a53 aarch64_cortex-a72 aarch64_generic
GOARCH=arm,GOARM=7|arm_cortex-a5_vfpv4 arm_cortex-a7_neon-vfpv4 arm_cortex-a8_neon arm_cortex-a8_vfpv3 arm_cortex-a9_neon arm_cortex-a9_vfpv3 arm_cortex-a9_vfpv3-d16 arm_cortex-a15_neon-vfpv4
GOARCH=arm,GOARM=6|arm_arm1176jzf-s_vfp arm_mpcore_vfp
GOARCH=arm,GOARM=5|arm_arm926ej-s arm_cortex-a9 arm_fa526 arm_mpcore arm_xscale
GOARCH=mips,GOMIPS=softfloat|mips_24kc mips_mips32
GOARCH=mipsle,GOMIPS=softfloat|mipsel_24kc mipsel_24kc_24kf mipsel_74kc mipsel_mips32
GOARCH=mips64,GOMIPS64=softfloat|mips64_octeonplus
"

DEPENDS="ca-bundle, jsonfilter"
SUFFIX=
if [ "${1:-}" = --no-kmod ]; then
	shift
	SUFFIX=_no-kmod
else
	DEPENDS+=", kmod-wireguard, kmod-ipt-ipset, kmod-ipt-nat6, iptables-mod-extra, iptables-mod-conntrack-extra"
fi

known=$(cut -s -d'|' -f2 <<<"$TARGETS" | tr '\n' ' ')
for arch in "$@"; do
	[[ " $known " == *" $arch "* ]] || { echo "Unknown architecture: $arch. Known: $known" >&2; exit 1; }
done

pack() { # directory, output file. An ipk is a tar.gz that contains two tar.gz files.
	local dir=$1 file=$2 tar="tar --format=gnu --sort=name --owner=0 --group=0 --numeric-owner --mtime=@$SOURCE_DATE_EPOCH"
	echo "Installed-Size: $(du -sb --apparent-size "$dir/data" | cut -f1)" >>"$dir/control/control"
	echo 2.0 >"$dir/debian-binary"
	$tar -C "$dir/data" -c . | gzip -n9 >"$dir/data.tar.gz"
	$tar -C "$dir/control" -c . | gzip -n9 >"$dir/control.tar.gz"
	$tar -C "$dir" -c ./debian-binary ./control.tar.gz ./data.tar.gz | gzip -n9 >"$file"
}

control_dir() { # package directory, control fields on stdin
	mkdir -p "$1/control"
	cat >"$1/control/control"
	for script in postinst:default_postinst prerm:default_prerm; do
		cat >"$1/control/${script%%:*}" <<-EOF
			#!/bin/sh
			[ "\${IPKG_NO_SCRIPT}" = "1" ] && exit 0
			[ -x \${IPKG_INSTROOT}/lib/functions.sh ] || exit 0
			. \${IPKG_INSTROOT}/lib/functions.sh
			${script##*:} \$0 \$@
		EOF
		chmod 755 "$1/control/${script%%:*}"
	done
}

copy_files() { # source, destination. Modes do not depend on the umask of the checkout.
	mkdir -p "$2"
	cp -r "$1/." "$2/"
	find "$2" -type d -exec chmod 755 {} +
	find "$2" -type f -perm /100 -exec chmod 755 {} +
	find "$2" -type f ! -perm /100 -exec chmod 644 {} +
}

rm -rf "$WORK/pkg"
mkdir -p "$WORK/pkg" "$OUT"

info=$(cd "$WORK" && GOFLAGS=-mod=mod go mod download -json "$MODULE@v$VERSION")
src=$(sed -n 's/^\t"Dir": "\(.*\)",$/\1/p' <<<"$info")
grep -qF "\"Sum\": \"$SUM\"" <<<"$info" || { echo "The checksum of the NetBird source is wrong." >&2; exit 1; }

while IFS='|' read -r settings archs; do
	[ -n "$settings" ] || continue
	wanted=
	for arch in $archs; do
		if [ $# -eq 0 ] || [[ " $* " == *" $arch "* ]]; then wanted+=" $arch"; fi
	done
	[ -n "$wanted" ] || continue

	bin=$WORK/netbird-$VERSION-${settings//[=,]/_}
	if [ ! -x "$bin" ]; then
		echo "Compile: ${settings//,/ }"
		(cd "$src" && env CGO_ENABLED=0 GOOS=linux GOFLAGS=-mod=readonly ${settings//,/ } \
			go build -trimpath -ldflags "-s -w -buildid= -X $MODULE/version.version=$VERSION" -o "$bin" ./client)
	fi

	for arch in $wanted; do
		dir=$WORK/pkg/$arch
		copy_files netbird/files "$dir/data"
		install -Dm755 "$bin" "$dir/data/usr/bin/netbird"
		control_dir "$dir" <<-EOF
			Package: netbird
			Version: $VERSION-$RELEASE
			Depends: $DEPENDS
			Section: net
			Architecture: $arch
			License: BSD-3-Clause
			Description: NetBird client, a WireGuard mesh network
		EOF
		echo /etc/config/netbird >"$dir/control/conffiles"
		cat >"$dir/control/postrm" <<-'EOF'
			#!/bin/sh
			[ -n "$IPKG_INSTROOT" ] || [ "$PKG_UPGRADE" = 1 ] && exit 0
			for s in netbird netbird_include netbird_lan; do uci -q delete firewall.$s; done
			uci commit firewall
			/etc/init.d/firewall reload >/dev/null 2>&1
			exit 0
		EOF
		chmod 755 "$dir/control/postrm"
		pack "$dir" "$OUT/netbird_$VERSION-${RELEASE}_openwrt-${OPENWRT}_${arch}${SUFFIX}.ipk"
		rm -rf "$dir"
		echo "Packed: netbird_$VERSION-${RELEASE}_openwrt-${OPENWRT}_${arch}${SUFFIX}.ipk"
	done
done <<<"$TARGETS"

dir=$WORK/pkg/luci
copy_files luci-app-netbird/files "$dir/data"
control_dir "$dir" <<-EOF
	Package: luci-app-netbird
	Version: $VERSION-$RELEASE
	Depends: netbird, luci-base, luci-lib-jsonc, luci-lib-nixio, rpcd
	Section: luci
	Architecture: all
	License: Apache-2.0
	Description: LuCI page for the NetBird client
EOF
cat >>"$dir/control/postinst" <<-'EOF'
	[ -n "$IPKG_INSTROOT" ] && exit 0
	rm -rf /tmp/luci-indexcache /tmp/luci-modulecache
	/etc/init.d/rpcd restart
	exit 0
EOF
pack "$dir" "$OUT/luci-app-netbird_$VERSION-${RELEASE}_openwrt-${OPENWRT}_all.ipk"

(cd "$OUT" && sha256sum ./*.ipk | sed 's# \./# #' >SHA256SUMS)
ls -l "$OUT"

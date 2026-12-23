#!/bin/bash
# Build NetBird and luci-app-netbird packages (.ipk) for OpenWrt 21.02.
#
#   ./build.sh                          all architectures
#   ./build.sh mipsel_24kc x86_64       only these architectures
#   ./build.sh --list                   print the architectures
#
# Needs Go 1.21 or later, tar, gzip and network access. Does not need root or
# the OpenWrt SDK: the feed's Go 1.18 is too old for NetBird, and a static Go
# binary does not link against the target's musl.
set -euo pipefail

OPENWRT_VERSION=21.02
NETBIRD_VERSION=${NETBIRD_VERSION:-0.85.2}
NETBIRD_RELEASE=1
LUCI_VERSION=1.0.0
LUCI_RELEASE=1
GO_TOOLCHAIN=go1.26.10            # the version that NetBird pins in go.mod
JOBS=${JOBS:-2}                   # parallel compilations

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
out=${OUT:-$root/out/openwrt-$OPENWRT_VERSION}
work=${WORK:-$root/work/netbird}

# OpenWrt architecture -> Go target. The CPU features must not exceed the ones
# of the OpenWrt name: no FPU in the name means a soft-float build.
targets='
aarch64_cortex-a53          arm64
aarch64_cortex-a72          arm64
aarch64_generic             arm64
arm_arm1176jzf-s_vfp        arm-6
arm_arm926ej-s              arm-5
arm_cortex-a15_neon-vfpv4   arm-7
arm_cortex-a5_vfpv4         arm-7
arm_cortex-a7               arm-5
arm_cortex-a7_neon-vfpv4    arm-7
arm_cortex-a8_vfpv3         arm-7
arm_cortex-a9               arm-5
arm_cortex-a9_neon          arm-7
arm_cortex-a9_vfpv3-d16     arm-7
arm_mpcore                  arm-5
arm_xscale                  arm-5
i386_pentium-mmx            386-softfloat
i386_pentium4               386-sse2
mips64_octeonplus           mips64-softfloat
mips_24kc                   mips-softfloat
mips_4kec                   mips-softfloat
mips_mips32                 mips-softfloat
mipsel_24kc                 mipsle-softfloat
mipsel_24kc_24kf            mipsle-softfloat
mipsel_74kc                 mipsle-softfloat
mipsel_mips32               mipsle-softfloat
x86_64                      amd64
'
known=$(awk 'NF{print $1}' <<<"$targets")
go_target() { awk -v a="$1" '$1==a{print $2}' <<<"$targets"; }

if [ "${1:-}" = --list ]; then echo "$known"; exit; fi
arches=("$@")
[ $# -gt 0 ] || mapfile -t arches <<<"$known"
for a in "${arches[@]}"; do
	[ -n "$(go_target "$a")" ] || { echo "Unsupported architecture: $a (see --list)" >&2; exit 1; }
done

mkdir -p "$out" "$work/bin"
export GOTOOLCHAIN=$GO_TOOLCHAIN CGO_ENABLED=0 GOOS=linux GOFLAGS=-mod=readonly

# The Go checksum database verifies the source.
src=$(cd "$work" && go mod download -json "github.com/netbirdio/netbird@v$NETBIRD_VERSION" |
	sed -n 's/^\t"Dir": "\(.*\)",$/\1/p')
[ -d "$src/client" ] || { echo "Cannot download the NetBird source" >&2; exit 1; }

compile() { # go-target
	local goarch=${1%%-*} opt= bin=$work/bin/$NETBIRD_VERSION-$1
	[ "$1" = "$goarch" ] || opt=${1#*-}
	[ ! -s "$bin" ] || return 0
	echo "Compiling $1"
	case $goarch in
		arm) export GOARM=$opt ;;
		386) export GO386=$opt ;;
		mips|mipsle) export GOMIPS=$opt ;;
		mips64) export GOMIPS64=$opt ;;
	esac
	(cd "$src/client" && GOARCH=$goarch go build -trimpath -buildvcs=false \
		-ldflags "-s -w -X github.com/netbirdio/netbird/version.version=$NETBIRD_VERSION -X main.builtBy=openwrt" \
		-o "$bin.tmp" .)
	mv "$bin.tmp" "$bin"
}
export -f compile
export work src NETBIRD_VERSION
for a in "${arches[@]}"; do go_target "$a"; done | sort -u |
	xargs -P "$JOBS" -I{} bash -euc 'compile {}'

# An .ipk for opkg is a gzipped tar of debian-binary, data.tar.gz and control.tar.gz.
epoch=${SOURCE_DATE_EPOCH:-$(git -C "$root" log -1 --format=%ct 2>/dev/null || echo 0)}
pack() { tar --format=gnu --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$epoch" -C "$1" -cf - "${@:2}" | gzip -n -9; }

ipk() { # name version arch depends description data-dir control-dir
	local file="$out/$1_$2_openwrt-${OPENWRT_VERSION}_$3.ipk" tmp
	tmp=$(mktemp -d "$work/ipk.XXXXXX")
	mkdir "$tmp/control"
	cp "$7"/* "$tmp/control/"
	cat >"$tmp/control/control" <<-CONTROL
		Package: $1
		Version: $2
		Depends: $4
		License: BSD-3-Clause
		Section: net
		Architecture: $3
		Installed-Size: $(du -sb --apparent-size "$6" | cut -f1)
		Description:  $5
	CONTROL
	echo 2.0 >"$tmp/debian-binary"
	pack "$tmp/control" . >"$tmp/control.tar.gz"
	pack "$6" . >"$tmp/data.tar.gz"
	pack "$tmp" ./debian-binary ./data.tar.gz ./control.tar.gz >"$file"
	rm -rf "$tmp"
	echo "$file"
}

data=$(mktemp -d "$work/data.XXXXXX")
trap 'rm -rf "$data"' EXIT
cp -r "$here/netbird/files" "$data/netbird"
mkdir -p "$data/netbird/usr/bin"
for a in "${arches[@]}"; do
	install -m 755 "$work/bin/$NETBIRD_VERSION-$(go_target "$a")" "$data/netbird/usr/bin/netbird"
	ipk netbird "$NETBIRD_VERSION-$NETBIRD_RELEASE" "$a" \
		"libc, ca-bundle, iptables, ip6tables, kmod-ipt-nat6, kmod-tun, kmod-wireguard, kmod-ipt-conntrack, iptables-mod-conntrack-extra, iptables-mod-extra, ipset, jshn" \
		"NetBird: WireGuard-based overlay network with SSO and access control" \
		"$data/netbird" "$here/netbird/control"
done
ipk luci-app-netbird "$LUCI_VERSION-$LUCI_RELEASE" all "netbird, luci-base, rpcd" \
	"LuCI support for NetBird" "$here/luci-app-netbird/files" "$here/luci-app-netbird/control"

(cd "$out" && sha256sum -- *.ipk >SHA256SUMS)

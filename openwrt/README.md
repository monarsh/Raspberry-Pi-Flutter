# NetBird for OpenWrt 19.07.5

This directory builds two packages. They are independent of the Raspberry Pi image.

| Package | Contents |
| --- | --- |
| `netbird` | NetBird client 0.85.2, service, firewall zone, UCI settings |
| `luci-app-netbird` | LuCI page: **Services > NetBird** |

## Requirements

- Approximately 50 MB of free flash space (the program is 42 to 49 MB, or 16 MB compressed). Routers with 16 MB of flash need [extroot](https://openwrt.org/docs/guide-user/additional-software/extroot_configuration).
- 128 MB of RAM or more is recommended. The client used approximately 65 MB in a test on x86-64.
- An official 19.07.5 image, or the `_no-kmod` package (see below). The kernel modules come from the OpenWrt server and must agree with the kernel.

## Install

1. Find the architecture of the router:

   ```sh
   opkg print-architecture
   ```

2. Copy `netbird_*_openwrt-19.07.5_ARCHITECTURE.ipk` and `luci-app-netbird_*_all.ipk` to `/tmp` on the router.
3. Install the packages. `opkg` downloads the dependencies.

   ```sh
   opkg update
   ```

   ```sh
   opkg install /tmp/netbird_*.ipk /tmp/luci-app-netbird_*.ipk
   ```

4. Open **Services > NetBird**. Enter a setup key and select **Connect**. To sign in with a browser, leave the key empty.

For a self-hosted server, set **Management server** and apply it before you connect.

## NanoPi R2S and other custom firmware

Official OpenWrt supports the NanoPi R2S from version 21.02. A 19.07.5 image for it is FriendlyWrt or another custom build, and the official kernel modules do not agree with its kernel.

Use the `_no-kmod` package. It has no kernel module dependencies. FriendlyWrt 19.07.5 usually uses `aarch64_cortex-a53`; run `opkg print-architecture` to make sure.

At each start, the service examines the netfilter parts of the kernel. If a part is missing, NetBird does WireGuard in userspace, which is slower. The LuCI status page shows the mode. Userspace mode needs `/dev/net/tun`.

```bash
openwrt/build.sh --no-kmod aarch64_cortex-a53 aarch64_generic
```

## Behaviour

- The identity is in `/etc/netbird`. It stays after a system upgrade and after you remove the package.
- NetBird does not change the DNS of the router unless you clear **Do not change the router DNS**.
- The interface `wt0` is in a firewall zone that rejects by default. The NetBird access rules are above it.
- `/etc/init.d/firewall restart` removes the NetBird rules. The package then restarts NetBird, so the connection stops for some seconds. A reload does not do this.
- **LAN devices can use NetBird** permits traffic from the zone `lan` to NetBird. It is off by default.

## Build

The host must be Linux with Go 1.26 or later.

```bash
openwrt/build.sh mipsel_24kc
```

Without an argument, the script builds all architectures. The packages go to `openwrt/out`.
There is no package for `arc_*` and `powerpc_*`, because Go does not support these processors.

To move to a new version, change `VERSION`, `SUM` and `SOURCE_DATE_EPOCH` in `build.sh`.

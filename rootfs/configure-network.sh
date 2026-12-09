#!/usr/bin/env bash
# Network settings that work when the OS runs inside the Android app.
# Android gives QEMU no list of DNS servers, so the OS must use fixed ones
# instead of the address QEMU's built-in network hands out.
# Called by build-rootfs.sh. usage: bash configure-network.sh <rootfs-dir>
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: bash configure-network.sh <rootfs-dir>" >&2
  exit 2
fi
ROOT="$(cd "$1" && pwd)"

mkdir -p "$ROOT/etc/systemd/network" "$ROOT/etc/systemd/resolved.conf.d"

cat > "$ROOT/etc/systemd/network/20-wired.network" <<'X'
[Match]
Name=en* eth*

[Network]
DHCP=yes

[DHCPv4]
UseDNS=no
X

cat > "$ROOT/etc/systemd/resolved.conf.d/10-fixed-dns.conf" <<'X'
[Resolve]
DNS=1.1.1.1 9.9.9.9
FallbackDNS=8.8.8.8
X
echo "configure-network: done"

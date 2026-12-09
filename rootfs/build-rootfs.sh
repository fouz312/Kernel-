#!/usr/bin/env bash
# Builds the root filesystem folder. Runs INSIDE an aarch64 Fedora container
# (as root, --privileged). The workflow starts it; you do not run it by hand.
# usage: bash build-rootfs.sh <rootfs-dir> <kernel-dir> <meta-dir>
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(dirname "$HERE")"
# shellcheck disable=SC1091
source "$REPO/config/os.env"

if [ "$#" -ne 3 ]; then
  echo "usage: bash build-rootfs.sh <rootfs-dir> <kernel-dir> <meta-dir>" >&2
  exit 2
fi
ROOT="$1"
KDIR="$2"
META="$3"

rm -rf "$ROOT"
mkdir -p "$ROOT" "$META"
ROOT="$(cd "$ROOT" && pwd)"

cleanup() {
  for m in dev/pts dev sys proc; do
    mountpoint -q "$ROOT/$m" 2>/dev/null && umount -l "$ROOT/$m" || true
  done
}
trap cleanup EXIT

echo "::group::1/7 prepare folder, repo files, mounts"
mkdir -p "$ROOT/etc" "$ROOT/etc/pki" "$ROOT/proc" "$ROOT/sys" "$ROOT/dev"
cp -a /etc/yum.repos.d "$ROOT/etc/"
cp -a /etc/pki/rpm-gpg "$ROOT/etc/pki/"
mount -t proc proc "$ROOT/proc"
mount --bind /sys "$ROOT/sys"
mount --bind /dev "$ROOT/dev"
echo "::endgroup::"

WORKDIR="$(dirname "$ROOT")"
BSRC="$WORKDIR/bazaar-src"
BDEST="$WORKDIR/bazaar-dest"

echo "::group::2/7 build the Bazaar app store from source"
bash "$HERE/build-bazaar.sh" "$BSRC" "$BDEST" "$META"
echo "::endgroup::"

echo "::group::3/7 install packages from Fedora $FEDORA_RELEASE"
mapfile -t PKGS < <( { sed -e 's/#.*//' -e 's/[[:space:]]*$//' "$HERE/packages.txt"; cat "$META/bazaar-runtime-packages.txt"; } | grep -v '^$' | sort -u )
echo "Installing ${#PKGS[@]} packages"
dnf install -y \
  --installroot="$ROOT" \
  --use-host-config \
  --releasever="$FEDORA_RELEASE" \
  --setopt=install_weak_deps=False \
  --setopt=keepcache=0 \
  --setopt=tsflags=nodocs \
  --exclude='fedora-release*,fedora-logos*,fedora-release-notes*' \
  "${PKGS[@]}"
echo "::endgroup::"

echo "::group::4/7 trademark check (no Fedora release/logo packages allowed)"
if rpm --root "$ROOT" -qa | grep -E '^fedora-(release|logos)'; then
  echo "::error::A Fedora release/logo package got installed. Remove whatever pulled it in."
  exit 1
fi
echo "OK: none installed"
echo "::endgroup::"

echo "::group::5/7 kernel modules and Bazaar files"
shopt -s nullglob
mods=("$KDIR"/mods/lib/modules/*)
if [ "${#mods[@]}" -eq 0 ]; then
  echo "::error::No kernel modules found in $KDIR/mods/lib/modules"
  exit 1
fi
mkdir -p "$ROOT/usr/lib/modules"
cp -a "${mods[@]}" "$ROOT/usr/lib/modules/"
ls "$ROOT/usr/lib/modules"
cp -a "$BDEST/." "$ROOT/"
rm -rf "$BDEST" "$BSRC"
echo "::endgroup::"

echo "::group::6/7 configure (branding, user, desktop session, services)"
bash "$HERE/configure-rootfs.sh" "$ROOT"
bash "$HERE/configure-network.sh" "$ROOT"
echo "::endgroup::"

echo "::group::7/7 package list with licenses, cleanup"
rpm --root "$ROOT" -qa \
  --qf '%{NAME}\t%{EPOCH}:%{VERSION}-%{RELEASE}.%{ARCH}\t%{LICENSE}\t%{SOURCERPM}\n' \
  | sort > "$META/packages.tsv"
echo "$(wc -l < "$META/packages.tsv") packages listed"
mkdir -p "$ROOT/usr/share/$OS_ID"
cp "$META/packages.tsv" "$ROOT/usr/share/$OS_ID/packages.tsv"

rm -rf "$ROOT"/var/cache/dnf* "$ROOT"/var/cache/libdnf5 "$ROOT"/var/log/dnf* \
       "$ROOT"/var/log/hawkey.log "$ROOT"/etc/yum.repos.d
: > "$ROOT/etc/machine-id"
echo "::endgroup::"

cleanup
if mount | grep -q " $ROOT/"; then
  echo "::error::Something is still mounted inside the rootfs folder"
  exit 1
fi
du -sh "$ROOT"
echo "Root filesystem folder is ready."

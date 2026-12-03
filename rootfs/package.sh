#!/usr/bin/env bash
# Compresses the disk image, cuts it into pieces under GitHub's 2 GiB file limit,
# and writes the checksum and info files.
# usage: bash rootfs/package.sh <rootfs.img> <dist-dir> <meta-dir> <kernel-release.txt>
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(dirname "$HERE")"
# shellcheck disable=SC1091
source "$REPO/config/os.env"

if [ "$#" -ne 4 ]; then
  echo "usage: bash rootfs/package.sh <rootfs.img> <dist-dir> <meta-dir> <kernel-release.txt>" >&2
  exit 2
fi
IMG="$1"
mkdir -p "$2"
DIST="$(cd "$2" && pwd)"
META="$3"
KREL_FILE="$4"

rm -f "$DIST"/rootfs.img.zst.part* "$DIST"/rootfs-*
img_sha="$(sha256sum "$IMG" | cut -d' ' -f1)"
img_bytes="$(stat -c %s "$IMG")"

zstd -T0 -10 -q -c "$IMG" | split -b 1900M -d -a 3 - "$DIST/rootfs.img.zst.part"
parts="$(ls "$DIST"/rootfs.img.zst.part* | wc -l)"

cp "$META/packages.tsv" "$DIST/rootfs-packages.tsv"
cp "$HERE/boot-cmdline.txt" "$DIST/boot-cmdline.txt"
{
  echo "OS_NAME=$OS_NAME"
  echo "OS_VERSION=$OS_VERSION"
  echo "FEDORA_RELEASE=$FEDORA_RELEASE"
  echo "KERNEL_RELEASE=$(cat "$KREL_FILE")"
  echo "IMAGE_BYTES=$img_bytes"
  echo "IMAGE_SHA256=$img_sha"
  echo "PARTS=$parts"
  echo "PART_PREFIX=rootfs.img.zst.part"
  echo "COMPRESSION=zstd (join the parts in order, then zstd -d)"
} > "$DIST/rootfs-info.txt"

( cd "$DIST" && sha256sum rootfs.img.zst.part* rootfs-packages.tsv boot-cmdline.txt rootfs-info.txt > rootfs-SHA256SUMS )
ls -lh "$DIST"

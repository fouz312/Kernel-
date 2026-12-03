#!/usr/bin/env bash
# Turns the root filesystem folder into one ext4 disk image (no mounting needed).
# usage: bash rootfs/make-image.sh <rootfs-dir> <out-dir>     (run as root)
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "usage: bash rootfs/make-image.sh <rootfs-dir> <out-dir>" >&2
  exit 2
fi
ROOT="$(cd "$1" && pwd)"
mkdir -p "$2"
OUT="$(cd "$2" && pwd)"
IMG="$OUT/rootfs.img"

used_mb="$(du -sm --apparent-size "$ROOT" | cut -f1)"
size_mb=$(( used_mb * 130 / 100 + 1024 ))
echo "Folder holds about ${used_mb} MB; making a ${size_mb} MB image (sparse, costs nothing until used)"

rm -f "$IMG"
truncate -s "${size_mb}M" "$IMG"
mkfs.ext4 -q -L root -i 8192 -m 1 -E root_owner=0:0 -d "$ROOT" "$IMG"

echo "Checking the filesystem..."
e2fsck -fn "$IMG"
ls -ls "$IMG"

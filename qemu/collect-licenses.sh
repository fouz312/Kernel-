#!/usr/bin/env bash
# Copies the license texts out of the source tarballs, so they travel with the binaries.
# usage: bash qemu/collect-licenses.sh <downloads-dir> <out-dir>
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "usage: bash qemu/collect-licenses.sh <downloads-dir> <out-dir>" >&2
  exit 2
fi
DL="$(cd "$1" && pwd)"
mkdir -p "$2"
OUT="$(cd "$2" && pwd)"
rm -rf "$OUT/licenses"
mkdir -p "$OUT/licenses"

for t in "$DL"/*.tar.*; do
  base="$(basename "$t")"
  name="${base%%.tar.*}"
  mkdir -p "$OUT/licenses/$name"
  tar -xf "$t" -C "$OUT/licenses/$name" --strip-components=1 \
    --wildcards '*/COPYING*' '*/LICENSE*' '*/LICENCE*' 2>/dev/null || true
  # zlib writes its license at the top of the README
  case "$name" in
    zlib-*) tar -xf "$t" -C "$OUT/licenses/$name" --strip-components=1 "$name/README" 2>/dev/null || true ;;
  esac
  if [ -z "$(ls -A "$OUT/licenses/$name")" ]; then
    echo "WARNING: no license file found in $base" >&2
  fi
done
tar -C "$OUT" -czf "$OUT/qemu-licenses.tar.gz" licenses
ls "$OUT/licenses"

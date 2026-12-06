#!/usr/bin/env bash
# Checks that the two QEMU programs really are Android/aarch64 programs that only
# need libraries Android itself provides. (They cannot be run on the build machine.)
# usage: bash qemu/verify-binaries.sh <dist-dir>
# env:   READELF=path of a readelf that understands aarch64 (default: readelf)
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: bash qemu/verify-binaries.sh <dist-dir>" >&2
  exit 2
fi
DIST="$1"
READELF="${READELF:-readelf}"
ALLOWED=" libc.so libm.so libdl.so liblog.so libz.so libandroid.so "
bad=0

check() {
  local f="$1" name hdr prog dyn lib align
  name="$(basename "$f")"
  if [ ! -s "$f" ]; then
    echo "FAIL $name: file is missing or empty"; bad=1; return
  fi
  hdr="$("$READELF" -h "$f")"
  prog="$("$READELF" -lW "$f")"
  dyn="$("$READELF" -d "$f")"

  echo "$hdr" | grep -q "Machine:.*AArch64" || { echo "FAIL $name: not an aarch64 program"; bad=1; }
  echo "$hdr" | grep -q "Type:.*DYN" || { echo "FAIL $name: not position independent (Android needs that)"; bad=1; }
  echo "$prog" | grep -q "program interpreter: /system/bin/linker64" \
    || { echo "FAIL $name: wrong or missing interpreter (should be /system/bin/linker64)"; bad=1; }

  while read -r lib; do
    [ -z "$lib" ] && continue
    case "$ALLOWED" in
      *" $lib "*) ;;
      *) echo "FAIL $name needs $lib, which Android does not provide"; bad=1 ;;
    esac
  done < <(echo "$dyn" | sed -n 's/.*(NEEDED).*\[\(.*\)\].*/\1/p')

  while read -r align; do
    if [ $((align)) -lt 16384 ]; then
      echo "FAIL $name: a segment is aligned to $align bytes (needs at least 16384)"; bad=1
    fi
  done < <(echo "$prog" | awk '$1 == "LOAD" { print $NF }')

  if [ "$bad" -eq 0 ]; then
    echo "OK   $name: aarch64, PIE, linker64, only Android libraries:"
    echo "$dyn" | sed -n 's/.*(NEEDED).*\[\(.*\)\].*/       \1/p'
  fi
}

check "$DIST/libqemu-system-aarch64.so"
check "$DIST/libqemu-img.so"

if [ "$bad" -ne 0 ]; then
  echo "verify-binaries: FAILED" >&2
  exit 1
fi
echo "verify-binaries: OK"

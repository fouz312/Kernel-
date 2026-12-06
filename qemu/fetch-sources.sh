#!/usr/bin/env bash
# Downloads the QEMU source and every library source, and checks their SHA-256.
# usage: bash qemu/fetch-sources.sh <downloads-dir>
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$HERE/../config/os.env"
# shellcheck disable=SC1091
source "$HERE/lib.sh"

if [ "$#" -ne 1 ]; then
  echo "usage: bash qemu/fetch-sources.sh <downloads-dir>" >&2
  exit 2
fi
mkdir -p "$1"
DL="$(cd "$1" && pwd)"
NEW="$DL/deps-new.lock"
: > "$NEW"

fetch_one qemu "$QEMU_VERSION" "https://download.qemu.org/qemu-${QEMU_VERSION}.tar.xz" "${QEMU_SHA256:-}"

while read -r name version url sha; do
  case "$name" in ''|'#'*) continue ;; esac
  fetch_one "$name" "$version" "$url" "${sha:--}"
done < "$HERE/deps.lock"

echo
echo "Checksums seen in this run (paste into config/os.env and qemu/deps.lock to pin them):"
cat "$NEW"

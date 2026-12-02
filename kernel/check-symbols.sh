#!/usr/bin/env bash
# Fast sanity check: does every CONFIG_ name in the fragment exist in this
# kernel's Kconfig files? Catches typos / renamed options in seconds.
# usage: bash kernel/check-symbols.sh <kernel-source-dir> <fragment-file>
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "usage: bash kernel/check-symbols.sh <kernel-source-dir> <fragment-file>" >&2
  exit 2
fi
src="$1"
frag="$2"

all_kconfig="$(mktemp)"
trap 'rm -f "$all_kconfig"' EXIT
find "$src" -type f -name 'Kconfig*' -print0 | xargs -0 cat > "$all_kconfig"

missing=0
while read -r sym; do
  if ! grep -Eq "^[[:space:]]*(menu)?config[[:space:]]+${sym}[[:space:]]*$" "$all_kconfig"; then
    echo "NOT FOUND in this kernel's Kconfig: CONFIG_${sym}"
    missing=1
  fi
done < <(grep -oE '^(# )?CONFIG_[A-Za-z0-9_]+' "$frag" | sed -E 's/^(# )?CONFIG_//' | sort -u)

if [ "$missing" -ne 0 ]; then
  echo "check-symbols: FAILED (fix kernel/os.fragment)" >&2
  exit 1
fi
echo "check-symbols: OK - every option in the fragment exists in this kernel"

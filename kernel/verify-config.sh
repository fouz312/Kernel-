#!/usr/bin/env bash
# After "make olddefconfig", confirm the final .config really contains every
# setting the fragment asked for. If the kernel silently dropped one (because of
# an unmet dependency), stop here with a clear list instead of building a
# kernel that cannot boot.
# usage: bash kernel/verify-config.sh <final .config> <fragment-file>
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "usage: bash kernel/verify-config.sh <.config> <fragment-file>" >&2
  exit 2
fi
cfg="$1"
frag="$2"
bad=0

# "CONFIG_X=value" lines must appear exactly in the final config.
while IFS= read -r line; do
  if ! grep -qxF -- "$line" "$cfg"; then
    sym="${line%%=*}"
    got="$(grep -E "^${sym}=|^# ${sym} is not set" "$cfg" || true)"
    echo "WANTED: $line"
    echo "   GOT: ${got:-<symbol absent: its dependencies are not met>}"
    bad=1
  fi
done < <(grep -E '^CONFIG_[A-Za-z0-9_]+=' "$frag")

# "# CONFIG_X is not set" lines: final config must not enable the symbol.
while IFS= read -r sym; do
  if grep -qE "^${sym}=" "$cfg"; then
    echo "WANTED: # ${sym} is not set"
    echo "   GOT: $(grep -E "^${sym}=" "$cfg")"
    bad=1
  fi
done < <(grep -oE '^# CONFIG_[A-Za-z0-9_]+ is not set' "$frag" | sed -E 's/^# (CONFIG_[A-Za-z0-9_]+) is not set$/\1/')

if [ "$bad" -ne 0 ]; then
  echo "verify-config: FAILED - the kernel did not accept the settings above" >&2
  exit 1
fi
echo "verify-config: OK - final .config contains every requested setting"

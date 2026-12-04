#!/usr/bin/env bash
# Boots the kernel + disk image in QEMU (software emulation), waits for the OS
# to print OS_BOOT_OK on its serial console, checks that the Bazaar app store has
# every library it needs, and takes screenshots of the desktop and of the store.
# usage: bash rootfs/smoke-test.sh <Image> <rootfs.img> <serial-log-file>
# env:   SMOKE_TIMEOUT=seconds to wait for boot (default 1500)
#        SMOKE_STORE_WAIT=seconds to wait for the store window (default 150)
#        QEMU_SHOT=path of the screenshot helper (default rootfs/qemu-shot.py)
# Screenshots are saved next to the log file.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ "$#" -ne 3 ]; then
  echo "usage: bash rootfs/smoke-test.sh <Image> <rootfs.img> <serial-log-file>" >&2
  exit 2
fi
KIMG="$1"
DISK="$2"
LOG="$3"
TIMEOUT="${SMOKE_TIMEOUT:-1500}"
STORE_WAIT="${SMOKE_STORE_WAIT:-150}"
SHOT="${QEMU_SHOT:-$HERE/qemu-shot.py}"
OUTDIR="$(cd "$(dirname "$LOG")" && pwd)"
MON="$(mktemp -u /tmp/qemu-mon.XXXXXX)"
CMDLINE="$(tr -d '\n' < "$HERE/boot-cmdline.txt") os.ci=1"

: > "$LOG"
qemu-system-aarch64 \
  -accel tcg -M virt -cpu max -smp 2 -m 2048 -display none -no-reboot \
  -serial stdio -monitor "unix:$MON,server,nowait" \
  -kernel "$KIMG" -append "$CMDLINE" \
  -drive "file=$DISK,format=raw,if=none,id=hd0,snapshot=on" \
  -device virtio-blk-pci,drive=hd0 \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0,romfile= \
  -device virtio-gpu-pci -device virtio-keyboard-pci -device virtio-tablet-pci \
  < /dev/null > "$LOG" 2>&1 &
QPID=$!

stop_qemu() { kill "$QPID" 2>/dev/null || true; wait "$QPID" 2>/dev/null || true; rm -f "$MON"; }
trap stop_qemu EXIT

take_shot() {
  python3 "$SHOT" "$MON" "$1" || echo "::warning::Could not take the screenshot $1"
}

start=$SECONDS
while true; do
  if grep -q "OS_BOOT_OK" "$LOG"; then
    break
  fi
  if ! kill -0 "$QPID" 2>/dev/null; then
    echo "::error::QEMU stopped before the OS finished booting. Last lines:"
    tail -n 150 "$LOG"
    exit 1
  fi
  if [ $((SECONDS - start)) -ge "$TIMEOUT" ]; then
    echo "::error::Timed out after ${TIMEOUT}s without OS_BOOT_OK. Last lines:"
    tail -n 150 "$LOG"
    exit 1
  fi
  sleep 5
done

echo "The OS booted after $((SECONDS - start)) s."
grep -E "WESTON_STATE=" "$LOG" | tail -n 1 || true
if ! grep -q "WESTON_STATE=active" "$LOG"; then
  echo "::warning::Boot works, but the Weston desktop session was not active. See the serial log."
fi

take_shot "$OUTDIR/screenshot-desktop.png"

missing="$(grep -o 'BAZAAR_LIBS_MISSING=[^[:space:]]*' "$LOG" | tail -n 1 | cut -d= -f2 | tr -d '\r' || true)"
if [ "$missing" != "0" ]; then
  echo "::error::Bazaar check failed: BAZAAR_LIBS_MISSING=${missing:-<not printed>} (it should be 0)."
  tail -n 60 "$LOG"
  exit 1
fi
echo "Bazaar check passed: all of its libraries are present."

echo "Waiting ${STORE_WAIT}s for the store window to appear..."
waited=0
while [ "$waited" -lt "$STORE_WAIT" ]; do
  kill -0 "$QPID" 2>/dev/null || break
  sleep 5
  waited=$((waited + 5))
done
take_shot "$OUTDIR/screenshot-store.png"

echo "SMOKE TEST PASSED."
exit 0

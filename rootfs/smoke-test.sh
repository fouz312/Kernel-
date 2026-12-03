#!/usr/bin/env bash
# Boots the kernel + disk image in QEMU (software emulation) and waits for the
# OS to print OS_BOOT_OK on its serial console.
# usage: bash rootfs/smoke-test.sh <Image> <rootfs.img> <serial-log-file>
# env:   SMOKE_TIMEOUT=seconds (default 1500)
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
CMDLINE="$(tr -d '\n' < "$HERE/boot-cmdline.txt")"

: > "$LOG"
qemu-system-aarch64 \
  -accel tcg -M virt -cpu max -smp 2 -m 2048 -nographic -no-reboot \
  -kernel "$KIMG" -append "$CMDLINE" \
  -drive "file=$DISK,format=raw,if=none,id=hd0,snapshot=on" \
  -device virtio-blk-pci,drive=hd0 \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0,romfile= \
  -device virtio-gpu-pci -device virtio-keyboard-pci -device virtio-tablet-pci \
  > "$LOG" 2>&1 &
QPID=$!

stop_qemu() { kill "$QPID" 2>/dev/null || true; wait "$QPID" 2>/dev/null || true; }
trap stop_qemu EXIT

start=$SECONDS
while true; do
  if grep -q "OS_BOOT_OK" "$LOG"; then
    echo "SMOKE TEST PASSED after $((SECONDS - start)) s: the OS booted."
    grep -E "WESTON_STATE=" "$LOG" | tail -n 1 || true
    if ! grep -q "WESTON_STATE=active" "$LOG"; then
      echo "::warning::Boot works, but the Weston desktop session was not active. See the serial log."
    fi
    exit 0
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

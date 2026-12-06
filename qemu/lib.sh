#!/usr/bin/env bash
# Small helpers shared by the QEMU build scripts (this file is sourced, not run).

log() { echo "==> $*"; }

# fetch_one <name> <version> <url> <expected-sha256 or - or empty>
# Needs DL (downloads folder) and NEW (file that receives the real checksums).
fetch_one() {
  local name="$1" version="$2" url="$3" expected="${4:-}" file actual
  file="$DL/$(basename "$url")"
  if [ ! -s "$file" ]; then
    log "downloading $name $version"
    curl -fsSL --retry 3 --retry-delay 5 -o "$file" "$url" \
      || { echo "ERROR: could not download $url" >&2; return 1; }
  fi
  actual="$(sha256sum "$file" | cut -d' ' -f1)"
  echo "$name $version $url $actual" >> "$NEW"
  if [ -z "$expected" ] || [ "$expected" = "-" ]; then
    echo "WARNING: $name $version is not pinned yet. sha256 = $actual"
  elif [ "$expected" != "$actual" ]; then
    echo "ERROR: checksum mismatch for $name. expected $expected but got $actual" >&2
    return 1
  else
    echo "OK: $name $version matches its pinned checksum"
  fi
}

# lock_field <deps.lock> <name> <column number 2-4>
lock_field() {
  awk -v n="$2" -v c="$3" '$1 == n { print $c }' "$1"
}

# extract_tarball <tarball> <destination-folder>  -> prints the top folder it created
extract_tarball() {
  local tarball="$1" dest="$2" top
  mkdir -p "$dest"
  top="$(tar -tf "$tarball" | head -n 1 | cut -d/ -f1)"
  rm -rf "${dest:?}/$top"
  tar -xf "$tarball" -C "$dest"
  echo "$dest/$top"
}

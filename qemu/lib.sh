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
  local tarball="$1" dest="$2" tmp top
  mkdir -p "$dest"
  tmp="$(mktemp -d "$dest/.extract.XXXXXX")"
  tar -xf "$tarball" -C "$tmp"
  top="$(ls -1 "$tmp" | head -n 1)"
  rm -rf "${dest:?}/$top"
  mv "$tmp/$top" "$dest/$top"
  rmdir "$tmp"
  echo "$dest/$top"
}

# keep_known_options <source-dir> <-Dname=value>...
# Prints (one per line) only the meson options that this source really has, so an
# option that a newer or older version dropped cannot break the configure step.
keep_known_options() {
  local srcdir="$1" f file="" opt name
  shift
  for f in meson.options meson_options.txt; do
    if [ -f "$srcdir/$f" ]; then file="$srcdir/$f"; break; fi
  done
  for opt in "$@"; do
    name="${opt#-D}"
    name="${name%%=*}"
    if [ -z "$file" ] || grep -Eq "option\(\s*['\"]${name}['\"]" "$file"; then
      echo "$opt"
    else
      echo "NOTE: $(basename "$srcdir") has no option '$name' - leaving it out" >&2
    fi
  done
}

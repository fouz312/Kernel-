#!/usr/bin/env bash
# Builds the Bazaar app store from source. Runs INSIDE the aarch64 Fedora
# container (the same one that builds the root filesystem).
# usage: bash build-bazaar.sh <bazaar-source-dir> <dest-dir> <meta-dir>
# Result: files in <dest-dir> (copied into the OS later) and the list of
# runtime packages Bazaar needs in <meta-dir>/bazaar-runtime-packages.txt
set -euo pipefail

BUILD_DEPS=(
  gcc vala meson ninja-build cmake pkgconf-pkg-config gettext
  blueprint-compiler desktop-file-utils python3 python3-babel
  glib2-devel gtk4-devel libadwaita-devel libdex-devel flatpak-devel
  libxmlb-devel appstream-devel glycin-devel glycin-gtk4-devel
  libyaml-devel libsoup3-devel json-glib-devel md4c-devel
  gtksourceview5-devel webkitgtk6.0-devel libsecret-devel libproxy-devel
  malcontent-devel systemd-devel dbus-devel
)

# discover_runtime_packages <dest-dir>
# Prints the names of the Fedora packages that provide every shared library the
# built files need. Stops with an error if a library cannot be found anywhere.
discover_runtime_packages() {
  local dest="$1" f p real pkg ldpath out missing
  out="$(mktemp)"
  ldpath="$(find "$dest" -type f \( -name '*.so' -o -name '*.so.*' \) -printf '%h\n' | sort -u | tr '\n' ':')"
  while IFS= read -r -d '' f; do
    LD_LIBRARY_PATH="${ldpath}${LD_LIBRARY_PATH:-}" ldd "$f" 2>/dev/null >> "$out" || true
  done < <(find "$dest" -type f \( -perm -u+x -o -name '*.so' -o -name '*.so.*' \) -print0)

  missing="$(grep 'not found' "$out" | sort -u || true)"
  if [ -n "$missing" ]; then
    echo "ERROR: these libraries are needed but were not found:" >&2
    echo "$missing" >&2
    return 1
  fi

  awk '/=>/ && $3 ~ /^\// {print $3}' "$out" | sort -u | while IFS= read -r p; do
    case "$p" in "$dest"/*) continue ;; esac
    real="$(readlink -f "$p")"
    pkg="$(rpm -qf --qf '%{NAME}\n' "$real" 2>/dev/null | head -n 1 || true)"
    if [ -z "$pkg" ]; then
      echo "WARNING: no package owns $real" >&2
    else
      echo "$pkg"
    fi
  done | sort -u
  rm -f "$out"
}

main() {
  if [ "$#" -ne 3 ]; then
    echo "usage: bash build-bazaar.sh <bazaar-source-dir> <dest-dir> <meta-dir>" >&2
    exit 2
  fi
  local src dest meta
  src="$(cd "$1" && pwd)"
  dest="$2"
  meta="$3"
  rm -rf "$dest"
  mkdir -p "$dest" "$meta"
  dest="$(cd "$dest" && pwd)"

  echo "::group::install build tools (this downloads a lot)"
  dnf install -y --setopt=install_weak_deps=False --setopt=keepcache=0 "${BUILD_DEPS[@]}"
  dnf clean all || true
  echo "::endgroup::"

  echo "::group::compile Bazaar"
  rm -rf /tmp/bazaar-src /tmp/bazaar-build
  cp -a "$src" /tmp/bazaar-src
  chmod +x /tmp/bazaar-src/version.sh
  meson setup /tmp/bazaar-build /tmp/bazaar-src \
    --prefix=/usr --libdir=lib64 --buildtype=release \
    -Dhardcoded_main_config_path=/etc/bazaar/main.yaml
  meson compile -C /tmp/bazaar-build
  DESTDIR="$dest" meson install -C /tmp/bazaar-build
  install -Dm644 /tmp/bazaar-src/COPYING "$dest/usr/share/licenses/bazaar/COPYING"
  echo "::endgroup::"

  echo "::group::check the result and list runtime packages"
  test -x "$dest/usr/bin/bazaar-daemon" || { echo "ERROR: bazaar-daemon was not installed" >&2; exit 1; }
  discover_runtime_packages "$dest" > "$meta/bazaar-runtime-packages.txt"
  echo "Bazaar needs these packages at runtime:"
  cat "$meta/bazaar-runtime-packages.txt"
  du -sh "$dest"
  rm -rf /tmp/bazaar-src /tmp/bazaar-build
  echo "::endgroup::"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi

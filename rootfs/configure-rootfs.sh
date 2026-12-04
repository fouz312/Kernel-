#!/usr/bin/env bash
# Writes branding, config files, the desktop session and turns services on.
# Called by build-rootfs.sh (inside the container, after packages are installed).
# usage: bash configure-rootfs.sh <rootfs-dir>
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(dirname "$HERE")"
# shellcheck disable=SC1091
source "$REPO/config/os.env"
ROOT="$(cd "$1" && pwd)"

# subst  -- fills in @OS_NAME@ @OS_ID@ @OS_USER@ @OS_VERSION@ (reads stdin, writes stdout)
subst() {
  sed -e "s|@OS_NAME@|$OS_NAME|g" \
      -e "s|@OS_ID@|$OS_ID|g" \
      -e "s|@OS_USER@|$OS_USER|g" \
      -e "s|@OS_VERSION@|$OS_VERSION|g"
}

# put <path-inside-rootfs> [mode]  -- reads the file text from stdin.
# The placeholders are filled in both in the text and in the path.
put() {
  local rel dest mode="${2:-0644}"
  rel="$(printf '%s' "$1" | subst)"
  dest="$ROOT/$rel"
  mkdir -p "$(dirname "$dest")"
  subst > "$dest"
  chmod "$mode" "$dest"
}

echo "-- branding and basic identity"
put usr/lib/os-release <<'X'
NAME="@OS_NAME@"
PRETTY_NAME="@OS_NAME@ @OS_VERSION@"
ID=@OS_ID@
VERSION_ID=@OS_VERSION@
VERSION="@OS_VERSION@"
X
ln -sf ../usr/lib/os-release "$ROOT/etc/os-release"

put etc/hostname <<'X'
@OS_ID@
X
put etc/issue <<'X'
@OS_NAME@ @OS_VERSION@ (\l)

X
put etc/locale.conf <<'X'
LANG=C.UTF-8
X
put etc/vconsole.conf <<'X'
KEYMAP=us
X
ln -sf ../usr/share/zoneinfo/UTC "$ROOT/etc/localtime"
ln -sf ../run/systemd/resolve/stub-resolv.conf "$ROOT/etc/resolv.conf"

put etc/fstab <<'X'
# The root filesystem is mounted from the kernel command line (root=/dev/vda).
LABEL=root  /  ext4  rw,noatime  0  0
X

echo "-- network (DHCP on any wired-looking interface)"
put etc/systemd/network/20-wired.network <<'X'
[Match]
Name=en* eth*

[Network]
DHCP=yes
X

echo "-- login/PAM safety net"
chroot "$ROOT" authselect select minimal --force >/dev/null 2>&1 \
  || echo "WARNING: authselect could not set a profile; using fallback PAM files"
if [ ! -e "$ROOT/etc/pam.d/system-auth" ]; then
  put etc/pam.d/system-auth <<'X'
auth        sufficient   pam_unix.so nullok
auth        required     pam_deny.so
account     required     pam_unix.so
password    sufficient   pam_unix.so yescrypt shadow nullok use_authtok
password    required     pam_deny.so
session     required     pam_limits.so
session     required     pam_unix.so
-session    optional     pam_systemd.so
X
fi
[ -e "$ROOT/etc/pam.d/password-auth" ] || cp "$ROOT/etc/pam.d/system-auth" "$ROOT/etc/pam.d/password-auth"
[ -e "$ROOT/etc/pam.d/postlogin" ] || put etc/pam.d/postlogin <<'X'
session     optional     pam_permit.so
X
if [ ! -e "$ROOT/etc/nsswitch.conf" ]; then
  put etc/nsswitch.conf <<'X'
passwd:     files systemd
group:      files systemd
shadow:     files
hosts:      files resolve [!UNAVAIL=return] myhostname dns
X
fi
# Self-contained PAM service used by the desktop session unit.
put etc/pam.d/os-session <<'X'
auth     required   pam_permit.so
account  required   pam_permit.so
password required   pam_deny.so
session  required   pam_limits.so
session  required   pam_unix.so
-session optional   pam_systemd.so
X

echo "-- user account"
if ! chroot "$ROOT" id "$OS_USER" >/dev/null 2>&1; then
  chroot "$ROOT" useradd -m -s /bin/bash "$OS_USER"
fi
for g in wheel video input render audio; do
  if chroot "$ROOT" getent group "$g" >/dev/null 2>&1; then
    chroot "$ROOT" usermod -aG "$g" "$OS_USER"
  fi
done
chroot "$ROOT" passwd -d "$OS_USER" >/dev/null
chroot "$ROOT" passwd -l root >/dev/null
put etc/sudoers.d/90-os-user 0440 <<'X'
@OS_USER@ ALL=(ALL) NOPASSWD:ALL
X

echo "-- Flatpak permissions and software-rendering defaults"
put etc/polkit-1/rules.d/50-os-flatpak.rules <<'X'
polkit.addRule(function(action, subject) {
    if (action.id.indexOf("org.freedesktop.Flatpak.") == 0 &&
        subject.isInGroup("wheel")) {
        return polkit.Result.YES;
    }
});
X
put var/lib/flatpak/overrides/global <<'X'
[Environment]
GSK_RENDERER=cairo
X

echo "-- Weston desktop"
put etc/xdg/weston/weston.ini <<'X'
[core]
shell=desktop
renderer=pixman
idle-time=0

[shell]
panel-position=bottom
locking=false
background-color=0xff1f2a36

[keyboard]
keymap_layout=us

[launcher]
icon=/usr/share/@OS_ID@/store.png
path=/usr/bin/bazaar-daemon

[launcher]
icon=/usr/share/weston/terminal.png
path=/usr/bin/weston-terminal
X

put usr/lib/systemd/system/weston.service <<'X'
[Unit]
Description=Weston desktop session
After=systemd-user-sessions.service systemd-logind.service getty@tty1.service
Wants=systemd-logind.service
Conflicts=getty@tty1.service

[Service]
Type=simple
User=@OS_USER@
PAMName=os-session
TTYPath=/dev/tty1
TTYReset=yes
TTYVHangup=yes
TTYVTDisallocate=yes
StandardInput=tty-fail
StandardOutput=journal
StandardError=journal
UtmpIdentifier=tty1
UtmpMode=user
Environment=GSK_RENDERER=cairo
Environment=WEBKIT_DISABLE_COMPOSITING_MODE=1
Environment=WEBKIT_DISABLE_DMABUF_RENDERER=1
Environment=XDG_DATA_DIRS=/usr/local/share:/usr/share:/var/lib/flatpak/exports/share:/home/@OS_USER@/.local/share/flatpak/exports/share
ExecStart=/usr/bin/weston
Restart=on-failure
RestartSec=5

[Install]
WantedBy=graphical.target
X

echo "-- app store configuration and icon"
put etc/bazaar/main.yaml < "$REPO/store/main.yaml"
put etc/bazaar/curated.yaml < "$REPO/store/curated.yaml"
python3 "$HERE/make-icon.py" "$ROOT/usr/share/$OS_ID/store.png" 64

echo "-- helper scripts (kept as real files so systemd never has to parse shell quoting)"
put usr/libexec/@OS_ID@/resize-root 0755 <<'X'
#!/bin/sh
exec resize2fs "$(findmnt -n -o SOURCE /)"
X

put usr/libexec/@OS_ID@/boot-check 0755 <<'X'
#!/bin/sh
# Prints facts to the serial console so the automatic boot test can read them.
sleep 40
if systemctl is-active --quiet weston.service; then
  echo WESTON_STATE=active
else
  echo WESTON_STATE=not-active
  journalctl -u weston.service -n 40 --no-pager
fi
flatpak --version
if [ -x /usr/bin/bazaar-daemon ]; then
  echo "BAZAAR_LIBS_MISSING=$(ldd /usr/bin/bazaar-daemon 2>&1 | grep -c 'not found')"
else
  echo "BAZAAR_LIBS_MISSING=binary-missing"
fi
echo OS_BOOT_OK
X

put usr/libexec/@OS_ID@/ci-store 0755 <<'X'
#!/bin/sh
# Only used by the automatic boot test: opens the store so a screenshot can be taken.
U=$(id -u @OS_USER@)
i=0
while [ ! -S "/run/user/$U/wayland-1" ] && [ "$i" -lt 90 ]; do
  sleep 2
  i=$((i + 1))
done
exec setpriv --reuid=@OS_USER@ --regid=@OS_USER@ --init-groups \
  env XDG_RUNTIME_DIR="/run/user/$U" WAYLAND_DISPLAY=wayland-1 \
  DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$U/bus" \
  GSK_RENDERER=cairo WEBKIT_DISABLE_COMPOSITING_MODE=1 WEBKIT_DISABLE_DMABUF_RENDERER=1 \
  /usr/bin/bazaar-daemon
X

echo "-- first-boot helpers"
put usr/lib/systemd/system/os-resize-root.service <<'X'
[Unit]
Description=Grow the root filesystem to fill its disk
After=local-fs.target

[Service]
Type=oneshot
ExecStart=/usr/libexec/@OS_ID@/resize-root

[Install]
WantedBy=multi-user.target
X

put usr/lib/systemd/system/os-flathub-remote.service <<'X'
[Unit]
Description=Add the Flathub remote to Flatpak
After=network-online.target
Wants=network-online.target
ConditionPathExists=!/var/lib/flatpak/.flathub-added

[Service]
Type=oneshot
ExecStart=/usr/bin/flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
ExecStartPost=/usr/bin/touch /var/lib/flatpak/.flathub-added
Restart=on-failure
RestartSec=30

[Install]
WantedBy=multi-user.target
X

put usr/lib/systemd/system/os-boot-ok.service <<'X'
[Unit]
Description=Boot check marker (read by the automatic smoke test)
After=weston.service systemd-user-sessions.service

[Service]
Type=oneshot
RemainAfterExit=yes
StandardOutput=journal+console
StandardError=journal+console
ExecStart=/usr/libexec/@OS_ID@/boot-check

[Install]
WantedBy=graphical.target
X

put usr/lib/systemd/system/os-ci-store.service <<'X'
[Unit]
Description=Open the store for the automatic boot test (only runs with os.ci=1)
ConditionKernelCommandLine=os.ci=1
After=weston.service

[Service]
Type=simple
StandardOutput=journal+console
StandardError=journal+console
ExecStart=/usr/libexec/@OS_ID@/ci-store

[Install]
WantedBy=graphical.target
X

put etc/systemd/system/serial-getty@ttyAMA0.service.d/autologin.conf <<'X'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin @OS_USER@ --noclear %I $TERM
X

echo "-- turn services on"
ln -sf /dev/null "$ROOT/etc/systemd/system/systemd-firstboot.service"
chroot "$ROOT" systemctl enable \
  systemd-networkd systemd-resolved dbus-broker \
  os-resize-root os-flathub-remote os-boot-ok os-ci-store weston
chroot "$ROOT" systemctl set-default graphical.target

echo "-- app store caches (only if Bazaar was installed)"
if [ -x "$ROOT/usr/bin/bazaar-daemon" ]; then
  chroot "$ROOT" glib-compile-schemas /usr/share/glib-2.0/schemas
  if ! grep -q "io.github.kolunmi.Bazaar" "$ROOT/usr/share/glib-2.0/schemas/gschemas.compiled"; then
    echo "ERROR: the Bazaar settings schema is missing from the compiled schemas" >&2
    exit 1
  fi
  chroot "$ROOT" update-desktop-database /usr/share/applications \
    || echo "WARNING: update-desktop-database failed"
  test -s "$ROOT/etc/bazaar/main.yaml" && test -s "$ROOT/etc/bazaar/curated.yaml"
fi

echo "-- final check: helper scripts exist and no unfilled @OS_...@ placeholders are left"
for f in resize-root boot-check ci-store; do
  test -x "$ROOT/usr/libexec/$OS_ID/$f" || { echo "ERROR: missing helper script $f" >&2; exit 1; }
done
if find "$ROOT/etc" "$ROOT/usr" -name '*@OS_*' 2>/dev/null | grep .; then
  echo "ERROR: file or folder names with an unfilled placeholder (listed above)" >&2
  exit 1
fi
if grep -rIl '@OS_[A-Z]*@' "$ROOT/etc" "$ROOT/usr/lib/systemd/system" "$ROOT/usr/lib/os-release" "$ROOT/var/lib/flatpak" "$ROOT/usr/libexec/$OS_ID" 2>/dev/null; then
  echo "ERROR: placeholders left in the files listed above" >&2
  exit 1
fi
echo "configure-rootfs: done"

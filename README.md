# Amberlight

A custom aarch64 Linux OS, built from your kernel source, that runs inside an
Android app (QEMU) with the Bazaar app store built in. Rename it in
`config/os.env`.

## Stages
1. Foundation: repo layout, kernel workflow (done)
2. Root filesystem workflow: Fedora 45 aarch64, systemd, Weston, Flatpak + Flathub (done, boots)
3. Bazaar app store built into the OS, curated store page (done; screenshots still to be checked)
   - 3b (later): OS branding, boot logo and desktop wallpaper
4. QEMU built with the Android NDK (done, publishes libqemu-*.so)
5. **Android app (Kotlin + Compose), app workflow, signed release app** (this stage)
6. Licenses screen, final NOTICE, full guide

## Status
| Part | Status |
|---|---|
| Kernel, Fedora rootfs, Weston, Bazaar libraries, boot in QEMU | tested (green runs) |
| QEMU for Android (both programs built and checked by the workflow) | tested (green run) |
| Bazaar window really opening (screenshot check) | not verified yet |
| Network fix for the OS inside the app (`rootfs/configure-network.sh`) | implemented and tested here with a fake folder; needs a rootfs rebuild |
| Android project, Kotlin source, workflow files | written, but never compiled |
| Download + checksum + unpack + virtual disk (Installer) | implemented but untested |
| Starting and stopping QEMU from the app | implemented but untested |
| Screen, touch, mouse and keyboard (own VNC viewer) | implemented but untested |
| Settings, open source licenses screen | implemented but untested |
| Signed release app (`Create signing key` + `Build Android app`) | implemented but untested |
| QEMU actually running on a real phone/tablet | not verified yet |

## Honest expectations
- No KVM for normal apps, so every instruction is emulated: expect a slow system,
  minutes to boot, a slow Bazaar. About 6 GB of free space is needed.
- The app downloads the OS from this repository's `os-build` release. That only works
  without a login if the repository is public.
- Android may stop background programs on some phones. The app runs QEMU from a
  foreground service (a notification) to reduce that.

## Signed release app (optional, do once)
1. Settings > Secrets and variables > Actions > New repository secret:
   name `SIGNING_PASSPHRASE`, value a long random phrase (16+ characters). Keep a copy.
2. Actions > **Create signing key** > Run workflow. It saves
   `signing/app-signing.p12` in the repository (protected by the passphrase).
3. Actions > **Build Android app** > Run workflow with **release** ticked.
Note: if the repository is public, the key file is public too, protected only by
your passphrase. Use a strong one, or keep the repository private.

## Build the app
1. Make sure **Build QEMU for Android** has been run with deps_only unticked and
   publish_release ticked, and **Build rootfs** and **Build kernel** have published.
2. Actions > **Build Android app** > Run workflow (leave release unticked first).
3. Download the `amberlight-app` file from the run page, unzip it, install the
   `.apk` (allow "install unknown apps" for your file manager or browser). 

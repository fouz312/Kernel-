# Amberlight

A custom aarch64 Linux OS, built from your kernel source, meant to run inside an
Android app (QEMU) with the Bazaar app store built in. Rename it in
`config/os.env`.

## Stages
1. Foundation: repo layout, kernel workflow (done)
2. Root filesystem workflow: Fedora 45 aarch64, systemd, Weston, Flatpak + Flathub (done, boots)
3. Bazaar app store built into the OS, curated store page (done; screenshots still to be checked)
   - 3b (later): OS branding, boot logo and desktop wallpaper
4. **QEMU built with the Android NDK** (this stage)
5. Android app (Kotlin + Compose), APK workflow, signed release APK
6. Licenses screen, final NOTICE, full guide

## Status
| Part | Status |
|---|---|
| Kernel build and publish to the os-build Release | tested (green runs) |
| Fedora 45 rootfs, Weston desktop, Flatpak, Bazaar libraries, boot in QEMU | tested (green runs #8 and #9) |
| Bazaar window really opening (screenshot check) | not verified yet |
| QEMU download, checksum and library-list scripts | implemented and tested here with stand-ins |
| Android compiler setup (`qemu/ndk-env.sh`) | implemented and tested here with a stand-in NDK |
| Program checks (aarch64, Android loader, only Android libraries, 16 KB alignment) | implemented and tested here with stand-in readelf output |
| Building zlib, libffi, pcre2, glib, pixman, libslirp with the NDK | implemented but untested |
| Building QEMU with the NDK | implemented but untested |
| Running QEMU on a real Android device | not done (needs the Stage 5 app) |

## Stage 4: build QEMU
New files: `qemu/lib.sh`, `qemu/deps.lock`, `qemu/ndk-env.sh`,
`qemu/fetch-sources.sh`, `qemu/build-deps.sh`, `qemu/build-qemu.sh`,
`qemu/verify-binaries.sh`, `qemu/collect-licenses.sh`,
`.github/workflows/build-qemu.yml`.
Replace: `config/os.env`, `NOTICE`, `README.md`.

1. **Actions > Build QEMU for Android > Run workflow**. First run: leave
   **deps_only** ticked (builds only the libraries).
2. If it is green, run it again with **deps_only unticked**.
3. If a step turns red, copy the red lines and send them to me. Every run also
   saves its logs as a download called `qemu-android`.

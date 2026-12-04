# Amberlight

A custom aarch64 Linux OS, built from your kernel source, meant to run inside an
Android app (QEMU) with the Bazaar app store built in. Rename it in
`config/os.env`.

## Stages
1. Foundation: repo layout, kernel workflow (done)
2. Root filesystem workflow: Fedora aarch64, systemd, Weston, Flatpak + Flathub (done, boots)
3. **Bazaar app store built into the OS, curated store page** (this stage, part A)
   - 3b (next): OS branding, boot logo and desktop wallpaper
4. QEMU built with the Android NDK
5. Android app (Kotlin + Compose), APK workflow, signed release APK
6. Licenses screen, final NOTICE, full guide

## Status
| Part | Status |
|---|---|
| Kernel build and publish to the os-build Release | tested (green runs) |
| Fedora rootfs, Weston desktop, Flatpak, boot in QEMU | tested (green run: WESTON_STATE=active) |
| Bazaar download, build from source, install into the image | implemented but untested |
| Finding Bazaar's runtime libraries automatically (logic) | implemented and tested here with stand-ins |
| Store config (`store/main.yaml`, `store/curated.yaml`) valid YAML | tested here |
| Boot test checks Bazaar's libraries and takes screenshots | implemented and tested here with stand-ins; real run untested |
| Bazaar window actually opening and working | not verified yet (the boot test takes a screenshot to check) |
| Store launcher icon (original artwork, made by `rootfs/make-icon.py`) | implemented and tested here |

## Before you run Stage 3
Attach `bazaar-main.zip` to the same GitHub Release that holds the kernel
(the `kernel-source` release): open the release, tap **Edit**, add the file,
tap **Update release**. The build checks it against the SHA-256 in `config/os.env`.

## Files for this stage (paths exactly as written)
New: `store/main.yaml`, `store/curated.yaml`, `rootfs/build-bazaar.sh`,
`rootfs/make-icon.py`, `rootfs/qemu-shot.py`.
Replace: `config/os.env`, `rootfs/packages.txt`, `rootfs/build-rootfs.sh`,
`rootfs/configure-rootfs.sh`, `rootfs/smoke-test.sh`,
`.github/workflows/build-rootfs.yml`, `NOTICE`, `README.md`.

## Run it
1. **Actions > Build rootfs > Run workflow**: arm runner, boot test ticked,
   publish unticked for the first try.
2. When it finishes, open the run and download the `rootfs-info` file. It holds
   `screenshot-desktop.png` and `screenshot-store.png`.
3. If a step turns red, copy the red lines and send them to me.

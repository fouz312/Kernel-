# AMBERLIGT

A custom aarch64 Linux OS, built from your kernel source, meant to run inside an
Android app (QEMU) with the Bazaar app store built in. Rename it in
`config/os.env`.

## Stages
1. Foundation: repo layout, kernel workflow (done)
2. **Root filesystem workflow** (Fedora aarch64, systemd, Weston, Flatpak + Flathub) (this stage)
3. Bazaar build, curated store, OS branding and boot logo
4. QEMU built with the Android NDK
5. Android app (Kotlin + Compose), APK workflow, signed release APK
6. Licenses screen, final NOTICE, full guide

## Status
| Part | Status |
|---|---|
| Kernel config accepted by GitHub's build (config-only run) | tested (green run) |
| Full kernel compile, modules, publish to the os-build Release | implemented but untested |
| `make-image.sh` (folder to ext4 image, filesystem check) | implemented and tested here with a sample folder |
| `package.sh` (split under 2 GiB, checksums, info) | implemented and tested here (compressor replaced by a stand-in) |
| `smoke-test.sh` pass / warning / crash / timeout handling | implemented and tested here (with a fake QEMU) |
| `configure-rootfs.sh` writes the right files, no leftover placeholders | implemented and tested here (with a fake chroot) |
| Installing Fedora packages in a container (`build-rootfs.sh`) | implemented but untested |
| Weston desktop session starting inside the OS | implemented but untested |
| Flathub remote added on first boot | implemented but untested |
| Whole workflow on GitHub | implemented but untested |

## Files to add (paths exactly as written)
- `config/os.env` (replace the old one)
- `rootfs/packages.txt`
- `rootfs/boot-cmdline.txt`
- `rootfs/build-rootfs.sh`
- `rootfs/configure-rootfs.sh`
- `rootfs/make-image.sh`
- `rootfs/package.sh`
- `rootfs/smoke-test.sh`
- `.github/workflows/build-rootfs.yml`
- `NOTICE` and `README.md` (replace the old ones)

## Run it
1. First make sure the kernel is published: **Actions > Build kernel > Run
   workflow**, **untick** config_only, **tick** publish_release. Wait for green.
2. **Actions > Build rootfs > Run workflow**. Leave runner on `ubuntu-24.04-arm`,
   leave the smoke test ticked, leave publish_release unticked for the first try.
3. If it is green, run it again with publish_release ticked.
4. If a step turns red, copy the red lines and send them to me.

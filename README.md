#EMBERLIGT

A custom aarch64 Linux OS, built from your kernel source, meant to run inside an
Android app (QEMU) with the Bazaar app store built in. Rename it in
`config/os.env`.

## Stages
1. **Foundation: repo layout, kernel workflow** (this folder)
2. Root filesystem workflow (Fedora aarch64, systemd, Weston, Flatpak + Flathub)
3. Bazaar build, curated store, OS branding and boot logo
4. QEMU built with the Android NDK
5. Android app (Kotlin + Compose), APK workflow, signed release APK
6. Licenses screen, final NOTICE, full guide

## Stage 1 status
| Part | Status |
|---|---|
| Kernel config fragment: every option name exists in 7.3.7 | implemented and tested (against your real tarball) |
| `check-symbols.sh`, `verify-config.sh` logic | implemented and tested (good and bad inputs) |
| Workflow YAML syntax | tested (parses); not yet run on GitHub |
| Config merge (`olddefconfig`) accepting every option | implemented but untested |
| Kernel cross-compile, modules, upload, publish | implemented but untested |
| Booting the kernel in QEMU | not done yet (needs Stage 2) |

## Add the files on a tablet
For each file in the list below: open your repo, tap **Add file > Create new
file**, type the path in the name box (typing `/` makes a folder), paste the
whole file, tap **Commit changes**.

- `config/os.env`
- `kernel/os.fragment`
- `kernel/check-symbols.sh`
- `kernel/verify-config.sh`
- `kernel/build-kernel.sh`
- `.github/workflows/build-kernel.yml`
- `NOTICE`, `README.md`
- `LICENSE`: name the file `LICENSE`, then tap **Choose a license template** and
  pick **GNU General Public License v3.0**.

## Run it
1. **Actions** tab > **Build kernel** > **Run workflow**.
2. First run: leave **config_only** ticked. It needs only a few minutes and
   proves the settings are accepted.
3. Second run: untick **config_only** (tick **publish_release** to also upload
   the files to the `os-build` Release). This is the long compile, and I don't
   know yet how long it will take on GitHub's machines.
4. If a step turns red, copy the red lines and send them to me.

# Free Windows Code Signing (SignPath) & Linux Store Distribution (Flathub)

Both **Windows Authenticode signing (SignPath Foundation)** and **Linux Software Center publishing (Flathub)** are **100% free** for Apache-2.0 open-source projects. Everything required in the repository is already prepared — follow the two one-time enrollment checklists below once `v0.8.0` is merged to `main`.

---

## 1. Windows — Free Code Signing via SignPath Foundation

SignPath Foundation issues trusted Windows Authenticode certificates for open-source projects built on GitHub Actions, eliminating Windows SmartScreen warnings at zero cost.

### Prerequisites Already Done in This Repo
- [x] OSI-approved **Apache-2.0** license (`LICENSE`, `NOTICE`)
- [x] Published [Code Signing Policy](../../../docs/CODE_SIGNING_POLICY.md) & [Security Policy](../../../SECURITY.md) & [Privacy Policy](../../../PRIVACY.md)
- [x] GitHub-hosted `windows-latest` release pipeline in `.github/workflows/release.yml` with an **auto-activating SignPath signing step** (`signpath/github-action-submit-signing-request@v3`)

### One-Time Maintainer Steps (after `v0.8.0` is on `main`)
1. **Apply at SignPath Foundation:** https://signpath.org/apply
   - **Repository:** `https://github.com/Bostame/lektor`
   - **License:** Apache License 2.0
   - **Code Signing Policy URL:** `https://github.com/Bostame/lektor/blob/main/docs/CODE_SIGNING_POLICY.md`
   - **Privacy Policy URL:** `https://github.com/Bostame/lektor/blob/main/PRIVACY.md`
   - **Project summary:** *Lektor is a privacy-first, zero-telemetry open-source writing assistant (instant 0 ms local grammar + on-demand AI rewriting/translation). Its Windows desktop client is written in memory-safe `#![forbid(unsafe_code)]` Rust + Tauri v2 with OS Credential Manager encryption and built exclusively on GitHub-hosted runners.*
2. **Install the SignPath GitHub App** on `Bostame/lektor` when approved.
3. **Create SignPath Project & Policy:**
   - Project slug: `lektor-desktop`
   - Artifact configuration: ZIP containing `.msi` and `.exe` installers (`lektor-desktop-windows-unsigned`)
   - Signing policy slug: `release-signing` (enable manual approval by `@Bostame`)
4. **Add 2 GitHub Actions Settings** (`Settings → Secrets and variables → Actions`):
   - Repository **Variable**: `SIGNPATH_ORGANIZATION_ID` = `<your SignPath Organization ID>`
   - Repository **Secret**: `SIGNPATH_API_TOKEN` = `<your SignPath CI User API Token>`
5. **Done!** On the very next `v*` tag push, `.github/workflows/release.yml` automatically submits the Windows `.msi` and `.exe` installers to SignPath, waits for your 1-click approval, and publishes the signed installers + `SHA256SUMS.txt` to GitHub Releases.

---

## 2. Linux — Free Publishing to Flathub

Because `clients/desktop/` uses pure vanilla HTML/CSS/JS with **zero `node_modules`**, Flathub only needs the offline Rust `cargo-sources.json` manifest (no Node/npm generator needed).

### Prerequisites Already Done in This Repo
- [x] `clients/desktop/packaging/flathub/io.github.bostame.lektor.metainfo.xml` (AppStream 1.0 + OARS 1.1 + screenshots)
- [x] `clients/desktop/packaging/flathub/io.github.bostame.lektor.desktop` (FreeDesktop entry)
- [x] `clients/desktop/packaging/flathub/io.github.bostame.lektor.yml` (GNOME 48 sandboxed manifest — zero `--filesystem=host`)
- [x] `clients/desktop/src-tauri/icons/512x512.png` (high-resolution app icon)

### One-Time Submission Steps on Linux (after `v0.8.0` tag is pushed)
1. **Generate offline Cargo sources from `clients/desktop/Cargo.lock`:**
   ```bash
   python3 -m pip install --user aiohttp tomlkit
   curl -sSLO https://raw.githubusercontent.com/flatpak/flatpak-builder-tools/master/cargo/flatpak-cargo-generator.py
   python3 flatpak-cargo-generator.py clients/desktop/Cargo.lock -o cargo-sources.json
   ```
2. **Pin the release commit SHA** in `io.github.bostame.lektor.yml` (`REPLACE_WITH_V0_8_0_COMMIT_SHA` → `git rev-parse v0.8.0`).
3. **Test offline build & run Flathub's official linter:**
   ```bash
   flatpak install -y flathub org.flatpak.Builder org.gnome.Platform//48 org.gnome.Sdk//48 org.freedesktop.Sdk.Extension.rust-stable//24.08
   flatpak run --command=flathub-build org.flatpak.Builder --install --user --force-clean repo-dir io.github.bostame.lektor.yml
   flatpak run --command=flathub-builder-lint org.flatpak.Builder manifest io.github.bostame.lektor.yml
   flatpak run --command=flathub-builder-lint org.flatpak.Builder appstream clients/desktop/packaging/flathub/io.github.bostame.lektor.metainfo.xml
   ```
4. **Submit PR to Flathub:**
   - Fork `https://github.com/flathub/flathub`
   - Create branch `io.github.bostame.lektor` from `new-pr`
   - Commit `io.github.bostame.lektor.yml` + `cargo-sources.json` and open a Pull Request against `flathub/flathub:new-pr`.
   - Flathub automatically verifies `io.github.bostame.lektor` via your GitHub account (`Bostame`) and publishes Lektor directly to GNOME Software / KDE Discover!

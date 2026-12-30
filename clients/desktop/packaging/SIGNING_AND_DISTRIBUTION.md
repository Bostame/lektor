# Free Windows Code Signing (SignPath) & Linux Store Distribution (Flathub)

Both **Windows Authenticode signing (SignPath Foundation)** and **Linux Software Center publishing (Flathub)** are **100% free** for Apache-2.0 open-source projects. Windows users can already install Lektor's **Microsoft-signed MSIX** from the [**Microsoft Store**](https://apps.microsoft.com/detail/9NNPRGX5RJ8S) (`winget install 9NNPRGX5RJ8S`); the two checklists below cover standalone GitHub `.msi`/`.exe` Authenticode signing (SignPath) and Flathub resubmission.

---

## 1. Windows — Free Code Signing via SignPath Foundation

SignPath Foundation issues trusted Windows Authenticode certificates for open-source projects built on GitHub Actions, eliminating Windows SmartScreen warnings at zero cost.

### Prerequisites Already Done in This Repo
- [x] OSI-approved **Apache-2.0** license (`LICENSE`, `NOTICE`)
- [x] Published [Code Signing Policy](../../../docs/CODE_SIGNING_POLICY.md) & [Security Policy](../../../SECURITY.md) & [Privacy Policy](../../../PRIVACY.md)
- [x] GitHub-hosted `windows-latest` release pipeline in `.github/workflows/release.yml` with a **SHA-pinned auto-activating SignPath signing step** (`signpath/github-action-submit-signing-request`)

### One-Time Maintainer Steps (Once Public Adoption Thresholds Are Met)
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

## 2. Linux — Free Publishing to Flathub (`io.github.bostame.lektor`)

Because `clients/desktop/` uses pure vanilla HTML/CSS/JS with **zero `node_modules`**, Flathub only needs the offline Rust `cargo-sources.json` manifest (no Node/npm generator needed).

### Current Status & Verified Resubmission Schedule
- **Build & Linters Verified (Dec 30, 2026 on Ubuntu GNOME Wayland):** Offline `flathub-build` on **`org.gnome.Platform//51`** + `org.freedesktop.Sdk.Extension.rust-stable//26.08` and all 3 official **`flatpak-builder-lint`** checks (`manifest`, `appstream`, `repo`) passed with **0 errors and 0 warnings**.
- **Repository Age Gate (`too-new`):** Initial submission (`flathub/flathub#11843`) was auto-closed purely due to Flathub's automated **≥ 2-month public commit history** requirement (`Bostame/lektor`'s first commit was Dec 15, 2026). **Resubmit cleanly on/after ~February 16, 2027** once the repo crosses 2 months of steady public commits & releases (the fork branch `Bostame/flathub:io.github.bostame.lektor` is preserved and ready).
- **Important Flathub Submission Policy:** Flathub strictly requires the human maintainer to build, test, record a short Linux Flatpak demo video, write the PR checklist & AI-assistance disclosure in their own words, and handle review interactions personally (no AI-generated or AI-automated Flathub PRs).

### Prerequisites Already Done in This Repo
- [x] `clients/desktop/packaging/flathub/io.github.bostame.lektor.metainfo.xml` (AppStream 1.0 + OARS 1.1 + 4 clean `650 px` native Linux window screenshots under `screenshots/`)
- [x] `clients/desktop/packaging/flathub/io.github.bostame.lektor.desktop` (FreeDesktop entry)
- [x] `clients/desktop/packaging/flathub/io.github.bostame.lektor.yml` (`org.gnome.Platform//51` sandboxed manifest — zero `--filesystem=host`)
- [x] `clients/desktop/src-tauri/src/lib.rs` safe `linux_appindicator_available()` guard (runs cleanly without `libayatana-appindicator3` inside `org.gnome.Platform`)
- [x] `clients/desktop/src-tauri/icons/512x512.png` & `icon.png` (high-resolution app icons)

### Exact Ubuntu Resubmission Runbook (When Repo Age ≥ 2 Months)
1. **Install Flatpak, Flathub Builder & latest supported GNOME runtime + matching Rust SDK:**
   ```bash
   sudo apt update && sudo apt install -y flatpak git python3-venv curl gh
   flatpak remote-add --if-not-exists --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo
   flatpak install -y --user flathub org.flatpak.Builder
   # Verify newest non-EOL GNOME runtime & Rust SDK branch:
   flatpak remote-ls --user flathub --runtime --columns=ref | grep -E "^runtime/org\.gnome\.Platform/x86_64/|^runtime/org\.freedesktop\.Sdk\.Extension\.rust-stable/x86_64/"
   flatpak install -y --user flathub org.gnome.Platform//51 org.gnome.Sdk//51 org.freedesktop.Sdk.Extension.rust-stable//26.08
   ```
2. **Pull latest release tag & regenerate `cargo-sources.json` (in a venv to avoid Ubuntu PEP-668 errors):**
   ```bash
   cd ~/lektor && git fetch --tags && git checkout main && git pull --ff-only
   git rev-parse vX.Y.Z   # copy this 40-char SHA into io.github.bostame.lektor.yml
   python3 -m venv /tmp/flatpak-tools-venv
   /tmp/flatpak-tools-venv/bin/pip install aiohttp tomlkit
   curl -sSLO https://raw.githubusercontent.com/flatpak/flatpak-builder-tools/master/cargo/flatpak-cargo-generator.py
   /tmp/flatpak-tools-venv/bin/python flatpak-cargo-generator.py clients/desktop/Cargo.lock -o clients/desktop/packaging/flathub/cargo-sources.json
   rm -f flatpak-cargo-generator.py
   ```
3. **Build, install, test & run all 3 official Flathub linters (must pass with 0 errors):**
   ```bash
   cd ~/lektor/clients/desktop/packaging/flathub
   flatpak run --command=flathub-build org.flatpak.Builder --install io.github.bostame.lektor.yml
   flatpak run io.github.bostame.lektor
   flatpak run --command=flatpak-builder-lint org.flatpak.Builder manifest io.github.bostame.lektor.yml
   flatpak run --command=flatpak-builder-lint org.flatpak.Builder appstream io.github.bostame.lektor.metainfo.xml
   flatpak run --command=flatpak-builder-lint org.flatpak.Builder repo repo
   ```
4. **Update your `Bostame/flathub` fork (`new-pr` branch) & open the PR yourself:**
   ```bash
   git clone --branch new-pr https://github.com/Bostame/flathub.git ~/flathub-pr
   cd ~/flathub-pr && git checkout -b io.github.bostame.lektor
   cp ~/lektor/clients/desktop/packaging/flathub/io.github.bostame.lektor.yml .
   cp ~/lektor/clients/desktop/packaging/flathub/cargo-sources.json .
   printf '{\n  "only-arches": ["x86_64"]\n}\n' > flathub.json
   git add io.github.bostame.lektor.yml cargo-sources.json flathub.json
   git commit -m "Add io.github.bostame.lektor"
   git push -u origin io.github.bostame.lektor
   ```
   Open `https://github.com/flathub/flathub/compare/new-pr...Bostame:flathub:io.github.bostame.lektor`, attach your Ubuntu Flatpak screencast video, complete the checklist in your own words, and submit. Once merged, add the Flathub install command (`flatpak install flathub io.github.bostame.lektor`) to `site/index.html` and `README.md`.

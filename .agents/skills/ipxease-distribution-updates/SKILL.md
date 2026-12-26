---
name: ipxease-distribution-updates
description: Dual-mode .pkg, .dmg, Homebrew Cask (Casks/ipxease.rb), and Sparkle 2 Ed25519 update stream (appcast.xml) packaging and release publishing for IPXease. Use when building installers, disk images, Homebrew casks, or configuring/publishing Sparkle updates.
---

# IPXease Distribution (`.pkg`, `.dmg`, Homebrew Cask) & Sparkle 2 Update Stream

This skill governs packaging and update publishing for **IPXease** (`IPXease.app`, bundle ID `dev.pxestudio.app`) and its paired privileged LaunchDaemon (`PXEStudioDaemon`, label `dev.pxestudio.daemon`).

## 1. Dual-Mode Signing Architecture (`--mode local` vs `--mode release`)

Because `IPXease` uses a privileged LaunchDaemon (`PXEStudioDaemon`) for UDP 67/69/4011 and protected SMB operations:
- **Local / Self-Signed Mode (`--mode local`)**:
  - Uses `Scripts/build-local-helper-installer.sh` to build a universal (`arm64 + x86_64`) Release archive signed with exact ad-hoc/local identities and paired CDHashes in `/Library/Application Support/PXEase/peer-pair.plist`, bootstrapping `/Library/LaunchDaemons/dev.pxestudio.daemon.plist` via the administrator-approved `.pkg` postinstall script.
- **Developer ID + Notarized Mode (`--mode release`)**:
  - Uses `Scripts/build-app.sh`, `Scripts/build-installer.sh`, and `Scripts/notarize-installer.sh` with `TEAM_ID`, `SIGN_IDENTITY` (`Developer ID Application`), `INSTALLER_SIGN_IDENTITY` (`Developer ID Installer`), and `NOTARY_PROFILE`.
- **Safety Rule**: Release mode must fail closed if Developer ID credentials are missing; never silently downgrade `--mode release` to ad-hoc signing.

## 2. Deliverables Required for Every Release Candidate

1. **Paired `.pkg` Installer (`IPXease-<version>-<build>.pkg`)**:
   - Installs `/Applications/IPXease.app`, verifies catalog reader compatibility (`IPXeaseCatalogSchemaVersion`), and registers/verifies `dev.pxestudio.daemon`.
2. **Disk Image (`Scripts/build-dmg.sh` → `IPXease-<version>-<build>.dmg`)**:
   - Packages the verified `.pkg` installer (plus `README / Install Guide` and `Uninstall IPXease.command` companion) into a compressed `UDZO` `.dmg` image via `hdiutil`, emitting a `.sha256` digest file.
3. **Homebrew Cask (`Packaging/Homebrew/Casks/ipxease.rb` via `Scripts/generate-homebrew-cask.sh`)**:
   - Uses `pkg "IPXease-#{version.csv.first}-#{version.csv.second}.pkg"` inside the `.dmg` (or direct `.pkg` URL) so `brew install --cask ipxease` runs the `.pkg` installer and properly registers the privileged `dev.pxestudio.daemon` helper in both local and notarized modes.
   - Includes `livecheck` pointing to `appcast.xml` (`strategy :sparkle`), `depends_on macos: ">= :tahoe"`, and complete `uninstall` and `zap` stanzas.
4. **Sparkle 2 Ed25519 Update Stream (`Scripts/setup-sparkle-keys.sh`, `Scripts/generate-appcast.sh`, `Scripts/publish-update.sh`)**:
   - `StudioUpdateConfiguration` (`Sources/PXEStudioApp/StudioUpdateController.swift`) requires:
     - `SUFeedURL` (`PXE_STUDIO_SPARKLE_FEED_URL` in `project.yml`): HTTPS URL without query parameters, credentials, or fragments (default: `https://github.com/T-J-X/IPXease/releases/latest/download/appcast.xml`).
     - `SUPublicEDKey` (`PXE_STUDIO_SPARKLE_PUBLIC_ED_KEY` in `project.yml`): Base64-encoded 32-byte Ed25519 public key.
     - Monotonic numeric `CFBundleVersion` (`CURRENT_PROJECT_VERSION`).
   - Private key storage: stored outside git at `~/.config/ipxease/sparkle_ed25519_private.key` with `0600` permissions (enforced by `Scripts/generate-appcast.sh` lines 34–38).
   - `Scripts/publish-update.sh` orchestrates the end-to-end release: builds `.pkg` + `.dmg` + Sparkle archive, runs `Scripts/generate-appcast.sh`, updates `Packaging/Homebrew/Casks/ipxease.rb`, mirrors `appcast.xml` to `../IPXease-Website/public/updates/appcast.xml` when present, and optionally publishes to GitHub Releases via `gh release`.

## 3. Verification Checklist

- [ ] `plutil -extract SUFeedURL raw -o - IPXease.app/Contents/Info.plist` returns a valid `https://` URL.
- [ ] `plutil -extract SUPublicEDKey raw -o - IPXease.app/Contents/Info.plist` decodes to exactly 32 bytes.
- [ ] `ruby -c Packaging/Homebrew/Casks/ipxease.rb` exits `0`.
- [ ] `hdiutil verify dist/.../IPXease-*.dmg` exits `0`.
- [ ] `Scripts/generate-appcast.sh` verifies `<sparkle:edSignature>` across all enclosures in `appcast.xml`.

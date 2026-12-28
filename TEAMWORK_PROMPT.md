> **Historical campaign prompt.** Do not dispatch this prompt as current work. Begin with [current native workboard](Docs/validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md#current-native-queue) and [current qualification handoff](Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md). Locate the active checkout using `git rev-parse --show-toplevel`; the recorded machine path and test counts below are historical, not current qualification claims.

/teamwork-preview Complete the native macOS IPXease (`IPXease.app`) application into a polished, production-ready macOS developer utility with a complete `.pkg`, `.dmg`, Homebrew Cask (`Packaging/Homebrew/Casks/ipxease.rb`), and Sparkle 2 Ed25519 update stream (`appcast.xml`) publishing pipeline.

Historical working directory: /Users/terry/Documents/IPXease/IPXease-App
Integrity mode: development

Reference documents in repository:
- `Docs/MASTER_ARCHITECT_PLAN.md` (Master Architecture & Completion Plan — read this first)
- `AGENTS.md` and `SKILLS.md` (Project invariants, build ownership, and skill routing)
- `.agents/skills/ipxease-ui-polish/SKILL.md` and `.agents/skills/ipxease-distribution-updates/SKILL.md`

## Verification Resources

The repository includes an existing verification and packaging suite that auditors and implementers must use:
- `swift build` and `swift test` (2,100+ Swift Testing & XCTest unit/integration tests across `PXECoreTests`, `PXEServiceKitTests`, `PXEStudioAppTests`, `PXEStudioIntegrationTests`, and `IPXeaseLocalTestSupervisorTests`)
- `./Scripts/check.sh` / `make check` (Full native repository gate: plist validation, runtime manifest verification, third-party license/hash audit, SwiftPM tests, XcodeGen generation, universal `arm64 + x86_64` app build, embedded helper/daemon signature verification, and Q2 smoke check)
- `./Scripts/build-local-helper-installer.sh` (Ad-hoc/local paired `.pkg` builder with `PXEStudioDaemon` launchd bootstrap & CDHash pair manifest)
- `./Scripts/build-installer.sh` and `./Scripts/notarize-installer.sh` (Developer ID `.pkg` builder and notarization pipeline)
- `./Scripts/generate-appcast.sh` (Sparkle 2 Ed25519 `appcast.xml` generator and signature verifier)

## Requirements

### R1. Pro-Utility macOS UI Polish & Zero-Clipping Layout Architecture
Overhaul the SwiftUI interface in `Sources/PXEStudioApp` from a generic multi-card dashboard into a high-craft macOS Pro Developer Utility (comparable to OrbStack, Proxyman 6, and Linear) following `.agents/skills/ipxease-ui-polish/SKILL.md`, `.agents/skills/swiftui-design-principles/SKILL.md`, and `.agents/skills/frontend-design/SKILL.md`:
1. **Eliminate 4-Column Squeeze & Double Inspector Panels**: Remove inline right-hand side columns inside detail views (such as the 300pt inline preview column in `StudioBootProfilesView` and the 320pt inline boot menu column in `StudioOverviewView`) and consolidate contextual detail/preview inspection into the unified `StudioStableInspectorColumn` (or a clean collapsible drawer/popover), ensuring the workspace never stacks Sidebar + Main List + Inline Right Column + Inspector simultaneously.
2. **Eliminate Box-in-Box Card Clutter**: Replace heavy nested `GroupBox` containers (`StudioControlRoomGroupBoxStyle`) with clean architectural section headers, hairlines (`1pt` low-opacity strokes), subtle surface elevation (`StudioPalette`), and generous base-4/base-8 spacing (`StudioSpacing`).
3. **Zero Clipping & Fluid Responsive Geometry**: Replace rigid width cutoffs (`880pt` in `StudioBootProfilesView`, `1020pt` in `StudioWorkspaceLayoutPolicy`) and fixed control widths with fluid `ViewThatFits(in: .horizontal)` layouts, adaptive grids, and flexible command strips so that segmented pickers, status pills, action buttons, and file paths never clip or truncate mid-word at any supported window size (`900×620` minimum up to `1440×900+`, with Inspector open or closed) or inside sheets (`StudioSetupAssistantView`, `StudioProfileEditor`, `StudioRecipeAuthoringView`, `StudioWindowsServicingView`).
4. **Stale Profile Readiness Banner Fix & Visual Telemetry**: Ensure `StudioBootProfilesView` and `StudioProfileEditor` always display live image readiness separately from historical saved notes, and refine network/boot pipeline status indicators (`ProxyDHCP`, `TFTP`, `HTTP`, `SMB`) with crisp tabular monospaced metrics (`StudioTypography`).

### R2. Dual-Mode Packaging Pipeline (`.pkg`, `.dmg`, and Homebrew Cask)
Extend the packaging pipeline in `Scripts/` following `.agents/skills/ipxease-distribution-updates/SKILL.md` so that a single release workflow supports both **Local/Self-Signed (`--mode local`)** and **Apple Developer ID + Notarized (`--mode release`)** builds:
1. **`.pkg` Installer**: Preserve and unify the paired `.pkg` installer (`IPXease-<version>-<build>.pkg`) that installs `/Applications/IPXease.app` and bootstraps `/Library/LaunchDaemons/dev.pxestudio.daemon.plist` with verified app/helper pairing.
2. **`.dmg` Disk Image (`Scripts/build-dmg.sh`)**: Create a deterministic, verifiable `.dmg` builder (`IPXease-<version>-<build>.dmg`) using `hdiutil` that packages the signed `.pkg` installer (and companion README/uninstaller) into a clean, checksummed UDZO disk image, signed and optionally notarized/stapled in release mode.
3. **Homebrew Cask (`Packaging/Homebrew/Casks/ipxease.rb` & `Scripts/generate-homebrew-cask.sh`)**: Create a production Homebrew Cask definition and generator script that installs via the `.pkg` artifact (`pkg "IPXease-....pkg"`), declares `depends_on macos: ">= :tahoe"`, and includes complete `uninstall` (`launchctl: "dev.pxestudio.daemon"`, `pkgutil: ["dev.pxestudio.app.component", "dev.pxestudio.installer"]`, `delete: "/Applications/IPXease.app"`) and `zap` (`~/Library/Application Support/PXEase`, `~/Library/Caches/PXEase`, `~/Library/Preferences/dev.pxestudio.app.plist`) stanzas.

### R3. Live Sparkle 2 Update Stream & One-Command Release Publisher
Complete the end-to-end Sparkle 2.9.5 update stream so the owner can publish updates with a single command:
1. **Sparkle Key & Feed Wiring (`Scripts/setup-sparkle-keys.sh` & `project.yml`)**: Provide a key-management script that generates or imports an Ed25519 Sparkle keypair (enforcing `0600` permissions on the private key outside git at `~/.config/ipxease/sparkle_ed25519_private.key`, and injecting `PXE_STUDIO_SPARKLE_PUBLIC_ED_KEY` and `PXE_STUDIO_SPARKLE_FEED_URL` default `https://github.com/T-J-X/IPXease/releases/latest/download/appcast.xml` into `project.yml` and `Resources/App/Info.plist`), so `StudioUpdateConfiguration` is `.configured` in built apps rather than `.unconfigured`.
2. **One-Command Update Publisher (`Scripts/publish-update.sh`)**: Build a unified release publisher script that:
   - Builds the universal release archive, `.pkg`, and `.dmg`
   - Stages the Sparkle update archive and invokes `Scripts/generate-appcast.sh` to emit a signed `appcast.xml` and `.sha256`
   - Updates `Packaging/Homebrew/Casks/ipxease.rb` with the exact version, build number, URL, and SHA-256
   - Mirrors `appcast.xml` and release metadata into `/Users/terry/Documents/IPXease/IPXease-Website/public/updates/` when present
   - Supports `--publish-github` (using `gh release create` / `gh release upload`) and `--dry-run` / `--mode local` for local end-to-end verification.
3. **In-App Update Stream UX**: Ensure Settings → General (`StudioNativeSettingsView.swift`) and the app menu clearly display the configured update channel (`Stable`), current build, feed host, last check status, and a working **Check for Updates…** action backed by `StudioUpdateController`.

### R4. Preserve Core PXE, Security, and Lifecycle Invariants
All UI and packaging improvements must strictly preserve existing safety and architectural contracts in `AGENTS.md`:
- Ordinary launches use `StudioServiceEnvironment.makeDefault()` (`InProcessStudioService` + authenticated privileged runner) and never auto-start PXE on launch.
- ProxyDHCP-only network behavior, read-only user source media, descriptor-bound bookmark authority, and 10 GiB storage reserve remain intact.
- All accessibility identifiers (`StudioControlID`) used by `PXEStudioAppTests` and `PXEStudioUITests` must remain preserved and free of container identifier leakage.

## Acceptance Criteria

### Build, Test & Gate Verification
- [ ] `swift build` and `swift test` pass with 0 failures across all test suites.
- [ ] `xcodegen generate --spec project.yml` produces zero uncommitted drift after regeneration, and `xcodebuild build-for-testing -project PXEStudio.xcodeproj -scheme IPXease-UI` compiles cleanly.
- [ ] `./Scripts/check.sh` (`make check`) exits `0`, verifying all pinned third-party binaries, licenses, universal slices, and bundle contents.

### UI Polish & Zero-Clipping Verification
- [ ] No detail view renders a second persistent right-hand side column simultaneously with `StudioStableInspectorColumn`.
- [ ] Automated layout/geometry tests and live GUI/accessibility inspections at both `900×620` (compact) and `1440×900` (wide), in both Light and Dark appearances, confirm zero horizontal overflow or control clipping across all 9 sidebar destinations (`Overview`, `Images`, `Profiles`, `Devices`, `Downloads`, `Drivers`, `Network`, `Activity`, `Diagnostics`) and modal sheets (`Setup Assistant`, `Profile Editor`, `Settings`).
- [ ] `StudioBootProfilesView` and `StudioProfileEditor` accurately reflect live `Ready` image status after reinspection without displaying stale `Action Required` customization blockers as current status.

### Packaging, Homebrew Cask & Update Stream Verification
- [ ] Running `./Scripts/build-dmg.sh --mode local` produces a verified, mountable `IPXease-<version>-<build>.dmg` with a `.sha256` manifest containing the signed `.pkg` installer.
- [ ] Running `./Scripts/generate-homebrew-cask.sh` generates `Packaging/Homebrew/Casks/ipxease.rb` with valid Ruby syntax (`ruby -c Packaging/Homebrew/Casks/ipxease.rb` exits `0`) and matching SHA-256 and version fields.
- [ ] Running `./Scripts/setup-sparkle-keys.sh --check-or-init` and `./Scripts/publish-update.sh --mode local --dry-run` configures `SUFeedURL` and `SUPublicEDKey`, verifies that `StudioUpdateConfiguration` in the built `IPXease.app/Contents/Info.plist` resolves to `.configured`, and emits a valid Ed25519-signed `appcast.xml` verified by `pxe_verify_appcast_signatures`.

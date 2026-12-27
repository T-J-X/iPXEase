# IPXease — Master Architect & Project Completion Plan

## 1. Scope and status

This is the native IPXease app. Build 125 candidate source `11f934a7` was
followed by test fixture corrections and later saved edits. The
[cloud handoff](validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md) and
[software workboard](validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md)
distinguish these sources from the last recorded installation. The design
items below describe intended behavior. Verify the current implementation
before marking an item complete.

1. Keep native resources and build commands inside the application checkout.
   The frozen runbooks and earlier campaigns remain historical records.
2. **Workstream A — Pro-Utility macOS UI Overhaul & Zero-Clipping Architecture (`Sources/PXEStudioApp`)**:
   - Transform the interface from a generic multi-card dashboard into a bespoke macOS Pro Developer Utility (comparable to **OrbStack**, **Proxyman 6**, and **Linear**).
   - Enforce the **3-Column Maximum Rule**: eliminate inline 300–320pt right-hand panels inside detail views (`StudioBootProfilesView`, `StudioOverviewView`) that compete with the 310pt `StudioStableInspectorColumn` and cause 4-column horizontal cramping.
   - Eliminate nested `GroupBox` card-in-card clutter (`StudioControlRoomGroupBoxStyle`), replace rigid width cutoffs (`880pt`/`1020pt`) with fluid `ViewThatFits(in: .horizontal)` layouts, and fix all text/control clipping across all 9 destinations (`900×620` to `1440×900+`, Light & Dark) and modal sheets.
3. Keep private paired installation and signed distribution independent.
4. Stage updates with a verified release feed and an existing key. Publication
   is a separate explicit action.

## 2. Parallel Teamwork Ownership Matrix

To prevent build or file-editing conflicts during multi-agent execution, assign workstreams with strict file ownership:

| Workstream | Owner Role | Owned Paths | Read-Only Dependencies |
| --- | --- | --- | --- |
| **WS-1: Design System, Shell & Inspector Unification** | UI Architect | `Sources/PXEStudioApp/StudioDesignSystem.swift`, `StudioRootView.swift`, `StudioCommandPaletteView.swift`, `StudioMenuBarView.swift` | `StudioControlContract.swift`, `StudioModels.swift` |
| **WS-2: Core Operational Views & Anti-Clipping** | Workspace UI Engineer | `Sources/PXEStudioApp/StudioOverviewView.swift`, `StudioBootProfilesView.swift`, `StudioImageLibraryView.swift`, `StudioSetupAssistantView.swift` | `StudioDesignSystem.swift`, `StudioAppModel.swift` |
| **WS-3: Secondary Views, Sheets & Settings Update UX** | Sheets & Settings Engineer | `Sources/PXEStudioApp/StudioDevicesView.swift`, `StudioNetworkServicesView.swift`, `StudioDriverSourcesView.swift`, `StudioDownloadsView.swift`, `StudioOperationsView.swift`, `StudioActivityDiagnosticsViews.swift`, `StudioNativeSettingsView.swift`, `StudioUpdateController.swift`, `StudioRecipeAuthoringView.swift`, `StudioWindowsServicingView.swift`, `StudioWindowsDriverArchiveExtractionView.swift` | `StudioDesignSystem.swift`, `StudioControlContract.swift` |
| **WS-4: Packaging (`.pkg`, `.dmg`, Homebrew Cask) & Sparkle Update Stream** | Release & Distribution Engineer | `Scripts/build-dmg.sh`, `Scripts/generate-homebrew-cask.sh`, `Scripts/setup-sparkle-keys.sh`, `Scripts/publish-update.sh`, `Packaging/Homebrew/Casks/ipxease.rb.in`, `project.yml`, `Makefile` | `Scripts/release-security.sh`, `Scripts/generate-appcast.sh`, `Scripts/build-local-helper-installer.sh`, `Scripts/build-installer.sh` |
| **WS-5: Coordinator & Gate Verification** | Integration & Build Owner | `PXEStudio.xcodeproj`, `.build/`, `dist/`, `Tests/PXEStudioAppTests/`, `Tests/PXEStudioIntegrationTests/` | All workstreams; runs `xcodegen`, `swift test`, `./Scripts/check.sh`, and live GUI/packaging verification |

---

## 3. Detailed Technical Specifications

### 3.1 Workstream 1 & 2: Pro-Utility UI Overhaul & Anti-Clipping Architecture

#### A. Eliminate the 4-Column Squeeze (`StudioRootView.swift`, `StudioBootProfilesView.swift`, `StudioOverviewView.swift`)
- **Problem**: `StudioRootView` renders `StudioSidebar` (`230–300pt`) + `StudioDestinationHost` + `StudioStableInspectorColumn` (`310pt`). Inside `StudioDestinationHost`, `StudioBootProfilesView` renders a *second* `300pt` right-hand column (`selectedProfileNextStep` + `bootMenuPreview`) when `geometry.size.width >= 880`, and `StudioOverviewView` renders a `320pt` `StudioOverviewBootMenu` column. When the Inspector is open, the center list is crushed to `< 400pt`, clipping controls and text.
- **Solution**:
  1. In `StudioRootView.swift`: Add a clean segmented mode picker (`Details` · `Boot Menu` · `Readiness`) inside `StudioStableInspectorColumn` when viewing Profiles or Overview, or expose a compact toggleable `Boot Menu Preview` popover/drawer when the inspector is collapsed.
  2. In `StudioBootProfilesView.swift`: Remove the hardcoded `if geometry.size.width >= 880` 300pt right-hand split column so the profiles list/table gets 100% of the center canvas width, with rich row telemetry (Firmware badge, Readiness pill, Default badge, Driver package count, quick Enable/Edit actions) and selected profile details + iPXE menu preview hosted cleanly in the Inspector (or compact sheet/drawer).
  3. In `StudioOverviewView.swift`: Replace the rigid `320pt` side-by-side `HStack` with an adaptive `ViewThatFits(in: .horizontal)` layout that requires `minWidth: 520` for `StudioOverviewSetupGuide` and `minWidth: 340` for `StudioOverviewBootMenu`, gracefully stacking into a single column whenever the Inspector is open at medium window sizes.

#### B. Replace Nested `GroupBox` Cards with Pro-Utility Surface Layering (`StudioDesignSystem.swift`)
- **Problem**: `StudioControlRoomGroupBoxStyle` wraps every section and sub-banner in a 16pt-padded bordered box, resulting in 2–3 levels of nested rounded rectangles.
- **Solution**:
  - Refine `StudioPalette` for crisp contrast and subtle surface elevation:
    - Dark mode: Canvas `#0B0F17`, Sidebar `#090D14`, Grouped surface `#111722`, Elevated row/header `#161E2C`, Inspector `#0E131D`, Hairline stroke `Color.white.opacity(0.07)`.
    - Light mode: Canvas `#F6F8FB`, Sidebar `#F1F5F9`, Grouped surface `#FFFFFF`, Elevated `#EDF2F7`, Inspector `#F8FAFC`, Hairline stroke `Color.black.opacity(0.07)`.
  - Introduce `StudioSectionContainer` and `StudioHairlineDivider` for flat, Linear/OrbStack-style list and table sections with `11pt` tracked uppercase headers (`.font(.system(size: 11, weight: .semibold)).tracking(1.1).foregroundStyle(.secondary)`).
  - Flatten nested `GroupBox` calls inside `StudioOverviewHero`, `StudioBootProfilesView`, `StudioImageLibraryView`, `StudioNetworkServicesView`, and `StudioNativeSettingsView`.

#### C. Zero-Clipping Command Strips, Segmented Pickers & Modal Sheets
- **Command & Filter Strips**:
  - Use `ViewThatFits(in: .horizontal)` on every page's command strip (`StudioBootProfilesView.profileCommandStrip`, `StudioImageLibraryView`, `StudioDevicesView`, `StudioDownloadsView`, `StudioDriverSourcesView`) so that when horizontal width is constrained, the search field and filter/sort pickers flow onto two clean rows instead of truncating picker labels or squeezing buttons.
- **Stale Profile Readiness Fix (`SW01`)**:
  - In `StudioBootProfilesView.swift` and `StudioProfileEditor`, compute readiness banners from the **current** `StudioOSImage.readiness` and current profile validation state. Historical `customization.blockedReasons` captured when an image was previously `Action Required` must not be rendered as active blockers once the image is `Ready`.
- **Modal Sheet Geometry**:
  - Audit all `.sheet` presentations (`StudioSetupAssistantView`, `StudioProfileEditor`, `StudioOverviewView.testBootSheet`, `StudioImageLocationsSheet`, `StudioRecipeAuthoringView`, `StudioWindowsServicingView`, `StudioWindowsDriverArchiveExtractionView`) to ensure:
    - Explicit `minWidth` / `idealWidth` / `minHeight`
    - Scrollable form/content body (`ScrollView` or `.formStyle(.grouped)`)
    - Pinned footer bar with `Cancel` and primary action button that never clips.

---

### 3.2 Native packaging and updates

#### Private installation

`Scripts/publish-update.sh --mode local --dry-run` prints a plan. It creates
no artifacts, changes no keys and performs no network publication.
`Scripts/build-dmg.sh --mode local` builds a fresh paired local installer
unless an explicit package is supplied. A local `--pkg` bypasses the build
and cannot establish the supplied package's version. Verify the package, receipt, version,
app/helper pairing and catalog compatibility on the target Mac. A private
disk image contains the installer, README and a copy of the reviewed
uninstaller. It carries no public signing or notarization claim.

#### Developer ID release

Use a clean checkout and specify the marketing version and a positive integer
build. Configure `SPARKLE_FEED_URL`, `DOWNLOAD_URL_PREFIX` and
`CASK_HOMEPAGE_URL` with approved HTTPS destinations. The checked-in feed
defaults to empty. Preserve the existing project key. Use
`Scripts/setup-sparkle-keys.sh --check` to validate the existing private key
against the pin without creating or replacing it.

The signed lane also needs `TEAM_ID`, `SIGN_IDENTITY`,
`INSTALLER_SIGN_IDENTITY`, `NOTARY_PROFILE` and `SPARKLE_PRIVATE_KEY_FILE`.
Never commit private key material. Check the options in
`Scripts/publish-update.sh --help` before staging. The publisher pins the
Release configuration and both CPU architectures. It checks the commit and
working tree before and after building and again before publication. Review
any changes from XcodeGen or package resolution in a separate commit.

The publisher stages the notarized archive, corresponding source, installer,
disk image and Cask. It checks release digests and requires one channel, item
and enclosure. The Sparkle build and marketing version must match the chosen
release, including any legacy enclosure attributes. It verifies the enclosure
URL, byte length and Ed25519 signature over the ZIP with the pinned public key.
This last check belongs to `publish-update.sh`. Running `generate-appcast.sh`
alone checks XML structure and signature attribute presence. Verify a genuine
signed upgrade on macOS and inspect the Cask with Homebrew before release.

Only `--mode release --publish-github` requests a GitHub release. The explicit
`GITHUB_RELEASE_REPOSITORY` and versioned asset URLs must agree. Verify the
target repository, commit, intended audience and authorization before using
that option. No sibling project participates in packaging or publication.

## 4. Verification and acceptance

1. Run `make check-portable-source` on the reviewed revision. Keep the real
   payload gate open until the [WinPE review](Development.md#review-the-winpe-bootstrap)
   is complete. Run `make check-portable` with all nine real inputs. Prepare
   the pinned model and framework on macOS, then run `swift build`, `swift test`
   and `make check`. Retain the results for each gate.
2. Regenerate with `xcodegen generate --spec project.yml`. Inspect the diff
   including the UI runner entitlements and service test dependencies.
3. Check all nine routes and sheets at 900×620 and 1440×900 or larger in
   light and dark appearances. Exercise keyboard navigation and VoiceOver
   with the inspector open and closed.
4. Use a disposable Mac to check package install, repair, supported upgrades,
   rollback constraints, retained settings, cleanup and uninstall refusals.
5. For public distribution, test a signed update with the intended feed
   and a matching prior app. Verify notarization, Gatekeeper and Homebrew
   behavior separately. Retain physical and soak results against their own
   frozen candidate.

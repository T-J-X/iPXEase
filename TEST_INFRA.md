# IPXease Test Infrastructure Specification (TEST_INFRA.md)

> **Historical specification (2026-10-18).** Keep this design as evidence; its test inventory and campaign paths are not current release claims. Follow the [current native workboard](Docs/validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md#current-native-queue) and [current qualification handoff](Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md) for active qualification.

**Document Version**: 1.0.0  
**Date**: 2026-10-18  
**Scope**: Native macOS IPXease (`IPXease.app`) Application & Release Pipeline  
**Authoritative Sources**: `ORIGINAL_REQUEST.md`, `Docs/MASTER_ARCHITECT_PLAN.md`, `AGENTS.md`, `orchestrator_1/PROJECT.md` (historical campaign input, no longer tracked; use the current workboard above for active scope)

---

## 1. Executive Summary & Test Strategy

This document establishes the comprehensive opaque-box and automated regression testing architecture for the native macOS IPXease completion campaign. It spans the four test tiers:
- **Tier 1: Feature Coverage** (>=5 test cases per feature across all 12 inventoried features; 60 test cases minimum).
- **Tier 2: Boundary & Corner Cases** (>=5 test cases per feature covering 900×620 compact and 1440×900 wide geometry, zero inputs, maximum capacities, missing files, and hostile inputs; 60 test cases minimum).
- **Tier 3: Cross-Feature Combinations** (Pairwise and multi-feature interaction testing across UI state, background services, live updates, and packaging).
- **Tier 4: Real-World Application Scenarios** (End-to-end operational journeys from fresh media import to client PXE booting, update publishing, and uninstallation).

Every test case identifies:
1. **Test Identifier** (`TC-<TIER>-<FEATURE>-<INDEX>`)
2. **Authoritative Source** (Section in `ORIGINAL_REQUEST.md`, `PROJECT.md`, or `AGENTS.md`)
3. **Preconditions & Inputs**
4. **Execution Steps**
5. **Expected Observable Output**
6. **Automated Verification Harness & Runner Command**

---

## 2. Feature Inventory Reference Matrix

| Feature ID | Feature Name | Primary Target / Path | Milestone |
|---|---|---|---|
| **F01** | Pro-Utility Design System | `Sources/PXEStudioApp/StudioDesignSystem.swift` | M1 |
| **F02** | Inspector Unification & Squeeze Elimination | `Sources/PXEStudioApp/StudioBootProfilesView.swift`, `StudioRootView.swift` | M1 |
| **F03** | Overview Layout Modernization | `Sources/PXEStudioApp/StudioOverviewView.swift` | M1 |
| **F04** | Zero-Clipping Responsive Geometry | `Sources/PXEStudioApp/` (`StudioRecipeAuthoringView`, `StudioWindowsServicingView`, sheets) | M1 |
| **F05** | Stale Profile Readiness Fix (SW01) | `Sources/PXEStudioApp/StudioProfileWorkflowPresentation.swift`, `StudioProfileDraftRules.swift` | M1 |
| **F06** | Visual Telemetry & Tabular Metrics | `Sources/PXEStudioApp/StudioTypography.swift`, `StudioNetworkServicesView.swift` | M1 |
| **F07** | Dual-Mode Deterministic DMG Builder | `Scripts/build-dmg.sh` | M2 |
| **F08** | Production Homebrew Cask Pipeline | `Packaging/Homebrew/Casks/ipxease.rb`, `Scripts/generate-homebrew-cask.sh` | M2 |
| **F09** | Sparkle 2 Key Bootstrap & Feed Wiring | `Scripts/setup-sparkle-keys.sh`, `project.yml`, `Resources/App/Info.plist` | M2 |
| **F10** | Unified One-Command Release Publisher | `Scripts/publish-update.sh` | M2 |
| **F11** | In-App Update UX | `Sources/PXEStudioApp/StudioNativeSettingsView.swift`, `StudioUpdateController.swift` | M2 |
| **F12** | Core Invariants & Gate Verification | `Sources/PXEServiceKit/`, `Sources/PXECore/`, `Scripts/check.sh` | M3 |

---

## 3. Tier 1: Feature Coverage (>=5 Tests Per Feature)

### Feature 1: Pro-Utility Design System (F01)
- **TC-T1-F01-01: Pro-Utility Surface Palette Layering**
  - *Source*: `ORIGINAL_REQUEST.md` R1.2, `PROJECT.md` Feature 1
  - *Input*: `StudioPalette.surface`, `.elevatedSurface`, `.hairline` tokens in Light and Dark appearance.
  - *Execution*: Evaluate contrast ratio and non-zero opacity separation across background layers.
  - *Expected*: Layered surfaces produce >=1.1:1 subtle luminance separation without harsh borders; hairline stroke width is exactly 1.0pt.
  - *Command*: `swift test --filter StudioDesignSystemTests`
- **TC-T1-F01-02: Section Container Header Hierarchy**
  - *Source*: `ORIGINAL_REQUEST.md` R1.2
  - *Input*: `StudioSectionContainer` initialized with title, subtitle, and action button.
  - *Execution*: Render container inside SwiftUI hierarchy; inspect accessibility and layout tree.
  - *Expected*: Title uses `StudioTypography.groupTitle`, hairline divider renders between header and body, no container accessibility identifier leaked.
  - *Command*: `swift test --filter StudioDesignSystemTests`
- **TC-T1-F01-03: Elimination of Nested GroupBoxes**
  - *Source*: `ORIGINAL_REQUEST.md` R1.2
  - *Input*: Scan all view files in `Sources/PXEStudioApp/`.
  - *Execution*: Search for `StudioControlRoomGroupBoxStyle` and nested `GroupBox` instances.
  - *Expected*: Zero nested `GroupBox` hierarchies found; structural cards replaced by `StudioSectionContainer`.
  - *Command*: `swift test --filter StudioControlContractTests`
- **TC-T1-F01-04: Base-4 / Base-8 Spacing Scale Conformance**
  - *Source*: `ORIGINAL_REQUEST.md` R1.2, `Sources/PXEStudioApp/StudioSpacing.swift`
  - *Input*: `StudioSpacing.xSmall`, `.small`, `.medium`, `.large`, `.xLarge`, `.page`.
  - *Execution*: Assert integer values are multiples of 4 or 8 (`4, 8, 12, 16, 24, 32`).
  - *Expected*: All spacing values conform to base-4/base-8 rhythm.
  - *Command*: `swift test --filter StudioDesignSystemTests`
- **TC-T1-F01-05: Dark/Light Adaptive Contrast Compliance**
  - *Source*: `ORIGINAL_REQUEST.md` R1.2, WCAG 2.2 AA Contrast
  - *Input*: Primary text against surface backgrounds in both color schemes.
  - *Execution*: Calculate WCAG relative luminance contrast for primary and secondary text tokens.
  - *Expected*: Primary text contrast >= 4.5:1; secondary text contrast >= 3.0:1 in both Light and Dark mode.
  - *Command*: `swift test --filter StudioDesignSystemTests`

### Feature 2: Inspector Unification & Squeeze Elimination (F02)
- **TC-T1-F02-01: Profile Inline Column Elimination**
  - *Source*: `ORIGINAL_REQUEST.md` R1.1, `PROJECT.md` Feature 2
  - *Input*: `StudioBootProfilesView` rendered at window width 1440pt.
  - *Execution*: Inspect view subviews; verify whether a persistent 300pt inline preview column is instantiated concurrently with `StudioStableInspectorColumn`.
  - *Expected*: Inline 300pt preview column is eliminated; preview content is accessed via `StudioStableInspectorColumn` or sheet/popover.
  - *Command*: `swift test --filter InspectorPresentationTests`
- **TC-T1-F02-02: Unified Inspector Tabs in Profiles**
  - *Source*: `ORIGINAL_REQUEST.md` R1.1, `PROJECT.md` Interface Contracts
  - *Input*: Navigate to `.profiles` destination with inspector open.
  - *Execution*: Check inspector content mode and advertised tabs.
  - *Expected*: Inspector presents unified tabs: `Details` and `Boot Menu`.
  - *Command*: `swift test --filter InspectorPresentationTests`
- **TC-T1-F02-03: Max 3-Column Workspace Enforcement**
  - *Source*: `AGENTS.md` 3-Column Maximum Rule, `ORIGINAL_REQUEST.md` R1.1
  - *Input*: Window with Sidebar + Main List + Inspector Column.
  - *Execution*: Measure column hierarchy in `StudioRootView`.
  - *Expected*: At no point does the view hierarchy contain Sidebar + List + Inline Column + Inspector Column simultaneously.
  - *Command*: `swift test --filter StudioLayoutPolicyTests`
- **TC-T1-F02-04: Profile List Width Expansion**
  - *Source*: `ORIGINAL_REQUEST.md` R1.1
  - *Input*: `StudioBootProfilesView` with 20 profile rows at 1200pt width.
  - *Execution*: Verify `profileList` maxWidth expands to fill available viewport.
  - *Expected*: Profile table consumes full available width (`maxWidth: .infinity`), eliminating constrained horizontal squeezing.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T1-F02-05: Inspector Toggle State Persistence**
  - *Source*: `ORIGINAL_REQUEST.md` R1.1, `StudioPreferences.swift`
  - *Input*: Toggle inspector visibility in `StudioAppModel`.
  - *Execution*: Write to `StudioPreferences`, read back from storage.
  - *Expected*: Inspector visibility state persists across model reconnections.
  - *Command*: `swift test --filter StudioPreferencesTests`

### Feature 3: Overview Layout Modernization (F03)
- **TC-T1-F03-01: Overview 320pt Column Squeeze Elimination**
  - *Source*: `ORIGINAL_REQUEST.md` R1.1, R1.3
  - *Input*: `StudioOverviewView` rendered at width < 1000pt.
  - *Execution*: Inspect `ViewThatFits(in: .horizontal)` layout choice.
  - *Expected*: Stacks setup guide and boot menu vertically when horizontal fit is constrained, preventing horizontal clipping.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T1-F03-02: Setup Guide Fluid Width Expansion**
  - *Source*: `ORIGINAL_REQUEST.md` R1.3
  - *Input*: `StudioOverviewSetupGuide` rendered inside wide window (1440pt).
  - *Execution*: Query horizontal layout frame of setup guide.
  - *Expected*: Setup guide expands with `maxWidth: .infinity` rather than a fixed width.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T1-F03-03: Quick Test Boot Configuration Accessibility**
  - *Source*: `ORIGINAL_REQUEST.md` R1.1, `StudioControlID.Overview.testBootConfigure`
  - *Input*: Boot menu card in Overview.
  - *Execution*: Find button with identifier `overview.bootMenu.testBoot`.
  - *Expected*: Actionable button triggers `StudioPhysicalPCBootSheet` or test boot sheet without clipping.
  - *Command*: `swift test --filter StudioControlContractTests`
- **TC-T1-F03-04: Offline Overview Guidance Message**
  - *Source*: `AGENTS.md` Implementation Invariants, `StudioOverviewView.offlineStatusDetail`
  - *Input*: Service in stopped / offline state.
  - *Execution*: Check overview hero text presentation.
  - *Expected*: Hero explains ProxyDHCP mode, router lease authority, and read-only source media.
  - *Command*: `swift test --filter StudioOverviewViewTests`
- **TC-T1-F03-05: Service Details Disclosure Group Isolation**
  - *Source*: `ORIGINAL_REQUEST.md` R1.3, R4
  - *Input*: Expand `Service details` disclosure in Overview.
  - *Execution*: Query service metrics and state badges.
  - *Expected*: Displays TFTP, HTTP, and ProxyDHCP ports and bind status without shifting surrounding layout.
  - *Command*: `swift test --filter ActiveMenuPresentationTests`

### Feature 4: Zero-Clipping Responsive Geometry (F04)
- **TC-T1-F04-01: Minimum Window Size Fit (900×620)**
  - *Source*: `ORIGINAL_REQUEST.md` R1.3, Acceptance Criteria
  - *Input*: Application window constrained to minimum dimensions 900pt × 620pt.
  - *Execution*: Render all 9 root sidebar destinations.
  - *Expected*: No text truncation with ellipses (`...`) mid-word on command buttons or status pills; no horizontal scrollbars in main viewport.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T1-F04-02: Wide Window Layout Fit (1440×900+)**
  - *Source*: `ORIGINAL_REQUEST.md` R1.3, Acceptance Criteria
  - *Input*: Application window set to 1440pt × 900pt and 1728pt × 1117pt.
  - *Execution*: Render Image Library, Profiles, and Network Services.
  - *Expected*: Multi-column grids expand cleanly; Image Library shows up to 4 columns; content width is capped at `studioContentWidth(1220)`.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T1-F04-03: Recipe Authoring Sheet Height Invariant**
  - *Source*: `PROJECT.md` Feature 4 & Interface Contracts
  - *Input*: `StudioRecipeAuthoringView` sheet presentation.
  - *Execution*: Inspect sheet frame dimensions.
  - *Expected*: `idealHeight <= 540`, `maxHeight <= 560`, content is embedded in `ScrollView` preventing vertical clipping on 620pt windows.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T1-F04-04: Windows Servicing Sheet Height Invariant**
  - *Source*: `PROJECT.md` Feature 4 & Interface Contracts
  - *Input*: `StudioWindowsServicingView` sheet presentation.
  - *Execution*: Inspect sheet frame dimensions.
  - *Expected*: `idealHeight <= 540`, `maxHeight <= 560`, scrollable container.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T1-F04-05: Command Strip Adaptive Overflow (`ViewThatFits`)**
  - *Source*: `ORIGINAL_REQUEST.md` R1.3
  - *Input*: Segmented pickers and filter buttons in `StudioBootProfilesView` command strip at width 400pt.
  - *Execution*: Resize available width from 800pt down to 350pt.
  - *Expected*: Wraps or collapses into compact menu pickers without cutting off button text.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`

### Feature 5: Stale Profile Readiness Fix (SW01) (F05)
- **TC-T1-F05-01: Live Ready State Supersedes Historical Draft Warnings**
  - *Source*: `ORIGINAL_REQUEST.md` R1.4, `PROJECT.md` Feature 5 (SW01)
  - *Input*: `StudioBootImage` with `readiness == .ready`, paired with `BootInstallCustomizationProfile` containing `blockedReasons: ["This image was Action Required when draft created"]`.
  - *Execution*: Execute `StudioProfileWorkflowPresentation.authorityReview(image:customization:)`.
  - *Expected*: `review.readiness == .ready`; `review.currentDetail` does NOT contain "Action Required"; `review.savedNotes` preserves historical text.
  - *Command*: `swift test --filter ProfileReadinessStateSeparationTests`
- **TC-T1-F05-02: Live Failure State Remains Visible**
  - *Source*: `ORIGINAL_REQUEST.md` R1.4, `PROJECT.md` SW01
  - *Input*: `StudioBootImage` with `readiness == .actionRequired`, note `"Checksum mismatch"`.
  - *Execution*: Execute `StudioProfileWorkflowPresentation.authorityReview(image:customization:)`.
  - *Expected*: `review.readiness == .actionRequired`; `review.currentDetail` reflects the live checksum error.
  - *Command*: `swift test --filter ProfileReadinessStateSeparationTests`
- **TC-T1-F05-03: Enabled Profile Save Rejection on Unready Media**
  - *Source*: `Sources/PXEStudioApp/StudioProfileDraftRules.swift`, `ORIGINAL_REQUEST.md` R1.4
  - *Input*: `BootProfile` with `isEnabled == true`, image with `readiness == .actionRequired`.
  - *Execution*: Invoke `StudioProfileDraftRules.profileForPersistence(...)`.
  - *Expected*: Throws `CatalogMetadataContractError.invalid` indicating profile cannot be enabled until image is Ready.
  - *Command*: `swift test --filter ProfileReadinessStateSeparationTests`
- **TC-T1-F05-04: Disabled Draft Save Admitted on Unready Media**
  - *Source*: `Sources/PXEStudioApp/StudioProfileDraftRules.swift`, `PROJECT.md` SW01
  - *Input*: `BootProfile` with `isEnabled == false`, image with `readiness == .actionRequired`.
  - *Execution*: Invoke `StudioProfileDraftRules.profileForPersistence(...)`.
  - *Expected*: Succeeds without error, allowing draft authoring before media preparation completes.
  - *Command*: `swift test --filter ProfileReadinessStateSeparationTests`
- **TC-T1-F05-05: Clearing Stale Media Blockers on Reinspection**
  - *Source*: `PROJECT.md` Interface Contracts (SW01)
  - *Input*: Profile draft with saved media-level blockers; image reinspected and updated to `.ready`.
  - *Execution*: Materialize review and banner presentation in `StudioBootProfilesView`.
  - *Expected*: Active UI banner displays green `Ready` status; stale blocker alert is completely cleared.
  - *Command*: `swift test --filter ProfileReadinessStateSeparationTests`

### Feature 6: Visual Telemetry & Tabular Metrics (F06)
- **TC-T1-F06-01: Monospaced Digits in Transfer Speeds**
  - *Source*: `ORIGINAL_REQUEST.md` R1.4, `StudioTypography.swift`
  - *Input*: Active TFTP/HTTP download reporting `14.2 MB/s`.
  - *Execution*: Format rate string using `StudioTypography.monospacedMetrics`.
  - *Expected*: String uses tabular/monospaced digits attribute to prevent horizontal jitter during rapid metric changes.
  - *Command*: `swift test --filter StudioTypographyTests`
- **TC-T1-F06-02: Tabular Port & Packet Counters**
  - *Source*: `ORIGINAL_REQUEST.md` R1.4
  - *Input*: Network service telemetry (DHCP packets: 1,420; TFTP RRQ: 350; HTTP GET: 89).
  - *Execution*: Render counters inside `StudioNetworkServicesView`.
  - *Expected*: Numerical columns align on decimal/digit boundaries with equal digit widths.
  - *Command*: `swift test --filter StudioTypographyTests`
- **TC-T1-F06-03: Storage Reserve Metric Formatting**
  - *Source*: `AGENTS.md` 10 GiB Storage Reserve, `ORIGINAL_REQUEST.md` R1.4
  - *Input*: Free volume storage `42.5 GB / 500.0 GB (10.0 GB reserved)`.
  - *Execution*: Render storage status bar in Settings/Overview.
  - *Expected*: Displays byte quantities with exact 1-decimal-place precision and non-clipping labels.
  - *Command*: `swift test --filter BootStorageStatusTests`
- **TC-T1-F06-04: Monospaced MAC & IP Address Formatting**
  - *Source*: `ORIGINAL_REQUEST.md` R1.4, `Sources/PXECore/NetworkAndPath.swift`
  - *Input*: Client MAC `00:1A:2B:3C:4D:5E` and IP `192.168.1.150`.
  - *Execution*: Render in `StudioOverviewClients` and `StudioDevicesView`.
  - *Expected*: Address uses font trait `.monospaced` with uniform character pitch.
  - *Command*: `swift test --filter StudioTypographyTests`
- **TC-T1-F06-05: Status Pill Badge Geometry**
  - *Source*: `ORIGINAL_REQUEST.md` R1.4, `Sources/PXEStudioApp/StudioStatusPill.swift`
  - *Input*: Status values: `Ready`, `Action Required`, `Verifying`, `Offline`.
  - *Execution*: Measure pill height and horizontal padding.
  - *Expected*: Fixed compact height (20pt), horizontal padding 8pt, rounded capsule geometry.
  - *Command*: `swift test --filter StudioDesignSystemTests`

### Feature 7: Dual-Mode Deterministic DMG Builder (F07)
- **TC-T1-F07-01: Script Execution with `--help`**
  - *Source*: `ORIGINAL_REQUEST.md` R2.2, `PROJECT.md` Feature 7
  - *Input*: `./Scripts/build-dmg.sh --help`.
  - *Execution*: Run script in subshell.
  - *Expected*: Exits `0`, prints usage documenting `--mode local|release`, `--pkg`, and `--output-dir`.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F07-02: Local Mode (`--mode local`) Uncompressed/Ad-Hoc Build**
  - *Source*: `ORIGINAL_REQUEST.md` R2.2
  - *Input*: Dummy `.pkg` installer input; invoke `./Scripts/build-dmg.sh --mode local --pkg <path>`.
  - *Execution*: Build DMG artifact in temporary directory.
  - *Expected*: Exits `0`, emits `IPXease-<version>-<build>.dmg` and companion `.sha256` checksum file.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F07-03: UDZO Compression Format Verification**
  - *Source*: `ORIGINAL_REQUEST.md` R2.2
  - *Input*: Generated `.dmg` file.
  - *Execution*: Inspect disk image header using `hdiutil imageinfo`.
  - *Expected*: Format is `UDZO` (zlib-compressed read-only disk image).
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F07-04: DMG Volume Structure & Companion Assets**
  - *Source*: `ORIGINAL_REQUEST.md` R2.2
  - *Input*: Mount generated `.dmg` using `hdiutil attach -nobrowse -readonly`.
  - *Execution*: Inspect volume contents at mount point.
  - *Expected*: Contains `IPXease.pkg`, `README.txt`, and `Uninstall IPXease.command` (or helper).
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F07-05: Release Mode Rejection on Missing Developer ID**
  - *Source*: `ORIGINAL_REQUEST.md` R2.2, `Scripts/release-security.sh`
  - *Input*: `./Scripts/build-dmg.sh --mode release` without `DEVELOPER_ID_APPLICATION` / `TEAM_ID`.
  - *Execution*: Run script without signing identities.
  - *Expected*: Fails closed with non-zero exit code and explicit error message requiring Developer ID.
  - *Command*: `swift test --filter DistributionScriptContractTests`

### Feature 8: Production Homebrew Cask Pipeline (F08)
- **TC-T1-F08-01: Ruby Syntax Validation (`ruby -c`)**
  - *Source*: `ORIGINAL_REQUEST.md` R2.3, `PROJECT.md` Feature 8
  - *Input*: `Packaging/Homebrew/Casks/ipxease.rb`.
  - *Execution*: Execute `/usr/bin/ruby -c Packaging/Homebrew/Casks/ipxease.rb`.
  - *Expected*: Exits `0`, stdout outputs `"Syntax OK"`.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F08-02: Cask Generator Script Syntax & Help**
  - *Source*: `ORIGINAL_REQUEST.md` R2.3, `PROJECT.md` Feature 8
  - *Input*: `./Scripts/generate-homebrew-cask.sh --help`.
  - *Execution*: Execute script with help flag.
  - *Expected*: Exits `0`, documents `--version`, `--build`, `--sha256`, and `--verify`.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F08-03: Cask Installer Artifact Declaration (`pkg`)**
  - *Source*: `ORIGINAL_REQUEST.md` R2.3
  - *Input*: Contents of `Packaging/Homebrew/Casks/ipxease.rb`.
  - *Execution*: Search for pkg installer stanza.
  - *Expected*: Contains `pkg "IPXease-#{version}-#{version.csv.second}.pkg"` or matched naming formula.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F08-04: Cask Complete Uninstall Stanza**
  - *Source*: `ORIGINAL_REQUEST.md` R2.3
  - *Input*: Contents of `Packaging/Homebrew/Casks/ipxease.rb`.
  - *Execution*: Validate `uninstall` stanza keys and entries.
  - *Expected*: Contains `launchctl: "dev.pxestudio.daemon"`, `pkgutil: ["dev.pxestudio.app.component", "dev.pxestudio.installer"]`, and `delete: "/Applications/IPXease.app"`.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F08-05: Cask Complete Zap Stanza**
  - *Source*: `ORIGINAL_REQUEST.md` R2.3
  - *Input*: Contents of `Packaging/Homebrew/Casks/ipxease.rb`.
  - *Execution*: Validate `zap trash:` items.
  - *Expected*: Contains `~/Library/Application Support/PXEase`, `~/Library/Caches/PXEase`, `~/Library/Preferences/dev.pxestudio.app.plist`.
  - *Command*: `swift test --filter DistributionScriptContractTests`

### Feature 9: Sparkle 2 Key Bootstrap & Feed Wiring (F09)
- **TC-T1-F09-01: Key Generator Script Syntax & Mode Checks**
  - *Source*: `ORIGINAL_REQUEST.md` R3.1, `PROJECT.md` Feature 9
  - *Input*: `./Scripts/setup-sparkle-keys.sh --help` and `/bin/zsh -n Scripts/setup-sparkle-keys.sh`.
  - *Execution*: Parse script syntax and run help query.
  - *Expected*: Syntax is valid zsh; help documents key generation and injection.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F09-02: Private Key POSIX Permission Enforcement (0600)**
  - *Source*: `ORIGINAL_REQUEST.md` R3.1
  - *Input*: Key generation to target private key path.
  - *Execution*: Inspect file mode of emitted `sparkle_ed25519_private.key`.
  - *Expected*: File mode is strictly `0600` (`-rw-------`), readable only by current user.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F09-03: 32-Byte Ed25519 Public Key Decoding**
  - *Source*: `ORIGINAL_REQUEST.md` R3.1, `StudioUpdateConfiguration.swift`
  - *Input*: Emitted base64 public key from `setup-sparkle-keys.sh`.
  - *Execution*: Decode base64 string to `Data`.
  - *Expected*: Decoded byte count is exactly 32 bytes (256-bit Ed25519 public key).
  - *Command*: `swift test --filter SparkleUpdateConfigurationE2ETests`
- **TC-T1-F09-04: XcodeGen `project.yml` Sparkle Settings Injection**
  - *Source*: `ORIGINAL_REQUEST.md` R3.1, `project.yml`
  - *Input*: `project.yml` file content.
  - *Execution*: Search for `PXE_STUDIO_SPARKLE_FEED_URL` and `PXE_STUDIO_SPARKLE_PUBLIC_ED_KEY`.
  - *Expected*: Settings exist under target configuration; default URL is `https://github.com/T-J-X/IPXease/releases/latest/download/appcast.xml`.
  - *Command*: `swift test --filter SparkleUpdateConfigurationE2ETests`
- **TC-T1-F09-05: Info.plist Runtime Configuration Resolution (`.configured`)**
  - *Source*: `ORIGINAL_REQUEST.md` R3.1, Acceptance Criteria
  - *Input*: Info.plist dictionary containing valid `SUFeedURL`, `SUPublicEDKey`, and `CFBundleVersion`.
  - *Execution*: Instantiate `StudioUpdateConfiguration(infoDictionary:)`.
  - *Expected*: `configuration.isConfigured == true`; `configuration.issue == nil`.
  - *Command*: `swift test --filter SparkleUpdateConfigurationE2ETests`

### Feature 10: Unified One-Command Release Publisher (F10)
- **TC-T1-F10-01: Publisher Script Syntax & CLI Flags**
  - *Source*: `ORIGINAL_REQUEST.md` R3.2, `PROJECT.md` Feature 10
  - *Input*: `./Scripts/publish-update.sh --help`.
  - *Execution*: Run script with help option.
  - *Expected*: Exits `0`, documents `--mode local|release`, `--dry-run`, `--mirror-website`, and `--publish-github`.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F10-02: Dry-Run Mode Execution (`--dry-run`)**
  - *Source*: `ORIGINAL_REQUEST.md` R3.2
  - *Input*: `./Scripts/publish-update.sh --mode local --dry-run`.
  - *Execution*: Execute script in dry-run mode.
  - *Expected*: Validates prerequisites, logs planned staging actions, does not alter release branches or publish to GitHub, exits `0`.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F10-03: Coordinated Appcast Generation & Signing**
  - *Source*: `ORIGINAL_REQUEST.md` R3.2, `Scripts/generate-appcast.sh`
  - *Input*: Release publisher staging update archive.
  - *Execution*: Verify invocation of `Scripts/generate-appcast.sh`.
  - *Expected*: Produces valid XML with Sparkle namespace, enclosure length, edSignature, and matching `.sha256`.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F10-04: Homebrew Cask Automatic Field Updating**
  - *Source*: `ORIGINAL_REQUEST.md` R3.2
  - *Input*: Publisher run with specified version, build, and artifact hash.
  - *Execution*: Check diff on `Packaging/Homebrew/Casks/ipxease.rb`.
  - *Expected*: Version, build number, URL, and SHA-256 strings in cask file match release artifacts exactly.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T1-F10-05: Website Update Mirroring**
  - *Source*: `ORIGINAL_REQUEST.md` R3.2
  - *Input*: Invoke with `--mirror-website` when `/Users/terry/Documents/IPXease/IPXease-Website` exists.
  - *Execution*: Check target directory `/Users/terry/Documents/IPXease/IPXease-Website/public/updates/`.
  - *Expected*: Copies `appcast.xml` and release metadata JSON into web public directory.
  - *Command*: `swift test --filter DistributionScriptContractTests`

### Feature 11: In-App Update UX (F11)
- **TC-T1-F11-01: Update Channel Display in Settings**
  - *Source*: `ORIGINAL_REQUEST.md` R3.3, `StudioNativeSettingsView.swift`
  - *Input*: Settings -> General tab with `StudioUpdateConfiguration` active.
  - *Execution*: Inspect update channel indicator view.
  - *Expected*: Displays channel as `"Stable"`, shows current build number and feed host.
  - *Command*: `swift test --filter StudioSettingsFlowPresentationTests`
- **TC-T1-F11-02: Check for Updates Button Action State**
  - *Source*: `ORIGINAL_REQUEST.md` R3.3, `StudioUpdateController.swift`
  - *Input*: Updater idle with valid network connection.
  - *Execution*: Query `model.updater.canCheckForUpdates`.
  - *Expected*: Returns `true`; button is enabled and actionable.
  - *Command*: `swift test --filter StudioUpdateControllerTests`
- **TC-T1-F11-03: Updater Blocked When Daemon is Active**
  - *Source*: `ORIGINAL_REQUEST.md` R3.3, R4, `StudioUpdateControllerTests.swift`
  - *Input*: Background service snapshot with `activeWorkCount > 0`.
  - *Execution*: Call `model.checkForUpdates()`.
  - *Expected*: Updater check is safely deferred; error explains service work is active.
  - *Command*: `swift test --filter StudioUpdateControllerTests`
- **TC-T1-F11-04: Monotonic Version Upgrade Acceptance**
  - *Source*: `ORIGINAL_REQUEST.md` R3.3, `StudioUpdateController.swift`
  - *Input*: Current build `"13"`; candidate update `"14.0"`.
  - *Execution*: `configuration.permitsUpgrade(to: "14.0")`.
  - *Expected*: Returns `true`.
  - *Command*: `swift test --filter SparkleUpdateConfigurationE2ETests`
- **TC-T1-F11-05: Downgrade / Non-Numeric Candidate Rejection**
  - *Source*: `ORIGINAL_REQUEST.md` R3.3
  - *Input*: Current build `"13"`; candidate `"12"`, `"13"`, or `"14.0-alpha"`.
  - *Execution*: `configuration.permitsUpgrade(to:)`.
  - *Expected*: Returns `false` for all non-strictly-monotonic candidates.
  - *Command*: `swift test --filter SparkleUpdateConfigurationE2ETests`

### Feature 12: Core Invariants & Gate Verification (F12)
- **TC-T1-F12-01: In-Process Studio Service Default Invariant**
  - *Source*: `AGENTS.md` Implementation Invariants, `Sources/PXEStudioApp/StudioService.swift`
  - *Input*: `StudioServiceEnvironment.makeDefault()`.
  - *Execution*: Query concrete type of returned facade across varied environment flags.
  - *Expected*: Returned object is strictly `InProcessStudioService`.
  - *Command*: `swift test --filter ProductionCompositionTests`
- **TC-T1-F12-02: ProxyDHCP-Only Configuration Invariant**
  - *Source*: `AGENTS.md` Implementation Invariants, `Sources/PXECore/DNSMasqConfigRenderer.swift`
  - *Input*: Render dnsmasq configuration from `DHCPConfiguration`.
  - *Execution*: Inspect rendered string lines.
  - *Expected*: Contains `port=0` (DNS disabled) and `dhcp-range=...,proxy,...` (no address leases offered).
  - *Command*: `swift test --filter RendererTests`
- **TC-T1-F12-03: Read-Only ISO File Descriptor Security Invariant**
  - *Source*: `AGENTS.md` Implementation Invariants, `ReadOnlyISODescriptorVerifier.swift`
  - *Input*: File descriptors opened with `O_RDWR` or `O_WRONLY`.
  - *Execution*: Pass to `ReadOnlyISODescriptorVerifier.validate(...)`.
  - *Expected*: Immediately rejected with `ServiceError.importFailed`.
  - *Command*: `swift test --filter ReadOnlyISODescriptorVerifierTests`
- **TC-T1-F12-04: 10 GiB Storage Reserve Enforcement**
  - *Source*: `AGENTS.md` Implementation Invariants, `BootPayloadStorageBudget.swift`
  - *Input*: Payload allocation request when free disk space is 10.5 GiB and requested size is 1.0 GiB.
  - *Execution*: Evaluate `BootPayloadStorageBudget.reservePayload(...)`.
  - *Expected*: Throws `BootPayloadStorageBudgetError.capacityExceeded`, preserving the 10 GiB reserve.
  - *Command*: `swift test --filter BootPayloadStorageBudgetTests`
- **TC-T1-F12-05: Repository Gate Execution (`make check`)**
  - *Source*: `AGENTS.md` Build and verification, `Scripts/check.sh`
  - *Input*: Repository root working copy.
  - *Execution*: Run `make check`.
  - *Expected*: All 8 phases pass with exit code `0`.
  - *Command*: `make check`

---

## 4. Tier 2: Boundary & Corner Cases (>=5 Tests Per Feature)

### Feature 1: Pro-Utility Design System (F01)
- **TC-T2-F01-01: Zero-Width Container Resize Stress**
  - *Input*: Container proposed width = 0.0pt.
  - *Expected*: Clamps gracefully to 0 without division by zero, NaN frames, or AppKit constraint exceptions.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T2-F01-02: Ultra-Wide Container Resize Stress (4000pt 8K Display)**
  - *Input*: Container proposed width = 4000.0pt.
  - *Expected*: Content width caps at `1220pt` via `studioContentWidth`; margins expand symmetrically.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T2-F01-03: Extremely Long Section Header Titles**
  - *Input*: 500-character single-line string with no spaces in `StudioPageHeader`.
  - *Expected*: Wraps or truncates with tail truncation without pushing action buttons off screen.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T2-F01-04: Empty Section Container (Zero Children)**
  - *Input*: `StudioSectionContainer` with empty view builder body `{}`.
  - *Expected*: Renders header and hairline cleanly without crashing or negative height calculation.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T2-F01-05: High-Contrast Accessibility Mode Activation**
  - *Input*: macOS Accessibility `Increase Contrast` active.
  - *Expected*: Hairlines and borders increase contrast opacity; text tokens adopt high-contrast palette.
  - *Command*: `swift test --filter StudioDesignSystemTests`

### Feature 2: Inspector Unification & Squeeze Elimination (F02)
- **TC-T2-F02-01: Breakpoint Jitter Hysteresis Boundary (1020pt ± 1pt)**
  - *Input*: Sequence of width proposals: `1021 -> 1019 -> 1020 -> 1018 -> 1022`.
  - *Expected*: Inspector does not cycle open/close during sub-pixel negotiation; monotonic transition.
  - *Command*: `swift test --filter StudioLayoutPolicyTests`
- **TC-T2-F02-02: Inspector Open at Minimum Window Width (900pt)**
  - *Input*: Window width 900pt, inspector toggle forced to open.
  - *Expected*: Main content width reduces cleanly; minimal detail width rule ensures list remains operable.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T2-F02-03: Rapid Consecutive Inspector Toggles**
  - *Input*: 100 alternating `isPresented` changes within 100ms.
  - *Expected*: No state desynchronization or deadlock; final state matches last requested value.
  - *Command*: `swift test --filter InspectorPresentationTests`
- **TC-T2-F02-04: Empty Selection Inspector State**
  - *Input*: Profile list with 0 profiles selected (`selectedProfileID = nil`).
  - *Expected*: Inspector displays `ContentUnavailableView("No Profile Selected")` without crashing.
  - *Command*: `swift test --filter InspectorPresentationTests`
- **TC-T2-F02-05: Inspector Hidden with Active Selection**
  - *Input*: Profile selected, inspector hidden.
  - *Expected*: Selection remains preserved in model and reappears when inspector is re-opened.
  - *Command*: `swift test --filter InspectorPresentationTests`

### Feature 3: Overview Layout Modernization (F03)
- **TC-T2-F03-01: Overview at Extreme Narrow Width (600pt Sheet/Split)**
  - *Input*: Viewport width 600pt.
  - *Expected*: Fallback vertical stack activates; all buttons retain minimum tap target >= 28pt.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T2-F03-02: Zero Boot Profiles in Overview Boot Menu**
  - *Input*: Empty profile snapshot.
  - *Expected*: Overview boot menu shows friendly empty state with direct action to create profile.
  - *Command*: `swift test --filter StudioOverviewViewTests`
- **TC-T2-F03-03: Max Boot Profiles in Overview Boot Menu (100+ Profiles)**
  - *Input*: Snapshot with 150 boot profiles.
  - *Expected*: Boot menu previews top active profiles with scroll/counter without lagging UI.
  - *Command*: `swift test --filter StudioOverviewViewTests`
- **TC-T2-F03-04: Network Interface Flapping in Overview**
  - *Input*: Active interface changes between `en0`, `en1`, and `nil` within 500ms.
  - *Expected*: Telemetry badge updates smoothly without nil-unwrap crashes or layout jitter.
  - *Command*: `swift test --filter StudioOverviewViewTests`
- **TC-T2-F03-05: Activity Stream Rapid Event Flooding**
  - *Input*: 10,000 log events sent to `model.snapshot.activity`.
  - *Expected*: Overview previews strictly top 3 events; memory stays bounded.
  - *Command*: `swift test --filter StudioOverviewViewTests`

### Feature 4: Zero-Clipping Responsive Geometry (F04)
- **TC-T2-F04-01: Compact Window Boundary (900×620 Exact)**
  - *Input*: Frame `(900, 620)`.
  - *Expected*: Window content fits without clipping title bars, search bars, or bottom status strips.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T2-F04-02: Sub-Minimum Window Boundary (850×580 Clamping)**
  - *Input*: Window resize attempt below `900×620`.
  - *Expected*: Window manager clamps frame to minimum `900×620`; layout rules prevent sub-minimum collapse.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T2-F04-03: Recipe Authoring Sheet Inside 620pt Window**
  - *Input*: Sheet opened when host window height is exactly 620pt.
  - *Expected*: Sheet height <= 540pt leaves >= 80pt window margin; action buttons remain on-screen.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T2-F04-04: Windows Servicing Sheet with 50 Drivers**
  - *Input*: Driver injection list populated with 50 items.
  - *Expected*: Internal table scrolls vertically; sheet frame does not expand beyond maximum height (560pt).
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`
- **TC-T2-F04-05: ISO Folders Sheet with Long UNC/POSIX Paths**
  - *Input*: Folder path with 300 characters (`/Volumes/Very/Long/Path/...`).
  - *Expected*: Middle truncation on path text preserves folder name and root mount without clipping controls.
  - *Command*: `swift test --filter StudioLayoutGeometryE2ETests`

### Feature 5: Stale Profile Readiness Fix (SW01) (F05)
- **TC-T2-F05-01: Profile with Nil Image ID**
  - *Input*: `BootProfile` whose referenced `imageID` does not exist in catalog.
  - *Expected*: `authorityReview` reports `.actionRequired` with "Image missing or unreferenced" and disables Enable button.
  - *Command*: `swift test --filter ProfileReadinessStateSeparationTests`
- **TC-T2-F05-02: Image Transitioning from Action Required to Ready**
  - *Input*: Profile initially created with broken ISO; ISO re-imported and verified Ready.
  - *Expected*: Saved historical notes in draft profile remain unchanged on disk, but active UI banner flips immediately to Ready.
  - *Command*: `swift test --filter ProfileReadinessStateSeparationTests`
- **TC-T2-F05-03: Profile with 100 Stale Blocker Strings**
  - *Input*: Draft customization profile loaded with 100 distinct historical blocker messages.
  - *Expected*: When live image is Ready, all 100 stale blockers are suppressed from active blockers list.
  - *Command*: `swift test --filter ProfileReadinessStateSeparationTests`
- **TC-T2-F05-04: Empty Name Profile Draft**
  - *Input*: Profile name containing only whitespace `"   "`.
  - *Expected*: `profileForPersistence` throws invalid metadata error; cannot save blank name.
  - *Command*: `swift test --filter ProfileReadinessStateSeparationTests`
- **TC-T2-F05-05: Special Characters & Unicode in Profile Name**
  - *Input*: Profile name `"Windows 11 🚀 (Test & Lab / Dev)"`.
  - *Expected*: Materializes and persists cleanly; character encoding preserved across SQLite catalog and UI.
  - *Command*: `swift test --filter ProfileReadinessStateSeparationTests`

### Feature 6: Visual Telemetry & Tabular Metrics (F06)
- **TC-T2-F06-01: Zero Transfer Speed (0.0 B/s)**
  - *Input*: Idle service throughput.
  - *Expected*: Formats cleanly as `"0 B/s"` without negative numbers or NaN.
  - *Command*: `swift test --filter StudioTypographyTests`
- **TC-T2-F06-02: Maximum Transfer Speed (10.0 GB/s on 100GbE)**
  - *Input*: Throughput `10_737_418_240` bytes/sec.
  - *Expected*: Formats as `"10.00 GB/s"` with uniform tabular digit width.
  - *Command*: `swift test --filter StudioTypographyTests`
- **TC-T2-F06-03: Integer Overflow Stress in Packet Counters**
  - *Input*: Counter value `UInt64.max`.
  - *Expected*: Formats using localized grouped separators without integer overflow crash.
  - *Command*: `swift test --filter StudioTypographyTests`
- **TC-T2-F06-04: Non-Standard Subnet Netmasks**
  - *Input*: Subnets `/31` (`255.255.255.254`) and `/16` (`255.255.0.0`).
  - *Expected*: Renders correctly in tabular columns without misaligning neighbor rows.
  - *Command*: `swift test --filter NetworkAndPathTests`
- **TC-T2-F06-05: Unknown Network Interface State**
  - *Input*: Interface reporting unknown link speed or carrier state.
  - *Expected*: Telemetry displays `"—"` or `"Disconnected"` without clipping badge frame.
  - *Command*: `swift test --filter StudioTypographyTests`

### Feature 7: Dual-Mode Deterministic DMG Builder (F07)
- **TC-T2-F07-01: Non-Existent Input PKG Path**
  - *Input*: `./Scripts/build-dmg.sh --pkg /tmp/does-not-exist.pkg`.
  - *Expected*: Fails immediately with exit code > 0 and explicit message that input pkg was not found.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F07-02: Input Path Containing Spaces and Quotes**
  - *Input*: Input pkg path with spaces: `/tmp/Test Space/IPXease-1.0.0 (Beta).pkg`.
  - *Expected*: Script handles shell quoting safely; DMG builds without word-splitting errors.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F07-03: Read-Only Output Directory**
  - *Input*: `--output-dir /var/root/forbidden`.
  - *Expected*: Fails cleanly with permission error; does not leave orphan temporary mount points.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F07-04: Signal Trapping on SIGINT during `hdiutil`**
  - *Input*: Send SIGINT (Ctrl-C) to `build-dmg.sh` during image compression.
  - *Expected*: Exit trap unmounts temporary volume and deletes intermediate DMG files.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F07-05: Deterministic Checksum Repeatability**
  - *Input*: Run `./Scripts/build-dmg.sh --mode local` twice on identical inputs.
  - *Expected*: Header and layout payload generate matching file content and verified structure.
  - *Command*: `swift test --filter DistributionScriptContractTests`

### Feature 8: Production Homebrew Cask Pipeline (F08)
- **TC-T2-F08-01: Empty SHA-256 Input to Generator**
  - *Input*: `./Scripts/generate-homebrew-cask.sh --sha256 ""`.
  - *Expected*: Fails validation; requires 64-character hexadecimal SHA-256 string.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F08-02: Malformed SHA-256 Input (Non-Hex Characters)**
  - *Input*: `--sha256 "zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz"`.
  - *Expected*: Rejects invalid hex digest with exit code > 0.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F08-03: Pre-Release Version Number Formatting**
  - *Input*: Version `"1.0.0-rc.1"`, build `"142"`.
  - *Expected*: Cask DSL formats version string correctly according to Homebrew conventions.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F08-04: Verify Flag Rejection on Hash Mismatch**
  - *Input*: Generator run with `--verify` against mock DMG whose actual hash != specified hash.
  - *Expected*: Generator fails verification and refuses to update cask file.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F08-05: Existing Cask Backup on Generation**
  - *Input*: Existing `Packaging/Homebrew/Casks/ipxease.rb` present before run.
  - *Expected*: Script updates file atomically without leaving partially written corrupt files.
  - *Command*: `swift test --filter DistributionScriptContractTests`

### Feature 9: Sparkle 2 Key Bootstrap & Feed Wiring (F09)
- **TC-T2-F09-01: Key Init When Private Key File Already Exists**
  - *Input*: Target key path already exists.
  - *Expected*: Does NOT overwrite existing key unless `--force` is explicitly specified; protects existing keys.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F09-02: Malformed Existing Private Key (Truncated File)**
  - *Input*: Private key file contains only 10 bytes instead of 32/64 bytes.
  - *Expected*: Fails closed with warning that key file is corrupted.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F09-03: HTTP Feed URL Rejection in Update Configuration**
  - *Input*: `SUFeedURL` = `"http://insecure.example.com/appcast.xml"`.
  - *Expected*: `StudioUpdateConfiguration` marks configuration invalid; updater refuses insecure feed.
  - *Command*: `swift test --filter SparkleUpdateConfigurationE2ETests`
- **TC-T2-F09-04: Feed URL with Embedded Basic Auth**
  - *Input*: `SUFeedURL` = `"https://admin:pass@example.com/appcast.xml"`.
  - *Expected*: Rejects credentialed URLs to prevent credential leakage.
  - *Command*: `swift test --filter SparkleUpdateConfigurationE2ETests`
- **TC-T2-F09-05: Feed URL with Query Strings and Anchors**
  - *Input*: `SUFeedURL` = `"https://example.com/appcast.xml?feed=alpha#latest"`.
  - *Expected*: Rejects query and fragment to guarantee immutable feed canonicalization.
  - *Command*: `swift test --filter SparkleUpdateConfigurationE2ETests`

### Feature 10: Unified One-Command Release Publisher (F10)
- **TC-T2-F10-01: Dirty Working Tree Safety Gate**
  - *Input*: Modified uncommitted files in repository; invoke `publish-update.sh --mode release`.
  - *Expected*: Aborts before building, warning that release requires clean git tree.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F10-02: Missing GitHub CLI (`gh`) in `--publish-github`**
  - *Input*: `PATH` without `gh` binary; invoke `--publish-github`.
  - *Expected*: Fails with actionable message instructing user to install `gh`.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F10-03: Website Directory Path Not Present**
  - *Input*: `--mirror-website` specified, but website path does not exist.
  - *Expected*: Logs warning that website directory was not found; skips mirror without aborting release build.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F10-04: Unsigned Appcast Detection**
  - *Input*: Appcast generated without valid Ed25519 signature.
  - *Expected*: `pxe_verify_appcast_signatures` fails and halts publisher before distribution.
  - *Command*: `swift test --filter DistributionScriptContractTests`
- **TC-T2-F10-05: Failure Cascading Cleanup**
  - *Input*: Simulation of failure during `.dmg` creation after `.pkg` succeeded.
  - *Expected*: Clean-up trap removes incomplete staging directories and resets temporary state.
  - *Command*: `swift test --filter DistributionScriptContractTests`

### Feature 11: In-App Update UX (F11)
- **TC-T2-F11-01: Missing CFBundleVersion in Info.plist**
  - *Input*: Info.plist dictionary missing `CFBundleVersion`.
  - *Expected*: Configuration invalid; reports non-monotonic version issue.
  - *Command*: `swift test --filter SparkleUpdateConfigurationE2ETests`
- **TC-T2-F11-02: Non-Numeric Version Characters in Candidate**
  - *Input*: Candidate version `"v1.2.3-beta+2026"`.
  - *Expected*: `StudioBuildNumber` parses numeric prefix or rejects non-numeric version safely.
  - *Command*: `swift test --filter SparkleUpdateConfigurationE2ETests`
- **TC-T2-F11-03: Updater Invocation While Helper is Busy**
  - *Input*: Helper reporting status `.busy`.
  - *Expected*: Check for Updates button is disabled or action prompts wait.
  - *Command*: `swift test --filter StudioUpdateControllerTests`
- **TC-T2-F11-04: Network Timeout During Update Check**
  - *Input*: Network drop or timeout during feed fetch.
  - *Expected*: UI displays clear error banner ("Unable to connect to update server") without crashing.
  - *Command*: `swift test --filter StudioUpdateControllerTests`
- **TC-T2-F11-05: Appcast XML with Zero Items**
  - *Input*: Feed returns valid XML containing `<channel>` with 0 `<item>` tags.
  - *Expected*: Reports app is up to date; does not trigger update alert.
  - *Command*: `swift test --filter StudioUpdateControllerTests`

### Feature 12: Core Invariants & Gate Verification (F12)
- **TC-T2-F12-01: Privileged Daemon Launchd Property List Linting**
  - *Input*: `Resources/Helper/dev.pxestudio.daemon.plist`.
  - *Expected*: `plutil -lint` passes; `Label` is `dev.pxestudio.daemon`; `MachServices` is present.
  - *Command*: `swift test --filter ReleaseToolingTests`
- **TC-T2-F12-02: ISO Descriptor Directory Injection Attempt**
  - *Input*: File descriptor pointing to a directory (`S_IFDIR`).
  - *Expected*: `ReadOnlyISODescriptorVerifier` rejects descriptor with `ServiceError.importFailed`.
  - *Command*: `swift test --filter ReadOnlyISODescriptorVerifierTests`
- **TC-T2-F12-03: Zero-Byte ISO File Handling**
  - *Input*: Read-only descriptor pointing to an empty file (0 bytes).
  - *Expected*: Rejects file during identification without buffer underflow or index out of range.
  - *Command*: `swift test --filter ReadOnlyISODescriptorVerifierTests`
- **TC-T2-F12-04: Concurrent Payload Budget Reservations**
  - *Input*: 10 parallel reservation tasks totaling 50 GiB on volume with 52 GiB free (10 GiB reserve).
  - *Expected*: Admitted reservations strictly fit within 42 GiB; excess tasks fail closed with `capacityExceeded`.
  - *Command*: `swift test --filter BootPayloadStorageBudgetTests`
- **TC-T2-F12-05: Universal Binary Slice Integrity (`arm64` + `x86_64`)**
  - *Input*: Built `IPXease.app/Contents/MacOS/IPXease` and embedded helper binaries.
  - *Expected*: `lipo -info` confirms both `arm64` and `x86_64` architectures are present on every binary slice.
  - *Command*: `swift test --filter ReleaseToolingTests`

---

## 5. Tier 3: Cross-Feature Combinations

- **TC-T3-COMB-01: Inspector Toggling During Active Route Navigation**
  - *Features*: F02 (Inspector Unification) + F04 (Responsive Geometry)
  - *Scenario*: Operator navigates through `.overview -> .images -> .profiles -> .network` while toggling the Inspector column open and closed at width 1020pt.
  - *Expected*: Navigation split view does not trigger constraint recursion exceptions; inspector content adapts smoothly to current route.
- **TC-T3-COMB-02: Profile Saving While Service Daemon is Actively Booting Client**
  - *Features*: F05 (Profile Readiness) + F12 (Core Invariants)
  - *Scenario*: Operator modifies a disabled draft profile in `StudioProfileEditor` while `InProcessStudioService` is actively serving PXE boot files.
  - *Expected*: Profile save completes atomically via catalog transaction; live TFTP streaming is not interrupted; storage reserve remains preserved.
- **TC-T3-COMB-03: Window Resizing Between 900×620 and 1440×900 with Modal Sheet Open**
  - *Features*: F04 (Responsive Geometry) + F01 (Design System)
  - *Scenario*: Operator resizes host window while `StudioRecipeAuthoringView` or `StudioSetupAssistantView` is presented.
  - *Expected*: Sheet maintains centering and maximum bounds (`<= 540pt`), inner content adapts scroll view without clipping modal controls.
- **TC-T3-COMB-04: DMG Creation Coordinated with Sparkle Appcast Generation**
  - *Features*: F07 (DMG Builder) + F09 (Sparkle Keys) + F10 (Publisher)
  - *Scenario*: `Scripts/publish-update.sh` invokes `build-dmg.sh` and `generate-appcast.sh` sequentially.
  - *Expected*: Enclosure URL and length in `appcast.xml` match the exact `.dmg` or `.pkg` byte size and SHA-256 signature emitted by builder.
- **TC-T3-COMB-05: Homebrew Cask Verification of Built Release Artifacts**
  - *Features*: F08 (Homebrew Cask) + F07 (DMG Builder) + F10 (Publisher)
  - *Scenario*: Release publisher generates release `.pkg` and `.dmg`, then runs `generate-homebrew-cask.sh --verify`.
  - *Expected*: Cask generation reads generated artifacts, injects SHA-256, and `ruby -c` exits `0`.
- **TC-T3-COMB-06: In-App Check for Updates Triggered During Active Download**
  - *Features*: F11 (In-App Update) + F06 (Visual Telemetry)
  - *Scenario*: Operator clicks `Check for Updates…` in Settings while an ISO download is running in Downloads.
  - *Expected*: Telemetry metrics continue updating smoothly; updater recognizes active work and safely gates download installation.
- **TC-T3-COMB-07: Profile Reinspection After Image Location Folder Scan**
  - *Features*: F05 (Profile Readiness) + F04 (Image Locations Sheet)
  - *Scenario*: Operator adds new ISO search path in `StudioISOFoldersSheet`; folder reconciler discovers missing image.
  - *Expected*: Image status changes to `.ready`; corresponding profile review transitions to `.ready` and stale blockers disappear.
- **TC-T3-COMB-08: Dark Mode Toggle During High-Rate Telemetry Rendering**
  - *Features*: F01 (Design System) + F06 (Visual Telemetry)
  - *Scenario*: System switches between Light and Dark appearance while network graphs and tabular numbers are streaming updates at 10Hz.
  - *Expected*: Palette tokens adjust instantaneously without visual artifacts, flickering, or dropped frames.
- **TC-T3-COMB-09: Unattended Windows Servicing with Storage Boundary Allocation**
  - *Features*: F04 (Windows Servicing) + F12 (10 GiB Storage Reserve)
  - *Scenario*: Operator configures driver injection and unattended XML for Windows 11 installation with 11.2 GiB available space.
  - *Expected*: System reserves space within available margin; if requested extraction exceeds margin, allocation fails gracefully with storage alert.
- **TC-T3-COMB-10: Rapid Command Palette Search Across 500 Profiles and Images**
  - *Features*: F01 (Design System) + F02 (Inspector) + F04 (Zero Clipping)
  - *Scenario*: Operator presses `Cmd+K` to open command palette and types rapid queries matching images, profiles, and actions.
  - *Expected*: Palette search runs asynchronously; selection navigates to destination and reveals details in unified inspector without UI stall.

---

## 6. Tier 4: Real-World Application Scenarios

### Scenario 1: Fresh Installation & End-to-End Setup Assistant Flow (TC-T4-SCEN-01)
1. **Context**: New macOS user installs IPXease via `.pkg` installer and launches app for the first time.
2. **Steps**:
   - App launches on `StudioServiceEnvironment.makeDefault()` with offline state.
   - Operator clicks `Setup Assistant` in Overview or Profiles.
   - Assistant guides operator to select target OS family (e.g., Windows 11 IoT Enterprise).
   - Operator selects ISO image file via read-only picker.
   - Background verifier calculates SHA-256, reads volume descriptor, and extracts boot files.
   - Assistant generates a disabled profile draft and presents `StudioProfileEditor`.
   - Operator reviews settings, enables profile, and selects wired network interface.
   - Operator clicks `Start Service`.
3. **Expected Verification**:
   - Helper daemon binds ports 67 (proxyDHCP), 69 (TFTP), and 8080 (HTTP).
   - Client boot menu advertises the enabled profile.
   - Router DHCP remains untouched; proxyDHCP returns Option 60/43.
   - Live telemetry monitors client requests with monospaced counters.

### Scenario 2: Windows 11 Boot Profile Authoring & Driver Servicing (TC-T4-SCEN-02)
1. **Context**: Network administrator creates unattended Windows deployment profile with custom drivers.
2. **Steps**:
   - Navigate to `Boot Profiles` -> `New Profile`.
   - Select Windows 11 ISO (readiness: `.ready`).
   - Open `Windows Servicing` sheet; import `.inf` driver pack.
   - Configure unattended administrator credentials and disk partitioning.
   - Save profile; verify in `StudioStableInspectorColumn`.
3. **Expected Verification**:
   - Stale readiness banner bug does not appear; status is cleanly `Ready`.
   - Sheet height remains <= 540pt without vertical clipping on 620pt displays.
   - Driver payload manifest is cryptographically bound to catalog entry.
   - Unattended answer file XML is generated with valid schema.

### Scenario 3: End-to-End Release Packaging & Notarization Dry-Run (TC-T4-SCEN-03)
1. **Context**: Release engineering validates full distribution pipeline locally before publishing.
2. **Steps**:
   - Run `./Scripts/setup-sparkle-keys.sh --check-or-init`.
   - Run `./Scripts/publish-update.sh --mode local --dry-run`.
3. **Expected Verification**:
   - App builds universal `arm64 + x86_64` bundle.
   - Helper and app binaries pass code signature verification.
   - `.pkg` and `.dmg` installers are assembled with checksum manifests.
   - `appcast.xml` is signed with Ed25519 and verified by `pxe_verify_appcast_signatures`.
   - `Packaging/Homebrew/Casks/ipxease.rb` syntax checks cleanly via `ruby -c`.

### Scenario 4: In-App Sparkle 2 Update Stream Delivery (TC-T4-SCEN-04)
1. **Context**: Installed application checks for newer version on GitHub release stream.
2. **Steps**:
   - Open Settings -> General tab.
   - Inspect update status (`Stable` channel, feed host `github.com`).
   - Click `Check for Updates…`.
   - Simulate feed response offering higher monotonic build version.
3. **Expected Verification**:
   - Updater displays update notification with release notes and upgrade prompt.
   - Update installation verifies Ed25519 signature before replacing bundle.
   - Helper daemon launchd configuration is cleanly refreshed.

### Scenario 5: Disaster Recovery & Clean Product Uninstallation (TC-T4-SCEN-05)
1. **Context**: Operator uninstalls IPXease using Homebrew or standalone uninstall script.
2. **Steps**:
   - Run `/bin/zsh Scripts/uninstall.sh` or `brew uninstall --zap ipxease`.
3. **Expected Verification**:
   - `dev.pxestudio.daemon` is unloaded from `launchd`.
   - `/Library/LaunchDaemons/dev.pxestudio.daemon.plist` is removed.
   - `/Applications/IPXease.app` is deleted.
   - Application Support, Caches, and Preferences directories are zapped without touching user source ISO media.

---

## 7. Automated Test Suite Layout & Implementation Map

```
Tests/
├── PXECoreTests/                          # Pure domain logic & model suites
│   ├── AutomatedInstallModelTests.swift   # Qualification & publication states
│   ├── NetworkAndPathTests.swift          # Subnets, paths, and address formatting
│   └── RendererTests.swift                # dnsmasq proxyDHCP configuration rendering
│
├── PXEServiceKitTests/                    # Daemon services & security verifiers
│   ├── BootPayloadStorageBudgetTests.swift # 10 GiB storage reserve enforcement
│   ├── ReadOnlyISODescriptorVerifierTests.swift # O_RDONLY descriptor security
│   └── WindowsServicingWorkflowTests.swift # Driver & unattend payload assembly
│
├── PXEStudioAppTests/                     # UI models, policies, and presentation
│   ├── StudioLayoutPolicyTests.swift      # Breakpoint hysteresis & motion policies
│   ├── StudioLayoutGeometryE2ETests.swift # NEW: 900x620 / 1440x900 anti-clipping & sheets
│   ├── ProfileWorkflowPresentationTests.swift # Existing profile presentation suite
│   ├── ProfileReadinessStateSeparationTests.swift # NEW: SW01 stale readiness decoupled tests
│   ├── StudioUpdateControllerTests.swift  # Existing updater logic suite
│   ├── SparkleUpdateConfigurationE2ETests.swift # NEW: Sparkle Info.plist & feed validation
│   ├── StudioControlContractTests.swift   # Accessibility IDs & container leakage prevention
│   └── StudioTypographyTests.swift        # NEW: Monospaced tabular telemetry formatting
│
└── PXEStudioIntegrationTests/             # Tooling, scripts, and release contracts
    ├── ReleaseToolingTests.swift          # Release & packaging script syntax checks
    └── DistributionScriptContractTests.swift # NEW: DMG, Homebrew, Sparkle scripts & permissions
```

---

## 8. Test Execution Commands & Acceptance Thresholds

| Scope | Test Command | Acceptance Threshold |
|---|---|---|
| **E2E Layout Geometry** | `swift test --filter StudioLayoutGeometryE2ETests` | 100% Pass (0 failures) |
| **SW01 Profile Readiness** | `swift test --filter ProfileReadinessStateSeparationTests` | 100% Pass (0 failures) |
| **Sparkle Configuration** | `swift test --filter SparkleUpdateConfigurationE2ETests` | 100% Pass (0 failures) |
| **Distribution Scripts** | `swift test --filter DistributionScriptContractTests` | 100% Pass (0 failures) |
| **Full Native SPM Suite** | `swift test --no-parallel` | 100% Pass (0 failures across all 5 test targets) |
| **Full Repository Gate** | `make check` / `./Scripts/check.sh` | 100% Pass (All 8 phases exit 0) |

---
*End of TEST_INFRA.md*

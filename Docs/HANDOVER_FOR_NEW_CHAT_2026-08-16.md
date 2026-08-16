# PXEase Session Handover — 2026-08-16 (start a new chat with the prompt below)

## STARTING PROMPT (paste into the new chat)

```
You are continuing the PXEase in-app architecture program (repo:
/Users/terry/Documents/PXE, branch master). Read this handover file IN FULL
first, then the authoritative design records in this order:
1. /Users/terry/Documents/PXE/Docs/HANDOVER_FOR_NEW_CHAT_2026-08-16.md (this file)
2. /Users/terry/Documents/PXE/Docs/design/IN_APP_ARCHITECTURE_2026-08-16.md
3. /Users/terry/Documents/PXE/Docs/design/PHASE_A_CONTROL_PLANE_MOVE_2026-08-16.md
4. /Users/terry/Documents/PXE/Docs/PXEASE_R0_LIVE_HANDOVER_AND_NEXT_GOAL_2026-08-13.md
5. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V7_4/00_STARTER_PROMPT.md

Continue from the "WHAT NEEDS IMPLEMENTING" section of this handover, in
order. Rules: the operator is the sole committer/pusher identity (git config
user.name=TJX) but has authorized you to commit and push under it; every
installed-package change goes through the RB7-HG-HELPER-ADMIN gate (the
operator runs `sudo installer -pkg ... -target /` in their own Terminal);
tests are Swift Testing via
`DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer swift test
--filter '<suite>';` builds via
`./Scripts/build-local-helper-installer.sh`. Never start the PXE server or
launch QEMU during implementation passes. The Gemma 3 270M on-device model
(Core ML, bundled, ~250-300MB) is REQUIRED for metadata/firmware
classification - not optional.
```

---

## 1. What was accomplished this session (commits on origin/master)

| Commit | What |
|---|---|
| `0b82622` | fix(app): stopped-state supervision uses the light snapshot read (the heartbeat/4099/stale root cause: heartbeat() reset the shared XPC connection on the expected leaseRejected while Stopped; supervision now uses refreshSnapshot for the stopped state; daemon publication reconciliation gated to running/mutation/preflight). Verified live: cold launch -> truthful Offline; zero listeners while Stopped. |
| `41630e0` | docs(design): the in-app architecture design record (app becomes the server; mini-TFTP runner; resource tiers; phases A-E). |
| `de98214` | fix(app): hysteresis for the inspector breakpoint (the NSGenericException constraint-update crash at the 1020pt boundary; 24pt margin; soak PASSED at 6.5min). |
| `f0cf640` | docs(design): Phase A implementation plan (facade seam; runner surface; step ordering). |
| `2c679a2` | feat(daemon): transport-agnostic in-process control-plane entry (`executeInProcess`). |
| `851de54` | feat(catalog): metadata-fast folder-source admission core (preferMetadataVerification; authority-seal+byte-count verification; pendingVerification state; optional content-hash threading; fail-closed publication for pending images). |
| `55a675c` | feat(catalog): family-aware admission readiness + catalog schema 18->19 (nullable content digests; identity state pendingVerification; FK-safe table rebuilds; verify allowances; receipt metadata binding). Verified: 355 tests green. |
| (pending) | feat(evidence): the ISO evidence-bundle extractor (this session's last unit - commit after this handover) |

## 2. Architecture state (live)

- **The control plane is in-process by default** (StudioServiceEnvironment flips to
  InProcessStudioService; `PXEASE_XPC_LANE=1` is the opt-out escape hatch).
- **The daemon runs as a data-plane runner** (LaunchDaemon ProgramArguments includes
  `--runner-only`; RunnerSurface = start/stop/heartbeat/launchTestClient/
  stopTestClient/testClientStatus/migrateDataRoot; everything else rejected).
- **One-shot data-root migration** (migrateDataRoot): copies the legacy root-owned
  data into the user-owned root (~/Library/Application Support/PXEase, inside the
  sandbox container for the app) with a hash-bound marker; refuses twice.
- **Folder-source fast path**: ISOs are referenced in place (never copied); the
  metadata-fast admission attaches the card immediately with a pending-verification
  note; the deterministic classifier requires mounted evidence for a family verdict
  (filename-only stays actionRequired) - the mounted-evidence classification and the
  Gemma tier upgrade it.
- **The installed product**: last installed candidate is 043048Z (app 3d06c289,
  helper 39328ce3 - the flip build); the app shows truthful Offline; the ISOS
  library source (/Users/terry/Documents/ISOS, 9 ISOs) is scanned and discovered in
  the in-process catalog; the legacy catalog record was lost (the legacy root's
  catalog.sqlite3 vanished before the migration - the ISOs themselves are intact in
  the folder; recovery is the add-source/re-scan flow which the in-process lane
  supports).

## 3. The installed-pair / qualification facts

- App CDHash 3d06c289... / helper 39328ce3... / http 05b73dbd... (the 043048Z flip
  candidate). Rollback candidates in dist/local-helper: 230601Z (original pair),
  024218Z, 025946Z, 031131Z, 033806Z, 041414Z, 043048Z.
- Pass 01 evidence: /Users/terry/Documents/PXE/PXE-Evidence/2026-08-16/
  pass01-helper-readiness-20260816T020527Z/ (manifest result SUBSET - the recorded
  effort mismatch forbids PASS; foundation READY after the Stage 0 repair).
- The 4 parked prior-session Q0 harness chains are still alive (recorded in
  process-listener-state.txt; they poll for an Online server and stay parked).

## 4. What needs implementing (in order)

### A. Finish the evidence-bundle unit (this session's last piece)
- The extractor is DONE and tested (ISOEvidenceBundleExtractor + ISOEvidenceBundle +
  3 tests green): PVD volume label, ISO9660 detection, El Torito BIOS/EFI evidence,
  EFI file discovery, interesting-file prefixes (.treeinfo, grub.cfg...), observed
  tokens. Commit it (with this handover) - the commit is ready.
- NEXT: the Core ML wrapper - `GemmaEvidenceClassifier` (or similar): loads the
  bundled `.mlmodelc` (Gemma 3 270M converted at build time; the conversion script
  is a new build phase like fetch-boot-assets.sh), takes ISOEvidenceBundle -> JSON,
  runs the ~50-150 token transform, returns family/edition/architecture/
  deploymentStyle/bootModes/confidence/profileSuggestion/kernelArguments/evidence
  (the 13c spec), validates against the deterministic rules (safe kernel
  arguments, firmware facts), load/unload on demand. The model file itself is NOT
  in the repo yet - the conversion script + a placeholder/wiring come first.

### B. Admission wiring
- The admission's verification upgrade: mounted-evidence classification (mount the
  ISO at admission, classify with the deterministic classifier - the DiskImage
  Mounter exists) and/or the Gemma evidence transform; the observation upgrades
  pendingVerification -> verifiedUnmatched -> attached; the card/profile reach
  Ready with the family verdict.
- The app-side fast "Add to library" action on discovered items (StudioISOFoldersSheet
  - the sheet currently exposes Verify Identity; the fast add needs the UI action
  calling addLibrarySourceObservationAsReference with preferMetadataVerification).

### C. Phase B completion (user-level data plane)
- The runtime's start() spawns dnsmasq/HTTP as the USER (skip the _pxestudio
  privilege drop when not root); proxyDHCP 4011 + HTTP 9090 need no root; verify
  Start works from the in-process lane.

### D. Phase C (mini-TFTP runner)
- installPayload on the runner surface; the mini-TFTP package (UDP 69, sealed
  read-only payload); delete peer-pair/management-owner/_pxestudio/sealed-root
  machinery; onboarding gates -> skippable + add-ISO first-class.

### E. Phase D (Advanced mode)
- The sidebar Advanced toggle; the first-party Swift DHCP server (subnet/DNS/
  leases); deep diagnostics; capture lanes.

### F. Phase E (finish)
- Remove the old helper install path (single .app); qualification identity ->
  single bundle; runbook remap (Pass 01/10/S35, the 49-row gate map).

### G. Carried
- The AppKit constraint-crash family is fixed (de98214, soak PASSED) - keep the
  hysteresis margin in mind for future toolbar work.
- The 2h-install-lane parked harness chains (operator-owned).
- The app's UX niceties (nicer UI for the source folders, the advanced tab) are
  deferred by the operator's direction.

## 5. Key engineering facts (don't rediscover)

- Ports: proxyDHCP 4011 + HTTP 8080/9090 are unprivileged; DHCP 67 and TFTP 69 need
  root (mini-runner). The boot chain is already HTTP-routed (/boot/menu.ipxe etc.).
- Catalog schema is v19 (nullable content digests + pendingVerification identity
  state). The migration rebuilds tables with PRAGMA foreign_keys OFF around the
  DROP (the DROP otherwise cascades image_location/identity rows away).
- The supervision loop: stopped state uses refreshSnapshot; online uses heartbeat
  (lease). Never let a business response (leaseRejected) reset the shared XPC
  connection.
- Tests: swift test --filter '<Suite>' (Swift Testing, .serialized). The affected
  suites are listed in the commits.
- Build: ./Scripts/build-local-helper-installer.sh (xcodegen + xcodebuild archive +
  pkgbuild; ~10 min). Install: operator runs `sudo installer -pkg ... -target /`.
- The Xcode project is generated (PXEStudio.xcodeproj via xcodegen - it churns on
  every build; don't hand-edit it; new files get picked up on the next build).
- Deprecated-API audit: clean (SwiftPM 0 deprecation warnings; the SwiftUI surface
  is SDK-27-modern; the XPC daemon transport is the "deprecated" architecture being
  replaced by design).
- The Gemma model licensing (Gemma license, Google) goes into THIRD_PARTY_NOTICES.md
  with the conversion script + source-offer entry when the model lands.

## 6. Session discipline reminders

- The operator is the GitHub identity (TJX); commits/pushes are authorized under it;
  make ONE intelligent commit per unit (not per step).
- The RB7-HG-HELPER-ADMIN gate: present the exact installer command; the operator
  runs it and types the password; never capture or request the password.
- No server start / no QEMU during implementation passes; no killing the parked
  harness chains; the launchd helper is lifecycle-managed (kickstart only under a
  gate).
- Evidence: new units should append records under PXE-Evidence/2026-08-16/ when
  they change installed state.

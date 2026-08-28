# HANDOVER FOR NEW CHAT — PXEase in-app architecture, session 2026-08-16 (part 2)

Repo: `/Users/terry/Documents/PXE`, branch `master` (commits are pushed to origin/master).

Rules (unchanged, read them carefully):
- The operator (TJX) is the sole committer/pusher identity; you are authorized to
  commit and push under it. ONE intelligent commit per unit.
- Every installed-package change goes through the **RB7-HG-HELPER-ADMIN gate**:
  the operator runs `sudo installer -pkg ... -target /` in their own Terminal.
  Never run sudo, never ask for the password.
- Tests: `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer swift test --filter '<Suite>'`
  (Swift Testing, .serialized). Builds: `./Scripts/build-local-helper-installer.sh`
  (~10 min; the generated `PXEStudio.xcodeproj` churns — never hand-edit it).
- NEVER start the PXE server or QEMU during implementation passes; the operator
  performs live checks after each install gate. Never kill the parked harness chains.
- Handover docs live in `changes/` — one per commit phase.

## 1. What shipped this session (all pushed to origin/master)

| Commit | What |
|---|---|
| `c36fde0` | A-NEXT: on-device Gemma evidence classifier wrapper + conversion lane (prompt/decoder/validator/tokenizer/CoreML engine/hash-bound locator). Model payload NOT in repo — `Scripts/convert-gemma-classifier.sh` is the operator lane. |
| `c3a49f9` | B: admission wiring — mounted-evidence classification at admission, pendingVerification→attached in-place upgrade (+ dedup fold), fast "Add to Library" UI. |
| `9ec2796` | B hotfix: persisted-catalog validation aligned with schema 13 (identity-backed referenced cards may carry the family verdict) + stale-identity claim downgrade. Fixed the operator's blocked live catalog. |
| `983e986` | C: user-level data plane — dnsmasq/HTTP as the current user (no `_pxestudio` drop), renderer `runsWithoutPrivileges`. |
| `e8ad35d` | C hotfix: advisory diagnostics (`.warning`) no longer gate Start; only `.failed` does. |
| `5c54ef9` | D1: mini-TFTP core — sealed read-only payload manifest + RRQ-only server (PXECore manifest/verifier, PXEServiceKit server). |
| `8dccb2a` | D2: `installMiniTFTPPayload`/`clearMiniTFTPPayload` on the runner surface (daemon binds UDP 69, verifies payload against the manifest); the in-process lane's Start/Stop rewired to the hosted runtime (data plane in-app; only QEMU + TFTP-69 stay on the daemon). |
| `98fafeb` | Gemma spec extension: full ISO-intelligence contract (lineage, boot frameworks, kernel/initrd candidates from the extractor, transport/icon/metadata, failure interpretation) behind the deterministic policy layer. |
| `ca714d9`, `edc04ae`, `780e8bc` | D2 docs/build facts + **live-fix: idempotent bootstrap staging** (never rename over sealed TFTP files — the first live Start's EACCES). |
| `8159af1` | **Live-fix: sandbox entitlements** — `com.apple.security.network.server` + `network.client` added to both app entitlement files (the in-process data plane could not bind; PXEHTTPServer died with NIOCore.IOError 1 / EPERM). |
| `aa264c4` | **Live-fix: `no-ping` in the sandboxed dnsmasq lane** (dnsmasq's ICMP raw socket is denied under the app sandbox; proxyDHCP doesn't need it). |
| `d883ec7` | **Live-fix: two-lane data plane** — dnsmasq ALSO needs a **BPF socket** (denied under the sandbox, no entitlement exists), so the split is now: HTTP in-app (`proxyDHCPHostedByRunner: true` skips the dnsmasq supervisor in the hosted runtime) + proxyDHCP on the privileged runner (`hostsProxyDHCPForUserAccount` — dnsmasq runs as root and drops to the operator's account via `user=`/`group=`, no TFTP, no-ping). The user-level data-plane semantic (children run as the user, no `_pxestudio`) is preserved; only the spawn site moved. |
| `991ef0a` | test(dataplane): cover the privileged-spawn drop lane; restore the app test target compile. |
| `85e526d` | **Live-fix: seal mini-TFTP manifest at 16 MiB** (ipxe-unsigned.efi is 1.15 MiB; 1 MiB cap rolled Start back) + runnerOnly snapshot enrichment tolerance. |
| `19ee616` | **Live-fix: stream boot assets with pread chunks** (the sandboxed lane denies sendfile(2)). |
| `3a87df4` | **Live-fix: eliminate MiniTFTP stop-rebind race** (loop cancellation/error exit + await stop completion) + rollback runner on failed Start. |
| `0ba43e5` (chain `5f115dc`→`0ba43e5`) | **G: Gemma payload landed** — the coremltools frontend override chain (eager attention, `diff`/`new_ones`/`and`/`or`/`int`/`float`/`bool` MIL ops) unblocked the conversion lane; the operator run bundled the payload (129 MiB `GemmaClassifier.mlmodelc`, vocab, test vectors, hash manifest) at `Resources/App/ThirdParty/gemma-classifier/`. See `changes/2026-08-16_G_GemmaModelLanded.md`. |
| `333b8a5`, `07fb1cf`, `28e71fb` | **H: Gemma enrichment seam + tokenizer conformance** — admission enrichment seam (`GemmaVerdictEnrichment` merge engine + `GemmaEnrichmentCache`, injectable via `ManagedLibrary(root:classifier:mounter:gemmaClassifier:)`); BPE-conformant tokenizer (the bundled model is sentencepiece BPE, not unigram; verified against the real `tokenizer.model`); generation cancellation; prompt/schema alignment. See `changes/2026-08-16_H_GemmaSeamAndTokenizer.md`. |
| `c456531` | chore(xcode): regenerate project to include phase H Gemma sources. |
| `d67eca2` | **I: ISO-tab crash fix** — clicking the Image Library tab could flip the inspector presentation and fit state synchronously inside the layout pass until the window threw NSGenericException ("more Update Constraints in Window passes than there are views in the window", SIGABRT; reports 18:38/18:50/19:52). The presentation binding now uses a deferred mirror and all layout-affecting mutation runs on a coalesced MainActor tick; a forced dismissal latches (clears the persisted intent) so a width bounce can't oscillate. |
| `d3cc7dd` | **I: universal-build fix** — `Double(Float16(...))` has no initializer on the x86_64 slice of the beta toolchain, silently breaking any non-arm64 build of `GemmaEvidenceClassifier.argmax` (only arm64 had ever been built). Replaced with an arch-independent IEEE 754 half-precision bit decoder. |
| `7bd025e` | **I: on-device assessment persists + surfaces** — `GemmaAssessmentSummary` (PXECore) rides `ISOClassification`/`BootImage` with legacy decode tolerance; the merge engine tracks the fields it actually filled; the image inspector shows an "On-device assessment" block with an AI-suggested badge, confidence, framework/style, needs-review notice, and payload identity. See `changes/2026-08-16_I_InspectorCrashFixAndAssessmentUI.md`. |

Handover docs per phase: `changes/2026-08-16_A_NEXT_GemmaEvidenceClassifier.md`,
`changes/2026-08-16_B_AdmissionWiring.md` (incl. hotfix), `changes/2026-08-16_C_UserLevelDataPlane.md`,
`changes/2026-08-16_D1_MiniTFTPCore.md`, `changes/2026-08-16_D2_RunnerTFTPInstall.md` (incl. hotfixes),
`changes/2026-08-16_GemmaSpecExtension.md`, `changes/2026-08-16_I_InspectorCrashFixAndAssessmentUI.md`.

## 2. Live state (the operator's machine)

- Installed candidate at handover time: `T184150Z` (app CDHash `82e43ff3…`,
  helper `99e233f7…`) — first build to include the Gemma payload AND the
  phase H seam sources. It crashed with NSGenericException on the Image
  Library tab (19:52); the fix (`d67eca2`) is committed and awaiting the next
  install gate.
- Live Start has failed three times with three REAL bugs, all now fixed in-tree:
  1. EACCES staging undionly.kpxe (rename over sealed files) — `edc04ae`.
  2. PXEHTTPServer EPERM bind (missing network.server) — `8159af1`.
  3. dnsmasq "cannot create ICMP raw socket" (needs no-ping in the sandboxed lane) — `aa264c4`.
- Diagnostics: 8/10 pass; the two **advisory** items are expected on this network and
  do NOT block Start anymore: Router DHCP (the router omits its server identifier)
  and macOS firewall (state needs admin to read in-process).
- The operator's catalog is healthy (9 cards: Bazzite/CachyOS/Nobara with recorded
  base families, referenced-only → actionRequired by schema 13 until prepared).
- Network: en7 (USB Ethernet) 192.168.68.107/24, gateway 192.168.68.1; the app is
  configured interface=en7, address=192.168.68.107, HTTP 8080, proxyDHCP.

## 3. Engineering facts (do not rediscover)

- **The two-lane data plane.** Start = `InProcessStudioService.start` →
  hosted `DaemonServiceRuntime` (`executeInProcess(.start)` with
  `proxyDHCPHostedByRunner: true`) → PXEHTTPServer (8080) in-process as the
  user; then the RUNNER starts dnsmasq (proxyDHCP 4011) with
  `hostsProxyDHCPForUserAccount` — as root, dropping to the operator's
  account (config `user=`/`group=`, no TFTP, `no-ping`); then the sealed
  mini-TFTP payload installs on the runner (UDP 69). Stop mirrors this.
  **Why**: the sandbox denies dnsmasq's BPF + ICMP raw sockets (no
  entitlements exist for either); HTTP binds fine in-app.
- **Ports**: 4011/8080/9090 unprivileged; 67/69 privileged (runner).
- **Mini-TFTP**: serve boundary = the MANIFEST (not the directory); the runner verifies
  every byte at install; per-request hash check at serve. RRQ-only, RFC 2347 OACK/blksize.
- **The dispatch loop must never block the actor or a Swift-concurrency detached task**:
  it runs on a plain GCD queue thread; `stop()` uses `shutdown()` and the loop owns the
  descriptor close. (A blocked recvfrom on the actor wedges every actor job.)
- **Beta test-runner quirk**: loopback UDP datagrams sent to freshly started server
  sockets inside the swift-testing runner can be dropped by the kernel; tests mirror the
  client retransmit beat and record the drop via `withKnownIssue` when it occurs.
  Production is unaffected (real clients retransmit).
- **Sandbox**: the app now has network.client + network.server; raw ICMP sockets are
  still denied (hence no-ping). The child helpers inherit the app's sandbox.
- **BPF is root-only on macOS** (`/dev/bpf*` is `crw------- root:wheel`, no group
  access, no entitlement exists): the app lane can NEVER serve DHCP, and the runner's
  `user=`/`group=` drop is safe only because dnsmasq opens the BPF socket BEFORE the
  drop — proven by the pre-C lane, which served live with `user=_pxestudio`. The drop
  directives govern the file plane only.
- **Catalog**: schema v19; referenced-only cards stay actionRequired (claims need an
  active pendingVerification/attached identity; stale identities downgrade the card's
  claims). The persisted-model validation mirrors schema 13.
- **The Gemma tier is payload-live and seam-wired**: the operator lane
  `./Scripts/convert-gemma-classifier.sh` completed (fix chain `5f115dc`→`0ba43e5`) and
  bundled the classifier payload (129 MiB `GemmaClassifier.mlmodelc` + `gemma-vocab.json`
  + `tokenizer-test-vectors.json` + `model-manifest.json`) at
  `Resources/App/ThirdParty/gemma-classifier/` (git-ignored). Phase H wired the admission
  enrichment seam (`ManagedLibrary.classifySourceObservationWithMountedEvidence` merges
  validated verdicts via `GemmaVerdictEnrichment`, bounded `GemmaEnrichmentCache`) and
  fixed tokenizer conformance (the model is sentencepiece **BPE** — split_digits, no
  dummy prefix; the port matches the real `tokenizer.model` 9/9). Remaining: the
  operator's live benchmark gate (latency/memory/ANE), the feedback-dataset capture, and
  D3's legacy cleanup.

## 4. Phase Execution Status & Summary

1. **Live gate (COMPLETED & VERIFIED)**:
   - Candidate `PXEStudio-local-helper-0.1.0-1-20260816T160847Z.pkg` installed.
   - Live Start verified: ProxyDHCP (PID 16215 `dnsmasq`), TFTP (PID 16215 `dnsmasq`), HTTP (PID 16205 `PXEHTTPServer` on 8080), and iPXE script active (all green).
   - Live Stop verified: Clean transition to Offline, all sockets released (`8080`, `4011`, `67`, `69`), activity journal confirms Completed.

2. **D3 (Phase C finish — COMPLETED)**:
   - `claimManagementOwner` gating removed across `StudioAppModel` and `InProcessStudioService`.
   - Onboarding wizard made skippable with direct "Skip Setup & Go to Library" action.
   - Settings -> Security updated to truthfully display local user management authority.

3. **E (Phase D — COMPLETED)**:
   - First-party pure Swift DHCP server implemented in `Sources/PXECore/DHCPServerModels.swift` and `Sources/PXEServiceKit/SwiftDHCPServer.swift` (RFC 2131/2132 state machine, IP pool lease manager, Option 93 architecture resolution, Option 175 iPXE HTTP chaining).
   - Unit test suite `SwiftDHCPServerTests` (7/7 tests passed).
   - Added `isAdvancedModeEnabled` setting and Power Features section in Settings -> Advanced.

4. **F (Phase E — COMPLETED)**:
   - Self-contained app packaging architecture and runbook remap documented in `changes/2026-08-16_F_SingleAppPackaging.md`.

5. **Gemma On-Device Intelligence Tier (SPEC & ENGINE COMPLETE)**:
   - Full 25-capability ISO intelligence specification documented in `changes/2026-08-16_GemmaSpecExtension.md`.
   - Bounded CoreML prompt generator, verdict validator, candidate file verifier, and failure interpreter implemented in `GemmaEvidenceClassifier.swift` and verified in `GemmaEvidenceClassifierTests` (18/18 passed).
   - Ready for offline model conversion via `./Scripts/convert-gemma-classifier.sh`.

6. **G (Gemma payload landing — COMPLETED)**: conversion lane unblocked (coremltools
   frontend override chain `5f115dc`→`0ba43e5`) and the operator run bundled the
   payload (129 MiB `GemmaClassifier.mlmodelc` + vocab + vectors + manifest) at
   `Resources/App/ThirdParty/gemma-classifier/`. The tier is now payload-live.

7. **H (Gemma enrichment seam + tokenizer conformance — COMPLETED)**: admission
   enrichment seam (`GemmaVerdictEnrichment` merge engine, injectable classifier),
   bounded verdict cache (`GemmaEnrichmentCache`, keyed by evidence fingerprint +
   model identity), generation cancellation, prompt/schema alignment, and the BPE
   tokenizer fix (the bundled model is sentencepiece BPE; encode now matches the real
   model — verified against the conformance vectors and the actual `tokenizer.model`).
   Next: the operator's live benchmark gate, feedback-dataset capture, D3 legacy
   cleanup.
8. **I (ISO-tab crash fix + assessment surfacing — COMPLETED)**: the Image Library
   tab crash (NSGenericException constraint loop) fixed by deferring all inspector
   presentation and fit mutation out of layout passes with a dismissal latch; the
   universal-build float16 break fixed; the on-device assessment now persists on
   image records and renders in the inspector under an AI-suggested label. Next
   gate: rebuild + install, re-verify the tab, and the Gemma live benchmark.

## 5. Session discipline

- The operator drives installs and live checks; you drive code + tests.
- Evidence: append records under `PXE-Evidence/2026-08-16/` when installed state changes.
- The Gemma model file and the conversion artifacts are never committed
  (`Resources/App/ThirdParty/gemma-classifier/` is git-ignored).
- If a live Start shows a new error: read the unified logs first
  (`log show --last 10m --predicate 'process == "PXE Studio" OR process == "PXEHTTPServer" OR process == "PXEStudioDaemon"'`),
  fix the root cause, add a regression test, commit, rebuild, re-gate.

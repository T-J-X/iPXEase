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

Handover docs per phase: `changes/2026-08-16_A_NEXT_GemmaEvidenceClassifier.md`,
`changes/2026-08-16_B_AdmissionWiring.md` (incl. hotfix), `changes/2026-08-16_C_UserLevelDataPlane.md`,
`changes/2026-08-16_D1_MiniTFTPCore.md`, `changes/2026-08-16_D2_RunnerTFTPInstall.md` (incl. hotfixes),
`changes/2026-08-16_GemmaSpecExtension.md`.

## 2. Live state (the operator's machine)

- Installed candidate at handover time: `142746Z` (app `489d1907…`, helper `29f0b650…`).
  The **no-ping candidate is building now**; it is the next install gate.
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
- **The Gemma tier is fully wired but inert until the model payload lands**: the
  operator's HF setup (accept the Gemma license at
  https://huggingface.co/google/gemma-3-270m-it + a read token) →
  `./Scripts/convert-gemma-classifier.sh` (operator lane; requires HF_TOKEN in their
  shell; back-pin the printed SHA-256s afterwards). After landing, the only remaining
  wiring is the admission enrichment seam (`ManagedLibrary.classifySourceObservationWithMountedEvidence`)
  merging the validated verdict into the card's classification.

## 4. What remains (in order)

1. **Live gate (in progress)**: the manifest-fix candidate is ready for install:
   `dist/local-helper/PXEStudio-local-helper-0.1.0-1-20260816T151942Z.pkg`
   (app CDHash `00807e10…`, helper `99e233f7…`). Install → relaunch → Start must
   reach Online: HTTP 8080 in-app, dnsmasq 67/4011 on the runner (root→drop),
   sealed TFTP 69. Live Start found THREE more issues, all fixed in-tree:
   - **Start rolled back ~1s after reaching running**: `MiniTFTPPayloadManifest.Entry`
     capped `byteCount` at 1 MiB but the staged `ipxe-unsigned.efi` is 1,148,416 B;
     the manifest build threw → `installMiniTFTPPayload` failed → the in-process lane
     was stopped. Fixed: shared `maximumEntryByteCount = 16 MiB` (matches the staging
     guard; the daemon still caps the total at 64 MiB).
   - **`runnerOnly` noise**: the XPC lane's `decodeSnapshot` enrichment (profiles +
     service events) is rejected by the runner-only daemon on every heartbeat/start;
     now tolerated (best-effort) so the split lane stops churning.
   - **App crashes (flaky)**: `UC::DriverCore` SIGSEGV in `UpdateCycle.framework`
     (macOS 27 beta `26A5406e`) while NSAlert sheets animate — 3 crashes today
     (15:12/15:14/16:05); not an app bug, but it kills the HTTP child mid-Start when
     it fires. Watch for it; do not chase it as an app defect.
2. **D3 (Phase C finish)**: delete the legacy privileged machinery —
   `claimManagementOwner` + `ManagementOwnerPolicy` (the operator asked whether it is
   still needed: it is NOT — the in-process lane replaces the helper pair), the
   peer-pair validation, the `_pxestudio` identity/install contract + the daemon-lane
   privilege drop, and the sealed-root machinery; onboarding gates → skippable +
   add-ISO first-class. Map the blast radius first (management ownership is woven
   through StudioAppModel, several views, DaemonServiceRuntime, and the installer
   scripts — see `changes/` docs for the intended end state).
3. **E (Phase D)**: Advanced mode — sidebar toggle, first-party Swift DHCP server
   (subnet/DNS/leases), deep diagnostics, capture lanes.
4. **F (Phase E)**: finish — single .app (remove the old helper install path),
   qualification identity → single bundle, runbook remap (Pass 01/10/S35, 49-row map).
5. **Gemma payload**: operator's HF steps → conversion script → model lands.
6. **Known pre-existing test failures (flip-era debt, unrelated to this session)**:
   ProductionCompositionTests/Integration (environment-composition), LocalHelperPackagingTests
   (plist ProgramArguments pre-`--runner-only`), QualificationCaptureLaunchTests (2701
   parse), BackendLogicTests mount-timing. Fix them when touching those areas.

## 5. Session discipline

- The operator drives installs and live checks; you drive code + tests.
- Evidence: append records under `PXE-Evidence/2026-08-16/` when installed state changes.
- The Gemma model file and the conversion artifacts are never committed
  (`Resources/App/ThirdParty/gemma-classifier/` is git-ignored).
- If a live Start shows a new error: read the unified logs first
  (`log show --last 10m --predicate 'process == "PXE Studio" OR process == "PXEHTTPServer" OR process == "PXEStudioDaemon"'`),
  fix the root cause, add a regression test, commit, rebuild, re-gate.

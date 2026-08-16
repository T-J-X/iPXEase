# HANDOVER FOR NEW CHAT — PXEase session 2026-08-16 (part 3) — the Gemma drafting & live-session fixes

Repo: `/Users/terry/Documents/PXE`, branch `master` (all commits pushed to origin/master, HEAD `97d0874`).
Installed build: `PXEStudio-local-helper-0.1.0-1-20260816T204023Z.pkg` (CDHash `c75236ec…`, helper `99e233f7…`) — phase K.

## Rules (unchanged)

- The operator (TJX) is the sole committer/pusher identity; the agent is
  authorized to commit and push under it. ONE intelligent commit per unit.
- Installed-package changes go through the RB7-HG-HELPER-ADMIN gate: the
  operator runs `sudo installer -pkg ... -target /` in their own Terminal
  (the agent can drive a Terminal window via `osascript -e 'tell application
  "Terminal" to do script "sudo ..."'`; the OPERATOR types the password —
  never run sudo, never ask for the password).
- Tests: `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer swift test --filter '<Suite>'`.
  Builds: `./Scripts/build-local-helper-installer.sh` (~10 min, arm64-only
  lane; the generated `PXEStudio.xcodeproj` churns — never hand-edit it, but
  DO commit its churn when committing a build).
- NEVER start the PXE server or QEMU during implementation passes; the
  operator does live checks after each install gate. Never kill the parked
  harness chains (q0-capture wrappers, `PXEStudioDaemon --runner-only`, the
  `log stream` watcher) — they are the operator's qualification harness.
- Handover docs live in `changes/` — one per phase; a paste-ready starter
  prompt for the next chat is `changes/STARTER_PROMPT_FOR_NEW_CHAT.md`.

## What shipped (all phases, newest last)

| Phase | Commit(s) | What |
|---|---|---|
| A-NEXT | `c36fde0` | On-device Gemma evidence classifier wrapper + conversion lane. |
| B | `c3a49f9`, `9ec2796` | Mounted-evidence classification at admission; identity-backed referenced cards may carry the family verdict; stale-identity downgrade. |
| C | `983e986`, `e8ad35d` | User-level data plane (dnsmasq/HTTP as the user). |
| D1/D2 | `5c54ef9`, `8dccb2a`, `ca714d9`, `edc04ae`, `780e8bc` | Mini-TFTP core + runner install; idempotent staging. |
| Live fixes | `8159af1`, `aa264c4`, `d883ec7`, `991ef0a`, `85e526d`, `19ee616`, `3a87df4` | Sandbox entitlements, no-ping, two-lane data plane, 16 MiB manifest seal, pread streaming, stop-rebind race. |
| Gemma spec | `98fafeb` | Full ISO-intelligence contract. |
| G | `0ba43e5` (chain `5f115dc`→`0ba43e5`) | 129 MiB Gemma payload landed (`Resources/App/ThirdParty/gemma-classifier/`, git-ignored). |
| H | `333b8a5`, `07fb1cf`, `28e71fb`, `c456531` | Enrichment seam (merge engine + bounded cache), BPE tokenizer conformance, project regen. |
| I | `d67eca2`, `d3cc7dd`, `7bd025e`, `0b08ef3` | ISO-tab NSGenericException crash fix (deferred inspector presentation + dismissal latch); float16 universal-build fix; assessment persists + inspector. |
| J | `4670790`, `d91e4f1`, `2b5377b`, `ec3fb77` | Warning hygiene (scalbn, try?); duplicate-ForEach editor identity fix; **Gemma suggestions flow into boot-profile drafts** (firmware modes, kernel args, family, arch, edition — deterministic-first). |
| K | `48094c9`, `97d0874` | **Explanation/evidence persist + render in the inspector; structured boot-failure diagnosis wired end to end** (engine entry `interpretSessionFailure` → `ClientSession.failureInsight` → Devices & Sessions "Gemma diagnosis" block). The daemon PRODUCER is the documented follow-up. |

Phase docs: `changes/2026-08-16_{A_NEXT,B,C,D1,D2,GemmaSpecExtension,G,H,I,J,K}_*.md` + `changes/README.md` index.

## Live state (operator's machine)

- Installed: `T204023Z` (c75236ec) — phase K. The app binary shows as "PXEase".
- **Data root was wiped at the operator's request** (fresh-start test). State:
  - `~/Library/Containers/dev.pxestudio.app/Data/Library/Application Support/PXEase/` — fresh, `terry:staff drwx--x---`, contains `Library/catalog.sqlite3` (the real catalog; 8 cards imported from the ISOS folder: Bazzite/CachyOS/Nobara named, 5 "Unverified ISO"), `State/management.sqlite3`, `State/service-events.sqlite3`.
  - Pre-wipe backup: `PXEase-backup-20260816T2031Z` (6.2 GB) in the same directory — deletable once the operator is happy.
  - Legacy root-owned data root moved aside: `/Library/Application Support/PXE Studio-legacy-backup-20260816T2050Z` (needs sudo to remove). The daemon's runner-side dir `/Library/Application Support/PXEase` (root:wheel) is legitimate.
- Management owner was claimed by the operator (source saves now pass the owner gate).
- **Network configuration was part of the wiped data root**: the status line shows "Offline, Not configured" — interface/address/ports (en7, 192.168.68.107, HTTP 8080, proxyDHCP) must be reconfigured before the first live Start.
- The 8 cards have NO `source_observation_identity` rows → schema-13 forbids boot claims/profiles on them until "Review locations & Prepare…" attaches an identity (see Problems below).

## Problems the next chat must solve (confirmed root causes)

### P1. "The helper heartbeat was interrupted…" banner shows instantly on every launch
Root cause (confirmed, `StudioAppModel.startHeartbeatLoop`, ~line 3560): the
first supervision tick calls `service.heartbeat()` before the daemon
connection/lease settles after launch; the FIRST failure sets
`presentedError = "The helper heartbeat was interrupted. PXEase is
reconnecting…"` (`heartbeatFailureCount == 1`), and three failures raise
"could not be reached after three consecutive observations". There is no
warmup grace; the daemon log proves the reconnect always succeeds
(~seconds), so the banner is a startup race, not a dead helper.
Fix direction: silent warmup grace while the connection has never been
evidenced (`connectionEstablishedOnce == false`) and within a ~15 s
deadline after `startHeartbeatLoop()` — do not increment the failure count
or set the banner during grace; set `connectionEstablishedOnce = true` on
the first successful heartbeat/refresh. Keep existing
`HeartbeatMonitoringTests` green (they pre-set `connectionState = .available`,
so gate the grace on "no availability evidence yet"). Add a grace test
(stub fails first N heartbeats → no banner during grace → banner after
grace expires).

### P2. "The image catalog is corrupt: SQLite schema 13 contains boot claims for a referenced-only canonical image" (on ISO load/import)
Root cause (confirmed from the live DB + `CatalogStore.validatePersistedState`
SQL at ~line 8361 + the phase-H merge): the Gemma merge (and the
deterministic classifier) write claims — `os_family`, `architecture`,
`kernel_arguments_present`, `image_firmware`, `image_kernel_argument`,
`image_observed_firmware`, `boot_profile` rows — onto referenced-only
canonical images that have NO attached `source_observation_identity`
(`pendingVerification`/`attached`). Schema 13 forbids ANY such claim on
un-identity-backed referenced cards (only `display_name` + state
`actionRequired` are legal). The live catalog already violates it
(CachyOS/Bazzite/Nobara persisted `os_family='custom'`); the import itself
succeeds, and the validation fails on a later catalog-wide pass, which the
app surfaces as corruption.
Fix direction (three parts):
  1. **Admission gating**: in the referenced-card admission path
     (`ManagedLibrary` / `addLibrarySourceObservationAsReference`), persist
     only the reference + display name for cards without an attached
     identity — withhold family/architecture/kernelArguments/observedFirmware
     (gate the Gemma merge and the deterministic claims there). The
     assessment may still be computed in-session.
  2. **Self-healing validator**: for THIS exact shape, downgrade the
     offending claims to the legal minimal state instead of throwing
     `catalogCorrupt` (precedent: the phase-B stale-identity downgrade
     `9ec2796`).
  3. **Live repair** (operator's catalog): with the app quit, clear the
     claim fields on the 3 named cards in
     `PXEase/Library/catalog.sqlite3` (`os_family='unknown'`,
     `architecture='unknown'`, `kernel_arguments_present=0`, delete
     `image_firmware`/`image_kernel_argument`/`image_observed_firmware`
     rows) — or wipe + re-import after the code fix lands. Also remove the
     0-byte `PXEase/catalog.sqlite3` stub at the data-root top level
     (created by an earlier failed save through the helper lane; the real
     catalog lives in `PXEase/Library/`).

### P3. Failure-insight producer (phase K follow-up)
The pipeline is complete (`interpretSessionFailure` on the classifier,
`ClientSession.failureInsight` decode-tolerant, Devices & Sessions block)
but nothing CALLS the interpreter. Next unit: in the daemon's session
lifecycle, when a session fails, call `interpretSessionFailure` with the
stage reached / error descriptions / kernel & initrd excerpts / profile
name and attach the verdict to the session record.

### P4. Data-root ownership foot-gun (exposed by the wipe)
When the data root is ABSENT, the root daemon recreates it as
`root:staff drwxr-xr-x`, which breaks the user-privilege write lane
(EACCES "You don't have permission to save the file PXEase…"). The
workaround used live: pre-create `PXEase` as `terry:staff drwx--x---`
before the daemon's "create if missing" fires. A code fix should be
considered: the daemon-side root-ensure should chown the created root to
the operator account (phase-C semantics).

## Engineering facts (do not rediscover)

- Two-lane data plane: HTTP in-app (8080), proxyDHCP on the runner (dnsmasq
  as root, `user=`/`group=` drop to the operator, no TFTP, no-ping);
  mini-TFTP on the runner (UDP 69). Sandbox denies dnsmasq BPF + ICMP raw
  sockets; no entitlements exist.
- Ports: 4011/8080/9090 unprivileged; 67/69 privileged (runner).
- Mini-TFTP serve boundary = the sealed manifest; per-request hash check.
  The dispatch loop runs on a plain GCD thread — never block the actor.
- Catalog: schema v19; persisted-model validation mirrors schema 13.
  Referenced-only cards require an attached identity
  (`pendingVerification`/`attached`) before any boot claim or profile is
  legal. "Review locations & Prepare…" (`prepareReferencedISO`) attaches it.
- Gemma tier: payload-live; merge fills only unresolved fields; summary
  (`GemmaAssessmentSummary`) is presentation-only, AI-suggested labeled,
  decode-tolerant; the failure interpreter is prompt+decode+
  `interpretSessionFailure` (engine) — the only missing piece is the
  daemon-side caller (P3).
- The beta toolchain: `Double(Float16)` absent on x86_64; `ldexp` renamed
  `scalbn`; `#expect` macros mis-infer shorthand members inside
  optional-chaining — hoist to a local or fully qualify.
- pkgbuild "write: Permission denied" BOM AppleDouble diagnostics are
  benign (5 lines baseline with the Gemma payload).

## Session discipline

- The operator drives installs (password) and live checks; the agent drives
  code + tests + build lanes.
- Evidence: append under `PXE-Evidence/2026-08-16/` when installed state
  changes.
- Gemma payload + conversion artifacts are never committed.
- Start with `changes/STARTER_PROMPT_FOR_NEW_CHAT.md` in the new chat.

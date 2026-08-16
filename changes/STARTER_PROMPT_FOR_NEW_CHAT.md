# STARTER PROMPT FOR NEW CHAT — paste this whole block into the new chat

You are the PXEase/PXE Studio macOS SwiftUI PXE boot server agent (repo
`/Users/terry/Documents/PXE`, branch `master`, all pushed; HEAD `97d0874`;
installed build T204023Z, CDHash c75236ec). The operator (TJX) is the sole
committer/pusher identity — you are authorized to commit and push under it.
ONE intelligent commit per unit.

Rules: the operator runs `sudo installer -pkg dist/local-helper/...Z.pkg
-target /` (agent may open a Terminal window with the command via
`osascript -e 'tell application "Terminal" to do script "sudo ..."'`; the
OPERATOR types the password — never run sudo, never ask for it). Tests:
`DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer swift test
--filter '<Suite>'`. Builds: `./Scripts/build-local-helper-installer.sh`
(~10 min). NEVER start the PXE server or QEMU during implementation passes.
Never kill the parked harness chains (q0-capture wrappers, PXEStudioDaemon
--runner-only, log stream). The generated PXEStudio.xcodeproj churns — never
hand-edit it, but commit its churn with builds. Read
`changes/HANDOVER_FOR_NEW_CHAT_2026-08-16_SESSION_3.md` and the phase docs
in `changes/` (A→K, newest last) before touching anything.

Solve these four problems in order, each as one committed unit with tests,
then a build lane and an install gate:

1. **Helper heartbeat banner on every launch.** "The helper heartbeat was
   interrupted…" (and occasionally "could not be reached after three
   consecutive observations") appears instantly at launch. Root cause is
   confirmed in `StudioAppModel.startHeartbeatLoop` (~line 3560): no
   warmup grace — the first heartbeat before the daemon connection settles
   raises the banner. Add a silent warmup grace (~15 s, while the
   connection has never been evidenced), set evidence on the first
   successful heartbeat/refresh, keep `HeartbeatMonitoringTests` green
   (they pre-set `connectionState = .available`), add a grace test.

2. **"The image catalog is corrupt: SQLite schema 13 contains boot claims
   for a referenced-only canonical image"** on ISO load/import. Root cause:
   Gemma/deterministic claims (family, architecture, kernel args, firmware
   rows) persist on referenced-only cards with NO attached
   `source_observation_identity`; schema 13 forbids any claim there. Fix:
   (a) gate admission so un-identity-backed referenced cards persist only
   display name + actionRequired; (b) make the validator self-heal for this
   exact shape (downgrade claims instead of throwing corrupt — precedent
   `9ec2796`); (c) repair the operator's live catalog
   (`PXEase/Library/catalog.sqlite3` — clear claims on Bazzite/CachyOS/
   Nobara, delete firmware/kernel-arg rows, remove the 0-byte
   `PXEase/catalog.sqlite3` stub) with the app quit.

3. **Failure-insight producer** (phase K follow-up): the daemon's session
   lifecycle must call `interpretSessionFailure(...)` on failure events and
   attach the verdict to `ClientSession.failureInsight` so Devices &
   Sessions renders the diagnosis block for real.

4. **Data-root ownership**: when absent, the root daemon recreates the data
   root as root and the user write lane fails. Consider a code fix
   (daemon-side root-ensure chowns to the operator account).

Also note: the operator's network config was wiped with the data root —
the app shows "Not configured"; reconfigure (en7, 192.168.68.107, HTTP
8080, proxyDHCP) before live Start, and expect the operator to re-verify
the ISO-tab crash fix and the Gemma draft prefill on the next install.

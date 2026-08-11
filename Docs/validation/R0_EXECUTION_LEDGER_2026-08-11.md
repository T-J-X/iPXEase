# PXEase R0 execution ledger

**Plan:** `PXEASE-CAP-2026-08-11`
**Scope record:** `R0-ESR-2026-08-11-v1`
**Evidence root:** `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/`
**Initial rollback point:** `d3d2439a43d95b9f85643fead6d2cad982464eb0`

This append-only ledger records bounded checkpoint results. `PASS`, `FAIL`, and
`INCONCLUSIVE` are executed outcomes. `OUT_OF_SCOPE` is reserved for the frozen
scope predicates and explicit approvals in the scope record. It is never a pass.

| UTC | Slice/gate | Commit before | Commit after | Result | Evidence manifest | Open risk/blocker | Rollback ref | Next action |
|---|---|---|---|---|---|---|---|---|
| 2026-08-11T08:30:08Z | A/P0 preflight start | `d3d2439` | — | `IN_PROGRESS` | external root pending | beta 5 absent/unqualified; privileged installed snapshot requires administrator approval; remote fetch/push not yet authorized | `d3d2439` | complete read-only truth reconciliation; freeze scope; present Human Gate for privileged snapshot |
| 2026-08-11T08:35:00Z | A/P0 non-privileged reconciliation | `d3d2439` | `2dacd9e` | `INCONCLUSIVE` | `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/A-P0-baseline/manifest.json` (scope `61010bc2…`, manifest created) | administrator-approved privileged installed-state/schema snapshot still pending; remote fetch remains gated | `d3d2439` | obtain the single named administrator approval; re-read live state and close A |
| 2026-08-11T08:45:00Z | A/docs authority and current-state drift | `66fd0f3` | — | `IN_PROGRESS` | tracked diff pending commit | README/Architecture/Development/known-limitations required current authority/count/pair corrections; source and schemas unchanged | `66fd0f3` | review diff, commit documentation-only correction, retain A as pending privileged snapshot |
| 2026-08-11T08:50:00Z | A/docs authority and current-state drift | `66fd0f3` | `6ca9300` | `PASS` | `git diff --check`; current claim scan; documentation-only diff | current privileged installed-state/schema snapshot and remote fetch remain pending; Slice A remains open | `66fd0f3` | obtain the named administrator approval; re-read and capture privileged state |
| 2026-08-11T08:53:25Z | A/P0 approved privileged reconciliation | `c356201` | `c6d7ea9` | `PASS` | `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/A-P0-baseline/privileged-approved-20260811-v2/`; updated baseline manifest | remote fetch remains a separate named Human Gate; no install/start/stop/migrate/delete/network mutation performed | `c356201` | proceed with beta-5 B lanes; retain beta 3 and global selection unchanged |
| 2026-08-11T08:54:29Z | B4/S10 capture filter compilation | `c356201` | `c6d7ea9` | `INCONCLUSIVE` | `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/B4-filter-contract-20260811/` | `tcpdump -d`/`-ddd` pass; bounded live fixture still needs one approved capture operation | `c356201` | complete bounded live fixture, then continue B1/B2/B3 |
| 2026-08-11T08:58:00Z | B-T0 beta-5 identity/capability probes | `c356201` | `c6d7ea9` | `PASS` | `Docs/validation/B_TOOLCHAIN_COMPATIBILITY_2026-08-11.md`; Xcode 27.0 `27A5237l`, Swift 6.4, SDK 27.0 probes | path is `/Applications/Xcode-beta.app` rather than planning example; no rename/global selection; license/first-launch not automated | `c356201` | deterministic generation/resolution and unchanged baseline compile/test under `DEVELOPER_DIR` |
| 2026-08-11T09:37:32Z | B3 Sparkle dependency and security diff | `c6d7ea9` | `867124f` | `PASS` | `Docs/validation/B3_SPARKLE_SECURITY_2026-08-11.md`; official 2.9.5 revision/checksum; `Scripts/check.sh` log `/tmp/pxease-beta5-b3-check.log` | final identity-specific Sparkle wiring and signed installed-update proof remain S08/R/T gates; prebuilt Downloader.xpc residual boundary is explicitly recorded | `c6d7ea9` | continue provider and lifecycle lanes; do not enable feed or automatic updates |
| 2026-08-11T09:37:32Z | B-T1 deterministic generation and package resolution refresh | `c6d7ea9` | `867124f` | `PASS` | `Docs/validation/B_TOOLCHAIN_COMPATIBILITY_2026-08-11.md`; exact Sparkle 2.9.5 graph and refreshed lock/project hashes | Xcode test-manager execution and live capture remain open | `c6d7ea9` | retain task-local beta-5 `DEVELOPER_DIR`; proceed to provider/source qualification |
| 2026-08-11T09:37:32Z | B-T2 build and repository check | `c6d7ea9` | `867124f` | `PASS` | `/tmp/pxease-beta5-b3-check.log`; SwiftPM build/tests, generated Xcode resolution/build, production fixture guard, and Q2 smoke all passed on arm64 | AppIntents metadata warning is upstream informational; Xcode test-manager execution is not included in this pass | `c6d7ea9` | preserve the evidence log and continue independent gates |
| 2026-08-11T09:37:32Z | B-T3 test floor and Xcode test build | `c6d7ea9` | `867124f` | `IN_PROGRESS` | `/tmp/pxease-beta5-b3-swift-tests.log`; 667 SwiftPM tests passed; Xcode `build-for-testing` passed | beta-5 Xcode test-manager execution waits for native host authorization and has no completed result bundle | `c6d7ea9` | pause only for the named Xcode test-runner Human Gate; continue safe non-UI lanes |
| 2026-08-11T09:43:10Z | B4 provider/executable currency refresh | `d0c9377` | `2ea1394` | `PASS` | `Docs/validation/B4_PROVIDER_CURRENCY_2026-08-11.md`; official Ubuntu/Debian/Arch metadata; focused provider tests; `/tmp/pxease-beta5-b4-check.log` | signed-provider OpenPGP transport matrix and actual client qualification remain open; Arch detached-ISO signature contract is now exact | `d0c9377` | continue C–T qualification lanes; preserve Action Required status until real provider/boot evidence |
| 2026-08-11T09:46:00Z | B-T4a current-host inert UI | `b27f214` | `efbd63e` | `IN_PROGRESS` | `Docs/validation/B_T4A_CURRENT_HOST_UI_2026-08-11.md`; beta-5 candidate launch/menu/socket/quit inspection | helper approval, full Settings/AX/viewport matrix, and test-manager execution remain open; no candidate lifecycle mutation performed | `b27f214` | continue safe model/transport/qualification lanes and await named native gates |
| 2026-08-11T09:52:40Z | B4/S10 bounded live capture runner | `0c8c7a2` | — | `PASS` | `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/B4-live-fixture-20260811-r2/live-fixture/`; exact tcpdump child stopped at five seconds with exit 0 and root-owned pcap | packet-bearing evidence is not proven; pcap is header-only with 0 packets captured | `0c8c7a2` | retain runner fix; require named isolated/controlled packet-source gate before another live fixture |
| 2026-08-11T09:52:40Z | B4/S10 live PCAP content | `0c8c7a2` | — | `INCONCLUSIVE` | same B4 live-fixture manifest, tcpdump log, pcap-stat, and 24-byte pcap | no qualifying DHCP/TFTP/ProxyDHCP/HTTP/SMB packets were present; no synthetic transmission attempted | `0c8c7a2` | keep S10 open and continue independent lanes |
| 2026-08-11T10:04:23Z | S19N LAN/data-plane threat gate | `0c8c7a2` | — | `IN_PROGRESS` | `Docs/validation/S19N_LAN_THREAT_GATE_2026-08-11.md`; canonical beta-5 test log and Q0 readiness bundle | automated controls pass, but exact evidence authority, live wrong-client/interface/packet/resource tests, and Windows SMB hardening/teardown remain open | `0c8c7a2` | continue I/J/L lanes; name the bridge/BPF and licensed-Windows Human Gates when their independent prerequisites are ready |
| 2026-08-11T10:11:26Z | B4/S10 authorized packet-bearing live fixture | `b6d69ee` | — | `PASS` | `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/B5-Q0-vmnet-root-fixture-20260811/`; 3,852-byte pcap, SHA-256 `63e2904f…50683a`, ten decoded DHCP packets, exact fixture cleanup | router DHCP traffic only; no PXEase service path, ProxyDHCP/TFTP/HTTP menu, or Q0 client outcome | `b6d69ee` | close B4/S10 capture contract; keep Q0/S20/S21 and S19N open |
| 2026-08-11T10:11:26Z | Q0 bridge readiness observation | `b6d69ee` | — | `IN_PROGRESS` | `Docs/validation/Q0_VM_READINESS_CURRENT_2026-08-10.md`; same QEMU/PCAP bundle; client `52:54:00:12:34:58` leased `192.168.68.119` | no PXEase ProxyDHCP/TFTP/HTTP run; Q0-A/Q0-B real data-plane evidence still absent | `b6d69ee` | proceed to authorized PXEase bridge/data-plane attempt only after exact helper/publication preflight |

## Checkpoint notes

- The user-provided canonical plan is currently untracked and is preserved
  unchanged as a user-owned control document.
- Correction: the canonical plan is now tracked unchanged by the scope-freeze
  commit `2dacd9e`; the earlier note records its pre-freeze state.
- Existing old worktrees are retained; no unique-commit merge or cleanup action
  is authorized by this run.
- `HEAD...origin/master` was locally reported as `0 0`, but no remote fetch has
  occurred. This is a local-tracking observation, not remote synchronization
  proof.
- The selected Xcode is beta 3 and `/usr/bin/xcrun` fails to load its `arm64`
  `libxcrun` when the host expects `arm64e`; beta 5 is a later Slice B gate.
- No privileged installed-state/schema/listener snapshot is claimed yet.
- The initial manifest inventory intentionally predates tracking the three
  execution-control documents; the current documentation-only tree is 390
  tracked files and 71 validation Markdown files, while the production/test
  Swift inventory remains 94/78.

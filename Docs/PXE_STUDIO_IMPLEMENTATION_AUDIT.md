# PXE Studio implementation audit

> **Frozen historical audit (2026-07-26):** this file intentionally preserves the
> audited baseline, including its then-current demo composition. It is not a live
> status report. Use
> [`MASTER_PLAN_PXE_STUDIO_2026-07-29.md`](MASTER_PLAN_PXE_STUDIO_2026-07-29.md)
> for current state.

**Audit date:** 2026-07-26
**Audit worktree:** `/Users/terry/Documents/PXE-audit`
**Branch:** `codex/audit-handoff-20260726`
**Code baseline:** `3070c70283e575a536afbadbd01bba6700c3a8ff`
**Assignment:** documentation and evidence only; no production code changed

## Executive conclusion

PXE Studio is a substantial, buildable implementation foundation with a real production composition path. The code can register and authenticate a privileged helper, create an owner/PID-bound service lease, render and supervise proxy-only dnsmasq/TFTP, start a non-root SwiftNIO HTTP child, import and classify media into a SQLite-backed managed library, publish iPXE menus/scripts, and clean up owned children and shares.

It is **not an end-to-end proven PXE server**. No VM or physical client has completed the existing-router DHCP → PXE Studio ProxyDHCP → TFTP → iPXE → HTTP menu → supported installer/live chain. No Windows installation, Secure Boot boot, Wi-Fi PXE path, IPv6 PXE path, release-signed helper installation, notarization, or physical ASUS test exists.

The frozen baseline validation was successful:

- `./Scripts/check.sh` exited 0.
- The universal `arm64`/`x86_64` Debug application built successfully.
- All 55 repository tests passed: 27 `PXECore`, 28 `PXEServiceKit`.
- This documentation branch cites that frozen result; it did not rerun the build.

## Evidence-state vocabulary

This audit uses only these states:

- `VERIFIED_LOCAL`: deterministic repository, unit, static, build, or bounded local-runtime evidence exists; it is not physical proof.
- `VERIFIED_PHYSICAL`: a real client completed the stated step with retained runtime evidence.
- `IMPLEMENTED_UNVERIFIED`: a concrete implementation exists, but the step has not been exercised at its real boundary.
- `PARTIAL`: only part of the required behavior exists or a known defect prevents a complete claim.
- `PLAN_ONLY`: documented design without implementing code.
- `MISSING`: no implementation exists.
- `BROKEN`: evidence shows the implemented path does not work.
- `BLOCKED`: the required verification cannot proceed until an identified prerequisite is satisfied.
- `UNKNOWN`: current evidence cannot establish the state.

No item in this audit is `VERIFIED_PHYSICAL`.

## Implemented process architecture

```text
PXE Studio.app (sandboxed user process)
  StudioAppModel / ProductionStudioService
    → ServiceXPCClient (privileged Mach lookup: dev.pxestudio.daemon)
      → PXEDaemonXPCListener (root launch daemon; reciprocal signing checks)
        → DaemonServiceRuntime (authoritative mutation and snapshot dispatcher)
          → ManagedLibrary / CatalogStore / hdiutil
          → PXEServiceCoordinator
            → DNSMasqSupervisor (root launches pinned dnsmasq; dnsmasq drops to nobody)
              UDP 67 / UDP 4011 ProxyDHCP, UDP 69 TFTP
            → ChildProcessSupervisor → PXEHTTPServer (drops to nobody)
              TCP 8080 GET/HEAD/ranges beneath managed root
            → TemporarySMBShareManager (implemented primitive; no production Windows caller)
```

The Debug app selects `LocalStudioService` unless `PXE_STUDIO_SERVICE_MODE=production`; that demo adapter is intentionally inert and contains simulated images/sessions. Release composition selects `ProductionStudioService`. Demo screens and simulated ASUS/Windows state are UI evidence only and must never be treated as boot evidence.

## Ports and content paths

| Function | Process | Binding/configuration | Published content |
|---|---|---|---|
| Normal IPv4 lease | Existing router, not PXE Studio | UDP 67/68 | Address, router, DNS, lease options |
| ProxyDHCP/PXE service | Pinned dnsmasq 2.93, supervised by root daemon and configured to run as `nobody` | UDP 67 and dnsmasq PXE service behavior on UDP 4011; proxy range only | Boot server/filename/HTTP chain target; no address pool |
| Initial bootstrap | dnsmasq TFTP | UDP 69 plus TFTP transfer sockets; `tftp-secure`, managed `TFTP` root | `undionly.kpxe`, `shimx64.efi`, signed sibling `ipxe.efi`, other staged verified artifacts |
| Menu and bulk assets | `PXEHTTPServer`, dropped to `nobody` | Selected numeric IPv4, TCP 8080 by default, maximum 64 connections | `/boot/menu.ipxe`, `/boot/image/{UUID}.ipxe`, `/assets/{UUID}/…`, `/healthz` |
| Windows source | `/usr/sbin/sharing` through root daemon | On demand, read-only SMB | Primitive exists; production workflow disabled |

## Required 18-step IPv4 trace

### Steps 1–9

| # | Step and implementation | Process, port, and configuration | Existing test or local evidence | Expected runtime evidence | Current evidence state | Gap and exact next verification action |
|---:|---|---|---|---|---|---|
| 1 | **Application launch.** `Sources/PXEStudioApp/PXEStudioApp.swift`: `PXEStudioApp`, `StudioAppDelegate`; `StudioServiceEnvironment.makeDefault()` chooses demo or production facade. | `PXE Studio` user process; no listener merely from construction. Debug defaults to inert local preview; Release defaults to production XPC. | Universal Xcode Debug app built; eight UI baseline screenshots were captured. No test asserts production composition after signing. | Console/process record showing the packaged app launches, production mode is selected, no network listener exists before Start, and the correct build/signing identity is active. | `VERIFIED_LOCAL` | Production packaged launch is unverified. Launch a release-signed candidate on a clean Mac, record mode/signing/helper status, and confirm pre-Start listener absence. Not part of Phase 0 unless a suitable signed build exists. |
| 2 | **Wired-interface selection.** `StudioNetworkInterfaceDiscovery.activeWiredInterfaces()` filters `SCNetworkInterface` type Ethernet and active IPv4; `StudioAppModel.refreshNetworkInterfaces/selectNetworkInterface`; daemon `IPv4InterfaceResolver.resolve` checks only active name/address/netmask. | App selection should be `en7`; numeric IPv4 is carried in `DaemonStartPayload`. No port yet. | UI source inspection; validation fixture for `cand-interface-binding` showed daemon acceptance is not Ethernet-specific. No checked-in unit test asserts the SC Ethernet filter. | UI record of `en7`, `ifconfig`/System Configuration evidence that it is up/running Ethernet, exact numeric IPv4/netmask, and packet capture on `en7`. | `PARTIAL` | GUI filtering exists, daemon enforcement does not. For Phase 0 explicitly select and independently confirm `en7`; later make the daemon validate active Ethernet and add tests for Wi-Fi/loopback rejection. |
| 3 | **Helper connection/approval.** `HelperServiceRegistration` uses `SMAppService.daemon(plistName:)`; `ProductionStudioService.connect`; `ServiceXPCClient`; `PXEDaemonXPCListener`; reciprocal team/bundle signing requirements. | Global Mach service `dev.pxestudio.daemon`; helper launch plist uses `RunAtLoad` but the daemon remains data-plane inert until Start. | Property-list/entitlement lint and universal app assembly passed. Source checks show native signing requirements plus PID-to-`SecCode` defense in depth. | System Settings approval, `SMAppService` enabled state, launchd service identity, successful protocol negotiation, unsigned/wrong-team rejection, and no listener before Start. | `IMPLEMENTED_UNVERIFIED` | Tested app was not Developer ID signed; no installed-helper or two-account acceptance exists. Perform signed clean-machine registration/peer-rejection acceptance before public release. For a local engineering Phase 0, document the exact helper build and approval state. |
| 4 | **Service lease creation.** `DaemonServiceRuntime.start` reserves `owner`; `PXEServiceCoordinator.start`; `ServiceLeaseManager.acquire`; app heartbeats every 10 seconds, daemon TTL 30 seconds. | Control plane only; lease owner is authenticated XPC PID/eUID. | `leaseHeartbeat`; `ServiceLifecycleTests.leaseExpiry`, `gracefulQuit`, `staleHeartbeat`; coordinator/runtime tests cover idle snapshot and idempotent command handling. | Snapshot containing running state/lease ownership, three successful heartbeats, then either continued service or observed expiry cleanup when heartbeats stop. | `VERIFIED_LOCAL` | State-machine behavior is locally verified, but cross-process installed-helper timing is not. During Phase 0 record snapshot/heartbeat continuity; later test crash, PID exit, clock correction, and lease expiry with live children. |
| 5 | **Configuration validation.** `DaemonStartPayload`; `IPv4InterfaceResolver.resolve`; `ServerConfiguration`; `DNSMasqConfigurationRenderer.validate/preflight`; `HTTPServerConfiguration.validated`; `DiagnosticEngine`. | Numeric IPv4 and subnet; TCP 8080; required port probes UDP 67/69/4011 and TCP 8080; proxy mode mandatory. | Core and ServiceKit dnsmasq renderer tests; decoded configuration validation; IPv4/path tests; router DHCP diagnostic test; `check.sh` verified dnsmasq version/hashes. | Exact rendered config, successful `dnsmasq --test`, selected address present on `en7`, required bootstrap files readable, no port conflict, router DHCP evidence, HTTP bind validation. | `VERIFIED_LOCAL` | Start does not require a prior successful router-DHCP diagnostic, and daemon wired enforcement is incomplete. Phase 0 must make these human-reviewed gates; V2 should make network-safety preflight authoritative. |
| 6 | **Service startup.** `DaemonServiceRuntime.start`; `BundledComponentLocator.locateAndValidate/stageBootstraps`; `BootScriptPublisher.publish`; `PXEServiceCoordinator.start`; `DNSMasqSupervisor.start`; `ChildProcessSupervisor.start`. | dnsmasq ProxyDHCP/TFTP on selected interface; HTTP child on selected numeric IPv4:8080; children intended to run as `nobody`; managed state under `/Library/Application Support/PXE Studio`. | Hash/staging test, publisher route test, child supervisor/timeout tests, universal helper build. No checked-in live listener integration test. | Process identities and arguments, successful dnsmasq preflight, listener inventory bound only as expected, HTTP `/healthz`, no DNS/full-DHCP service, state ledgers present. | `IMPLEMENTED_UNVERIFIED` | No production listener has been started under retained evidence. Phase 0 should record pre/post listener and child-process state before allowing the client to boot. |
| 7 | **Existing router supplies the normal IPv4 lease.** The product relies on external router DHCP; `DiagnosticEngine.routerDHCPReport` reads the Mac's cached `ipconfig getpacket` server identifier without transmitting. | Router UDP 67/68; PXE Studio has no address pool. | `routerDHCPDiagnostic` validates cached server-identifier handling. Renderer tests prove only that generated config is proxy mode. | PCAP showing router DHCPOFFER/DHCPACK supplies nonzero client `yiaddr`, lease time, router/DNS, and server identifier; identify router MAC/IP. | `UNKNOWN` | No client capture exists. In Phase 0 begin capture before Start and prove the router—not PXE Studio—provides the client's normal lease. Stop immediately if another lease authority appears. |
| 8 | **PXE Studio supplies ProxyDHCP metadata only.** `DNSMasqConfigurationRenderer.render` emits `port=0`, `dhcp-range=…,proxy,…`, boot rules, no `dhcp-authoritative` or pool. | dnsmasq responds on UDP 67/4011 on `en7`; metadata includes TFTP/HTTP target. | `DNSMasqRendering` and `DNSMasqRendererTests.rendersSafeProxyConfiguration` assert proxy mode, option 175, firmware tags, numeric HTTP URL, and absence of authoritative DHCP. | PCAP correlating router lease packets with a separate PXE reply that has no address lease/normal gateway assignment and contains only PXE boot metadata. | `IMPLEMENTED_UNVERIFIED` | Rendered configuration is locally verified; live behavior is not. In Phase 0 retain decoded packet fields and packet numbers proving the separation of authorities. |
| 9 | **Client fetches the architecture-appropriate TFTP bootstrap.** `BundledComponentLocator.stageBootstraps`; dnsmasq firmware tags for client architecture 0, 7, and 9; BIOS uses `undionly.kpxe`, UEFI uses `shimx64.efi`. | Client RRQ to UDP 69, then TFTP transfer sockets; read-only staged root. | Manifest/hash gate, `secureBootStagingNames`, dnsmasq firmware renderer tests. | DHCP option 93/client-arch, selected filename, TFTP RRQ/DATA/ACK, byte count/hash matching staged artifact, and firmware execution transition. | `IMPLEMENTED_UNVERIFIED` | No client has fetched a bootstrap. Phase 0 records architecture, filename, TFTP transaction, transfer completion, and exact staged file hash. |

### Steps 10–18

| # | Step and implementation | Process, port, and configuration | Existing test or local evidence | Expected runtime evidence | Current evidence state | Gap and exact next verification action |
|---:|---|---|---|---|---|---|
| 10 | **iPXE chainloads.** Pinned iPXE 2.0.0 artifacts are staged; dnsmasq boot rules hand firmware the bootstrap. | TFTP bootstrap execution on client; the subsequent iPXE DHCP request moves toward HTTP. | Artifact hashes and staging-name tests; no executable firmware test. | Client console/iPXE banner plus PCAP showing the post-bootstrap DHCP request from iPXE. | `IMPLEMENTED_UNVERIFIED` | Neither SeaBIOS, OVMF, nor physical firmware has executed the artifact. Phase 0 captures the ASUS screen and the second DHCP transaction. |
| 11 | **Second iPXE request is recognised without a loop.** ServiceKit and Core renderers emit `dhcp-match=set:ipxe,175`, use `tag:ipxe` for the HTTP menu, and use `tag:!ipxe` for bootstrap service entries. | DHCP option 175; HTTP URL `http://<numeric-ip>:8080/boot/menu.ipxe`. | Both dnsmasq renderer suites explicitly assert option 175 and loop-breaking tags. | PCAP showing option 175 on the second request, one bootstrap sequence only, and the HTTP menu URL returned rather than another TFTP filename. | `VERIFIED_LOCAL` | Configuration logic is verified locally; firmware behavior is not. Phase 0 must prove no repeated RRQ/chainload cycle and record packet numbers. |
| 12 | **iPXE fetches the HTTP menu.** `BootScriptPublisher.publish` writes `Library/Boot/menu.ipxe`; `HTTPAssetRouter.route` maps `/boot/menu.ipxe`; `PXEHTTPServer` supports GET/HEAD. | Client TCP to selected numeric IPv4:8080; `GET /boot/menu.ipxe`. | `menuScript`, `publishedUbuntuRoutes`, and `HTTPRouteAllowlist`; HTTP server builds. | TCP handshake, HTTP 200, content length, script bytes/hash, and iPXE-rendered menu on the client. | `IMPLEMENTED_UNVERIFIED` | Publisher/router are locally verified, but no network client fetched the menu. Phase 0 records HTTP access from the ASUS and a screen photograph of the generated menu. |
| 13 | **User selects an image.** `IPXEScriptRenderer.renderMenu` emits deterministic `item`, `choose`, and `chain` commands for Ready catalog entries only; production profiles are derived from Ready images. | iPXE menu on client; selection chains `/boot/image/{UUID}.ipxe`. | `menuScript`; publisher test verifies the menu and image route. | Operator records chosen image title/UUID and the ensuing HTTP image-script request. | `IMPLEMENTED_UNVERIFIED` | No real iPXE menu interaction exists. Phase 0 selects the one verified Ubuntu entry and records screen plus request. |
| 14 | **PXE Studio serves the image-specific script.** `BootScriptPublisher.makeBootEntry/publish`; `IPXEScriptRenderer.renderBootScript`; `HTTPAssetRouter` UUID allowlist for `/boot/image/{UUID}.ipxe`. | TCP 8080 GET; immutable generated script beneath `Library/Boot/Images`. | `linuxScript`, escaping tests, `publishedUbuntuRoutes`, route allowlist. | HTTP 200, script hash/content, numeric URLs, expected kernel/initrd and Ubuntu `url=…/source.iso` arguments. | `VERIFIED_LOCAL` | Script generation/routing are locally verified, not consumed by iPXE. Before Phase 0 Start, review the exact generated script; during the run retain its request and bytes. |
| 15 | **Client fetches kernel/initrd/WIM/other assets.** `HTTPAssetRouter` exposes only UUID-scoped managed assets/source ISO; `SafeAssetResolver`; `HTTPAssetRequestHandler` streams GET/HEAD/ranges; connection quota is 64. | TCP 8080; `/assets/{UUID}/{path}` and `/assets/{UUID}/source.iso`. | Safe resolver/traversal/symlink tests, HTTP range tests, route tests, published Ubuntu route test. | GET/HEAD/range requests, HTTP status/content length, bytes served, client progress, and hashes matching manually inspected managed files. | `IMPLEMENTED_UNVERIFIED` | No live transfer or telemetry exists. Phase 0 captures packet/HTTP requests and compares expected file sizes/hashes. WIM/SMB are explicitly excluded. |
| 16 | **Installer or live environment starts.** Ubuntu/recipe paths are classified and rendered; Ubuntu receives `ip=dhcp boot=casper url=<managed ISO>`. Debian has layouts; Fedora/Arch remain Action Required when support trees are incomplete. | Client kernel/initrd execution, then HTTP installation source; no PXE Studio port change. | Recipe matching, release gates, classifier tests, script renderer tests. | Client screen/log showing the verified Ubuntu kernel/initrd entered the installer/live environment and can see its installation source. | `IMPLEMENTED_UNVERIFIED` | No VM or physical boot has reached this point. Phase 0 ends at the installer welcome/live entrypoint; do not partition, install, or mutate client disks. If it fails, retain console and packet evidence and stop. |
| 17 | **Session state and diagnostics are recorded.** Domain models define sessions/events/throughput; `DiagnosticEngine` records preflight reports; `DaemonServiceRuntime.snapshot` returns diagnostics/imports but no sessions and zero throughput. | Control-plane XPC snapshot; no telemetry port. | DTO round-trip and diagnostic unit tests. Demo UI has simulated sessions only. | Authoritative timestamps/stages for DHCP, TFTP, menu, image, assets, installer; byte counters and HTTP/TFTP connection state; exportable diagnostics. | `PARTIAL` | Production sessions, event subscription, persistent history, TFTP/HTTP telemetry, and transfer attribution are missing. Phase 0 must use PCAP/operator notes. Implement authoritative telemetry before release claims. |
| 18 | **Stop/Quit closes listeners and removes temporary resources.** `StudioAppDelegate.applicationShouldTerminate`; `StudioAppModel.stopForApplicationTermination`; `DaemonServiceRuntime.stop/shutdown/cleanUpOrphanedShares`; coordinator stops dnsmasq/HTTP/SMB; mount/process/share ledgers support crash recovery. | XPC Stop, SIGTERM/INT/KILL escalation for owned children; removal of ledgers/shares/mounts; listener absence on UDP 67/69/4011 and TCP 8080. | Lifecycle quit/idempotency tests, child timeout/reap tests, SMB ownership test, disk mount crash cleanup test. | App reports Offline, no owned processes/listeners, no PXE Studio SMB share/mount, no active lease, and clean restart remains inert. | `PARTIAL` | No installed-helper cleanup acceptance exists; `cand-offline-quit-import`, wall-clock lease, and shutdown admission notes remain. Phase 0 explicitly Stop then Quit and retain before/after `lsof`, process, share, mount, and snapshot evidence. |

## Capability evidence matrix

| Capability | Implementing files and symbols | Current state | Evidence and gap |
|---|---|---|---|
| Service Management / launch daemon | `HelperServiceRegistration`; `dev.pxestudio.daemon.plist`; `PXEStudioDaemonMain` | `IMPLEMENTED_UNVERIFIED` | Plists lint and bundle assembly pass. Release-signed registration/approval/update/uninstall acceptance is missing. `RunAtLoad` starts the control daemon, but construction is listener-data-plane inert. |
| Reciprocal XPC signing/authentication | `XPCClientCodeSigningValidator`, `PXEDaemonXPCListener`, `ServiceXPCClient` | `IMPLEMENTED_UNVERIFIED` | Native code-signing requirements and PID `SecCode` check exist. No release-signed peer-rejection or two-account test. Code signing authenticates the executable, not the management owner. |
| Version negotiation | `DaemonXPCExportedService.negotiateVersion`; `ProductionStudioService.connect` | `VERIFIED_LOCAL` | Integer protocol v1 negotiation exists. Rich `PXECore` version/capability DTOs are not the active XPC wire contract, and the client ignores the returned value after a successful call. |
| Idempotency / revisions | `DaemonServiceRuntime.admit/finishCommand`; command fingerprints and 256-entry in-memory response cache | `PARTIAL` | Same client identity/command ID returns cached result and conflicting reuse is rejected; test exists. Cache is not durable across daemon restart; many richer DTO expected-revision semantics are not active. |
| Lease/heartbeat | `PXEServiceCoordinator`, `ServiceLeaseManager`, app heartbeat loop | `VERIFIED_LOCAL` | Deterministic tests pass. Wall-clock expiry rather than monotonic elapsed time is a Low finding; live-child expiry is unverified. |
| Stop/Quit/crash/reboot cleanup | app delegate/model; runtime shutdown; process/mount/SMB ledgers | `PARTIAL` | Strong ownership/retry primitives exist. No clean-machine/live-listener matrix; Offline Quit can miss detached import work. |
| Wired-interface enforcement | GUI SCNetworkInterface filter; daemon `IPv4InterfaceResolver` | `PARTIAL` | GUI is Ethernet-only; daemon is name/address-only. Start does not make successful router-DHCP diagnostics mandatory. |
| ProxyDHCP UDP 67/4011 | `DNSMasqConfigurationRenderer`, `DNSMasqSupervisor` | `IMPLEMENTED_UNVERIFIED` | Proxy-only deterministic config passes tests. No live packet proof or binding acceptance. |
| TFTP UDP 69 | dnsmasq configuration; `BundledComponentLocator.stageBootstraps` | `IMPLEMENTED_UNVERIFIED` | Read-only verified artifacts are staged. No RRQ or transfer completed. |
| HTTP TCP 8080 | `PXEHTTPServer`, `HTTPAssetRouter`, `SafeAssetResolver` | `VERIFIED_LOCAL` | Routes, ranges, containment, quotas, idle/stall limits, and build pass locally. No LAN transfer/soak or authoritative telemetry. |
| Numeric IP generation | `DaemonStartPayload`, `ServerConfiguration`, `HTTPServerEndpoint`, dnsmasq and iPXE renderers | `VERIFIED_LOCAL` | Parsers/renderers reject nonnumeric/unsafe values and tests assert numeric URLs. Live address-change behavior has not been accepted. |
| Architecture selection / loop prevention | dnsmasq architecture tags 0/7/9 and option 175 | `VERIFIED_LOCAL` | Renderer tests pass. No BIOS/UEFI client has exercised the mapping. Other firmware architecture values are not supported. |
| BIOS artifacts | pinned `x86_64/undionly.kpxe`; staged as `undionly.kpxe` | `IMPLEMENTED_UNVERIFIED` | Hash and staging verified; no SeaBIOS/physical execution. |
| UEFI artifacts | pinned x86-64 SNP/full and staged signed shim chain | `IMPLEMENTED_UNVERIFIED` | Hash/staging verified; no OVMF/physical execution or hardware fallback selection UI. |
| Secure Boot | signed iPXE shim/SNP/full artifacts; recipe policy mapping | `PARTIAL` | Bootstrap authenticity is pinned. Imported kernel/initrd/WIM signatures are not verified, UI can overclaim, and no firmware test exists. |
| Managed catalog | `ManagedLibrary`, `CatalogStore`; SQLite `user_version=1`, WAL/FULL sync, 64 MiB payload cap | `VERIFIED_LOCAL` | Eight catalog/storage tests cover round-trip, legacy JSON migration, corruption/future version rejection, transactional preservation, read-only empty load, and ISO bytes outside DB. Long-running repair/upgrade acceptance is missing. |
| Import flow | read-only file handle → copy/hash → `hdiutil` mount → classifier/recipe → asset extraction → catalog/publisher | `PARTIAL` | File-handle/path controls and tests exist. Empty/unverified assets can become Ready; metadata symlink, source-growth, and capacity findings remain; no publisher-signature validation. |
| Linux recipes | Ubuntu 24.04*/26.04*, Debian 12*/13*, Fedora 43*/44*, Arch 2026.* | `PARTIAL` | Match/render tests pass. Ubuntu/Debian are advertised only after matching, but none booted; Fedora and Arch intentionally remain Action Required without complete support trees. Derivatives are not implemented. |
| Windows/wimboot/WinPE/SMB | Windows metadata, bundled wimboot, `TemporarySMBShareManager` | `PARTIAL` | `supportsWindowsSMB=false`; classifier makes Windows Action Required; publisher returns no Windows entry. No WIM injection, share session, setup launch, driver path, cleanup acceptance, or installation. |
| Diagnostics | `DiagnosticEngine`, UI diagnostics | `PARTIAL` | Read-only checks cover interface/address, cached router DHCP, port occupancy, dnsmasq/hdiutil, firewall state, and library. They do not prove client reach, firewall allowance, packet semantics, or content trust. |
| Sessions and telemetry | Core session/throughput models; runtime snapshot | `MISSING` | Production snapshot returns no sessions and zero throughput; individual service rows are inferred from overall running state. Demo data is simulated. |
| Boot profiles | Core model; runtime derives one profile per Ready image | `PARTIAL` | Production persistence, ordering, enable/disable, custom arguments, and revision-conflict handling are absent; production UI disables profile edits. |
| Updates | Sparkle 2.9.4 dependency, settings text | `PLAN_ONLY` | Automatic checks disabled; no HTTPS appcast or EdDSA public key. No update/rollback/helper replacement acceptance. |
| Signing/notarization/source offer | `build-app.sh`, `notarize.sh`, corresponding-source workflow | `IMPLEMENTED_UNVERIFIED` | Scripts validate signatures, manifest alignment, source offer, notary submission/stapling. No Developer ID/notarized artifact was produced or accepted. |

## Media and boot support status

| Area | Honest status |
|---|---|
| IPv4 | Wired, same-L2, existing-router ProxyDHCP is the only implemented design. Generated URLs are numeric IPv4. Packet separation of router lease and PXE metadata is unproved. |
| IPv6 | No product configuration, UI, recipe, URL, diagnostic, or test path. dnsmasq's compiled DHCPv6 feature is not product evidence. |
| Legacy BIOS | `undionly.kpxe` is pinned/staged; no firmware execution. |
| UEFI x86-64 | Signed/unsigned SNP/full artifacts are pinned/staged; no firmware execution. |
| Secure Boot | Signed initial chain exists; imported payload trust and firmware acceptance do not. Do not advertise support. |
| Ubuntu | 24.04*/26.04* recipe, kernel/initrd extraction, ISO-over-HTTP script. Local detection/render only. Best candidate for Phase 0. |
| Debian | 12*/13* netinst/live layouts match, but live payload/source strategy has explicit caveats and no boot. |
| Fedora | Detection exists, but importer does not stage a complete Anaconda tree; Action Required. |
| Arch | Detection exists, but importer does not stage the complete archiso payload; Action Required. |
| Bazzite/CachyOS/Pop!_OS/Nobara | Not implemented; V2 recipe-pack requirements only. Parent distribution support is not evidence. |
| Windows 10/11 | Metadata and wimboot are present; SMB primitive is contained; production orchestration and boot entry are disabled. No installation. |
| Wi-Fi PXE | Not implemented and not claimed. Firmware capability is unknown. |
| Physical ASUS | No PXE Studio packet, menu, installer, Secure Boot, or Wi-Fi evidence. |

## Known implementation defects and gaps

1. **No decisive boot evidence:** the complete IPv4 chain has never run in a VM or on physical hardware.
2. **Readiness truth is insufficient:** structurally matched zero-byte or unauthenticated kernel/initrd assets can become Ready (`cand-iso-readiness`). This is the most important immediate product-integrity blocker to an unguarded physical test.
3. **Daemon wired enforcement is incomplete:** only the UI filters to Ethernet (`cand-interface-binding`).
4. **Management owner authorization is absent:** authentic signed app identity is not a per-user owner/admin right for start/import/remove.
5. **Aggregate XPC admission is unbounded:** there are no global/per-connection caps, ownership cancellation, or reserved Stop lane.
6. **Importer accounting and containment need hardening:** source growth, extracted-asset capacity, and mounted-metadata symlink candidates remain.
7. **Lease uses wall time:** backward correction can extend elapsed lifetime.
8. **Offline Quit can miss detached import work:** the app's visible state is not always authoritative after connection interruption.
9. **Secure Boot capability mapping overclaims:** recipe metadata becomes a badge without verifying imported payload signatures.
10. **No production session/transfer telemetry:** client stages, TFTP/HTTP byte counters, events, and persistent history are absent.
11. **Windows path is deliberately disabled:** no production share creation, WinPE injection, setup launch, or cleanup sequence.
12. **Production profiles are derived, not managed:** ordering/editing/persistence and event subscription are absent.
13. **Actual XPC contract is narrower than the planned Core DTOs:** rich expected revisions, typed results, capabilities, and subscriptions are not wired end to end.
14. **Snapshot recipe identifier is inaccurate:** `DaemonServiceRuntime.mapImage` maps the public `BootImage.recipeID` to the OS-family raw value rather than the matched recipe identifier. Internal publishing still uses `ManagedBootImage.classification.recipeID`, so this is a UI/API truth defect, not current boot routing.
15. **Start safety is not gated on router-DHCP diagnostics:** onboarding can require it, but the Start command itself does not.
16. **Release evidence is absent:** no signed/notarized clean-machine install, upgrade, downgrade, uninstall, firewall, sleep/wake, IP-change, crash, or 24-hour soak acceptance.

The complete security deployment context is in [`audit/2026-07-26/SECURITY_TRIAGE.md`](audit/2026-07-26/SECURITY_TRIAGE.md).

## End-to-end acceptance gates

### Phase 0: bounded feasibility

Use the exact procedure in [`PHASE0_PHYSICAL_IPV4_TEST_PLAN.md`](PHASE0_PHYSICAL_IPV4_TEST_PLAN.md). Success proves only:

- one existing router supplied the normal client IPv4 lease;
- PXE Studio on `en7` supplied only PXE metadata;
- one architecture-appropriate TFTP bootstrap ran;
- iPXE avoided a loop and fetched the HTTP menu;
- one independently verified Ubuntu LTS image reached an installer/live entrypoint;
- Stop/Quit removed listeners and owned temporary resources.

It does not prove installation, Windows, Secure Boot, Wi-Fi, IPv6, multi-user security, release signing, or general ISO compatibility.

### Later gates

1. SeaBIOS and OVMF UEFI virtual matrix with deterministic PCAP and console capture.
2. OVMF Secure Boot and physical Secure Boot only after imported-payload trust is implemented.
3. Complete Windows 10/11 WinPE → temporary read-only SMB → interactive Setup implementation and real clean installations.
4. Physical hardware/adapter/firewall/sleep/wake/address-change/crash/concurrency matrix.
5. Developer ID, notarization, clean install, helper approval, update, upgrade, downgrade rejection, uninstall, and source-offer acceptance.
6. Accessibility, deterministic visual regression, resource bounds, and 24-hour soak.

## Final audit decision

Continue implementation. Do not market the baseline as a finished PXE server, an arbitrary-ISO boot appliance, a Windows deployment solution, a Secure Boot solution, or a Wi-Fi/IPv6 PXE solution. Run the bounded Phase 0 IPv4 gate after reviewing its manual media-integrity controls, then begin the first V2 library-source slice without changing boot behavior.

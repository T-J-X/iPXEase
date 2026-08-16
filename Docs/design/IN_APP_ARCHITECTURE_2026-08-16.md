# PXEase In-App Architecture — Design Record (2026-08-16)

Status: DRAFT for operator review (authored by the R0 session; committed under the
operator's GitHub identity; no agent commits to main).

## 1. Goal

Make the PXE server live **inside the app**. No separate privileged helper install for
the control plane; the catalog, supervision, status, publication and operations are
in-process Swift. The data plane runs as app-spawned user-level children. The only
privileged component is a **mini-TFTP runner** (binds UDP 69, serves the sealed NBP
assets, nothing else). Everything is resource-tiered: idle stays lightning fast; heavy
components materialize only when needed (Start, diagnostics, preflight, advanced DHCP).

## 2. macOS privilege facts (what forces root today — and what does not)

| Capability | Port | Needs root? | Consequence |
|---|---|---|---|
| DHCP (full authority) | UDP 67 | Yes | Advanced mode only (custom Swift DHCP server) |
| TFTP (NBP handoff) | UDP 69 | Yes | mini-TFTP runner (the only helper) |
| ProxyDHCP (offers) | UDP 4011 | No | app-spawned dnsmasq, user-level |
| HTTP boot (menu/scripts/kernels) | TCP 8080/9090 | No | app-spawned HTTP server, user-level |

The project's boot chain is **already HTTP-routed**: `/boot/menu.ipxe`, `/boot/image/<id>.ipxe`,
`/boot/profile/<id>.ipxe` are HTTP routes; iPXE and UEFI HTTP boot fetch NBPs over HTTP.
ProxyDHCP-only mode (`dhcp-range=...,proxy,...`) binds 4011, never 67 — so the default
"router stays the DHCP authority" invariant needs **no privileged port at all**.

## 3. Responsibility map (current daemon → in-app owner / deleted / replaced)

| Current daemon component | Fate | Notes |
|---|---|---|
| DaemonServiceRuntime control plane (snapshot, catalog, operations, start/stop state machine) | In-app | Pure logic + SQLite/files; moves into the app process; the fixed supervision design is reused as-is |
| ManagedLibrary + catalog (v18) / management (v2) / service-events (v1) | In-app | Migrate to user-owned data root (app container) |
| BootScriptPublisher + immutable generations + publication lock | In-app | Already app-independent logic; retained menu semantics unchanged |
| ServiceIdentityResolver / `_pxestudio` account / sealed roots | Deleted | No privileged data root; ownership checks become app-container ownership |
| ManagementOwnerPolicy / audit tokens / peer-pair / XPC validation | Deleted | No privileged boundary to authorize; replaced by a single user-level admin approval for the mini-TFTP install |
| dnsmasq (proxyDHCP) | App child | Existing in-repo build (`Scripts/build-dnsmasq.sh`), configured in-app, spawned on Start |
| HTTP server | App child | Existing Swift HTTP server binary, spawned on Start |
| TFTP + sealed NBP payloads | mini-TFTP runner | Tiny LaunchDaemon/XPC service: binds 69, serves a read-only payload directory, denies everything else |
| Qualification captures / Test Boot (QEMU) | In-app | Already app-driven (`launchTestClient`); unchanged |
| Update/install lifecycle (local-helper package, postinstall bootout/bootstrap) | Replaced | Single .app (no postinstall); mini-runner has its own tiny installer |
| Diagnostics / preflight | In-app, on demand | Heavy checks run only when invoked (Run Diagnostics / preflight) — never on the open-time poll |

## 4. Resource tiers (open-time must stay light)

- **Idle / open / poll**: catalog metadata reads + retained menu read only. No child
  processes, no publication work, no enumeration. (This is the Stage 0 repair, carried
  forward: the stopped-state observation is the light snapshot read.)
- **Start**: spawn dnsmasq (proxyDHCP 4011) + HTTP; lease-free (no XPC lease exists);
  publication runs at start.
- **Running**: data plane + telemetry + lease-renewal-equivalent supervision (in-process).
- **Diagnostics / preflight**: on-demand heavy checks (ports, binaries, config).
- **Advanced mode**: full DHCP server (subnet/DNS/leases) materializes only when enabled.

## 5. Data root migration

`/Library/Application Support/PXE Studio` (0710 root:_pxestudio) →
`~/Library/Application Support/PXEase` (user-owned; app container if sandboxed).
Migrate catalog v18 / management v2 / service-events v1 with a one-shot importer
(versioned; old root left read-only until the operator confirms, then archived).
Sealed TFTP payloads → mini-runner read-only payload directory (installed by the
mini-runner package; app writes a new payload only under the runner's install gate).

## 6. mini-TFTP runner (the only privileged component)

- Scope: bind UDP 69; serve the NBP assets (ipxe.efi, undionly.kpxe, wimboot, shim)
  from a read-only, sealed, root-owned payload dir.
- Protocol: minimal local control channel (UNIX socket or tiny XPC surface) exposing
  exactly: installPayload, start, stop, status. Everything else denied.
- Auth: the app's code-signing requirement (static identity, as today); no peer-pair
  manifest needed — the runner validates the app's CDHash from its own configuration.
- Lifecycle: launchd-managed; the runner never touches the network beyond UDP 69.
- Legacy-TFTP-only PXE ROMs remain supported through this runner; HTTP-capable clients
  never need it.

## 7. Advanced Mode (sidebar toggle, business tier)

- A toggle in the side panel reveals advanced features; default UI stays simple.
- **Full DHCP server in custom Swift**: subnet, DNS, lease range/policy — PXEase becomes
  the DHCP authority (deliberate, gated deviation from the proxyDHCP-only invariant;
  the invariant text updates in Advanced mode). Implemented as a first-party Swift
  component (DHCP protocol implementation), no third-party code.
- Deep diagnostics, capture lanes, multi-image workflows (business use).

## 8. Onboarding / preflight

- Preflight/helper onboarding is **skippable**; the first-class flow is **add an ISO**
  (library source folder, e.g. `/Users/terry/Documents/ISOS`). The catalog owns folder
  paths — ISOs are never loaded into the app; metadata reads only.
- Server never auto-starts: the data plane materializes only on the explicit Start
  action (after preflight passes when preflight is run).

## 9. Third-party / open-source model (operator-published)

- Every adapted component is its **own package/folder**, crediting the original author,
  customized under the operator's GitHub identity. `THIRD_PARTY_NOTICES.md` +
  `ThirdParty/manifest.json` (runtime hashes) + `Scripts/fetch-source-offer.sh`
  (corresponding-source bundle) are the authoritative attribution record and stay so
  for the in-app design:
  - `dnsmasq` 2.93 — Simon Kelley and contributors; GPL-2-or-3;
    upstream `https://thekelleys.org.uk/dnsmasq/` (git.thekelleys.org.uk);
    built in-repo by `Scripts/build-dnsmasq.sh` (universal arm64/x86_64, integrations
    disabled, no source patch). Proxy-DHCP mode (UDP 4011, "co-operates with another
    DHCP server") and its read-only TFTP server are the exact capabilities the
    in-app data plane uses; legacy TFTP is delegated to the mini-runner.
  - `iPXE` 2.0.0 signed boot bundle — iPXE project contributors; GPL-2-or-later with
    the project's documented licensing clarifications (https://ipxe.org/licensing);
    official BIOS/UEFI/Secure-Boot artifacts redistributed unmodified. HTTP boot and
    scripted boot (`menu.ipxe` over HTTP) are the in-app chain's core.
  - `wimboot` 2.9.0 — iPXE project contributors; GPL-2-or-later; official x86 hybrid
    binary unmodified.
  - `shim` / `OVMF` (edk2) — where shipped for Secure Boot qualification, record their
    upstream repos (github.com/rhboot/shim — BSD-3-Clause; github.com/tianocore/edk2 —
    BSD-2-Clause-Patent) with pinned releases in the notices.
  - SwiftNIO (Apache-2.0) and Sparkle (MIT) remain as shipped.
  - DHCP server — first-party Swift (no third-party attribution needed; approach notes
    may credit dnsmasq's option semantics).
- All commits to main are authored/merged by the operator; the agent prepares work in
  reviewable form only.

## 10. Incremental phases (nothing breaks; product stays usable)

- **Phase A** — Move control plane in-app (catalog/profiles/publication/supervision);
  the daemon shrinks to a data-plane runner (dnsmasq/HTTP/TFTP launch + lease only).
  Keep XPC for the runner; the app's supervision fix already in place.
- **Phase B** — App spawns dnsmasq/HTTP as user-level children; data root migrates to
  the user-owned location; catalog v18 migration tool + tests.
- **Phase C** — mini-TFTP runner package; delete peer-pair, management-owner,
  `_pxestudio`, sealed-root machinery; onboarding gates replaced by skip/add-ISO flow.
- **Phase D** — Advanced tab (custom Swift DHCP server, deep diagnostics); Advanced
  toggle in the sidebar.
- **Phase E** — Remove the old helper install path; qualification identity becomes a
  single bundle; runbook remap (Pass 01/10/S35, the 49-row gate map).

## 11. Known defects carried into the program (must be fixed)

- App SIGABRT (04:20:21Z): NSException in the AppKit constraint-update display cycle
  (app-crash-20260816T042024.ips) — same family as the Charts AxisValueLabel anchor
  crashes. App-level UI defect; fix within Phase A before UI-dependent work.
- 2h-install-lane crash residue (parked harness chains) — operator-owned, recorded.

## 13. Folder-source fast path (refactor contract, operator-directed)

The folder-source model must make "import" metadata-fast: the ISO is read in
place from the source folder (never copied), so the card and its boot profile
must appear immediately from the folder reference. The full multi-gigabyte
SHA-256 becomes a background/optional upgrade, not a gate.

- **Fast add** — `LibrarySourceObservationReconciliationRequest` gains
  `preferMetadataVerification`; when set with no prior content hash,
  `prepareLibrarySourceObservationReconciliation` skips the full-file hash and
  verifies the read-only descriptor's authority seal + byte count only
  (`verifySourceObservationAuthority` + fstat). The observation commits with
  state `pendingVerification` (content_sha256 NULL) and the referenced image
  reaches Ready from the attached location.
- **Profile at admission** — `ensureInitialProfile` runs for the admitted
  reference: family-aware defaults from the image classification (display
  name, supported firmware modes, kernel arguments; first profile becomes
  default). Examples: CachyOS -> Arch-class firmware evidence; Ubuntu ->
  ubuntu; Windows builds -> UEFI/BIOS per evidence.
- **Background upgrade** — "Verify Identity" hashes the exact ISO and
  upgrades the observation (verifiedUnmatched -> attached) without touching
  the card; the readiness note changes from "verification pending" to
  "verified".
- **App flow** — discovered items expose a fast "Add to library" action
  (no verify gate); the cards show immediately; verify remains available as
  the assurance upgrade.

## 13b. Client-aware profile & serving model (operator-directed)

The program reads the client and deals with it; the user never picks firmware
details:

- **Per-image defaults** (at admission): family-classified from the ISO
  (display name, supported firmware evidence, kernel arguments; first profile
  becomes default). Examples: CachyOS/Arch-class -> Arch firmware evidence;
  Ubuntu -> ubuntu; Windows builds -> Windows installer chain.
- **Per-client serving** (at boot time): the menu/serving layer reads the
  client session's firmware, architecture, and Secure-Boot state from the
  handshake and routes automatically: Windows images -> wimboot chain;
  Linux -> iPXE kernel/initrd (UEFI via ipxe.efi/shim, BIOS via
  undionly.kpxe); Secure-Boot-capable clients -> the shim/grub path.
  "Secure Boot on or off" never changes what the user configures - the
  program selects the NBP from the client's actual state.
- The client session tracking (firmware/architecture from the proxyDHCP/HTTP
  handshake) is the input; the retained menu renderer is the output; the
  per-image profiles carry the family defaults; nothing else needs user input.

## 13c. On-device intelligence tier (optional, operator-directed)

A very small on-device LLM (0.5-1.5B, 4-bit, ~1GB; e.g. Qwen2.5-1.5B
Apache-2.0 or Llama-3.2-1B) as an optional enrichment layer, downloaded on
demand in Advanced mode:

- **Classification enhancement** - the deterministic classifier stays the
  authority; the model refines edge cases (CachyOS -> Arch, Bazzite ->
  Fedora-Atomic, Nobara -> Fedora, Windows IoT editions) from the volume
  label + a fast sampled excerpt read in place (first MBs, no full-file
  work), with confidence scores.
- **Boot-profile suggestions** - suggested kernel arguments/install modes,
  always validated by the existing safety rules (safe-kernel-argument and
  profile persistence validation); suggestions never bypass the rules.
- **Never**: client routing/NBP selection (deterministic table from the
  handshake - code, not a model), menu script generation (scripts are
  executed by clients - the retained hash-bound renderer is the only
  producer), or anything in the serving path (latency/determinism).
- Integration: MLX/CoreML on Apple Silicon; a first-party package under the
  operator's identity; the deterministic core works with zero model
  dependency.

## 13d. Bundled model, zero runtime downloads (operator-directed)

**DECIDED: Core ML.** The tiny model ships INSIDE the .app - no user download
of weights or runtime, mirroring the operator's Discord-bot bundling
precedent:

- The Gemma 3 270M weights are converted to `.mlmodelc` at build time by a
  build-phase script (coremltools on the operator's machine, like
  fetch-boot-assets.sh / build-dnsmasq.sh) and bundled in Resources
  (~250-300MB). The app uses only Apple frameworks (CoreML + ANE) - no MLX,
  no third-party runtime, no first-run warmup.
- **Alternative**: mlx-swift or llama.cpp vendored as build-time SPM
  dependencies compiled into the binary (no runtime download; mlx has a
  one-time Metal kernel warmup). Same vendoring pattern as dnsmasq.
- The "download" happens once on the build machine; the user receives the
  model inside the .app. Gemma license recorded in THIRD_PARTY_NOTICES.md
  with the conversion script and source-offer entry.
- Load/unload on demand: the model maps in for the ~50-150 token evidence
  transform and unmaps afterwards (~180-300MB resident while active).

## 14. Constraints / risks (original)

- macOS app sandbox: needs `com.apple.security.network.server` (bind 4011/8080) +
  `network.client`; audit with the Xcode security-settings skill when reworking
  entitlements.
- HTTP-only boot requires iPXE/UEFI HTTP-capable clients; legacy TFTP-only clients are
  served by the mini-runner (no capability loss).
- Concurrency: the actor-isolated daemon logic merges into the app process — use the
  swift-concurrency guidance (isolation boundaries, no main-actor leaks into the data
  plane).
- Test plan: the existing 741 tests port with the service facade already in place
  (StudioServiceFacade); new tests for the runner boundary and the DHCP server.

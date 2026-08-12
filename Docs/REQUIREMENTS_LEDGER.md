# PXE Studio V2 requirements ledger

**Decision state:** final product direction as of 2026-07-26
**Evidence baseline:** `3070c70283e575a536afbadbd01bba6700c3a8ff`
**Purpose:** authoritative scope and acceptance ledger for later implementation chats

Current implementation state and execution order are maintained in
[`MASTER_PLAN_PXE_STUDIO_2026-07-29.md`](MASTER_PLAN_PXE_STUDIO_2026-07-29.md).
This ledger defines requirements; it does not prove that a requirement is
implemented or verified.

## Requirement language

- **Must** is required for the applicable release or gate.
- **Must not** is a product boundary, not a suggestion.
- **May** is allowed but not required for the first implementation slice.
- A compatibility claim is permitted only when its declared path has retained test evidence.
- V2 requirements do not imply that the baseline implementation already provides them.

## 1. Product boundary

| ID | Final requirement |
|---|---|
| PB-01 | PXE Studio is principally a personal local-network macOS application. |
| PB-02 | The default deployment is one Mac host, one approved management owner, and the owner's own network. |
| PB-03 | PXE Studio is not a hosted PXE service, SaaS, or internet-facing administration service. |
| PB-04 | Core operation must not depend on cloud accounts, hosted databases, or an external control plane. |
| PB-05 | The project may later be a free/open-source GitHub project for people to run on their own networks. Public source does not change the default local-only trust boundary. |
| PB-06 | LAN boot protocols and installation media are visible to the selected LAN. The product must not imply confidentiality or preboot client authentication that PXE does not provide. |
| PB-07 | A future shared-Mac mode must explicitly define and enforce the management owner/admin right; authentic app signing alone is not operator authorization. |

## 2. Core iVentoy-killer objective

| ID | Final requirement |
|---|---|
| CO-01 | The owner must be able to run PXE Studio on the Mac, add a supported operating-system image, network-boot a representative supported x86_64 client over wired IPv4 without a USB drive, choose an image from a generated menu, and reach the installer/live/recovery environment using the client’s capability-based BIOS/UEFI path. |
| CO-02 | The normal router must continue to supply the IPv4 lease. PXE Studio must supply ProxyDHCP boot metadata only and must not require router reconfiguration or operate a competing full DHCP server. |
| CO-03 | Wired, same-layer-2 IPv4 ProxyDHCP is the primary supported network path. |
| CO-04 | Compatibility must be recipe-driven, versioned, and evidence-based. Arbitrary ISOs must not be presented as universally bootable. |
| CO-05 | “Ready” must mean that required assets are present, non-empty, plausible, trusted to the declared policy, and that the recipe/release/layout are compatible. Structural filenames alone are insufficient. |
| CO-06 | Unsupported or incomplete media must remain visible with a precise status and must never be silently advertised in the boot menu. |
| CO-07 | Reaching an installer/live/recovery environment is distinct from completing an installation. PXE Studio must not claim disk-install success unless that exact path was accepted on real hardware. |

## 3. Evidence and support states

| ID | Final requirement |
|---|---|
| EV-01 | Product and engineering documentation must distinguish local deterministic evidence from physical client evidence. |
| EV-02 | A distribution/version/firmware combination is Supported only after its declared acceptance fixture reaches the intended entrypoint. |
| EV-03 | Parent-distribution support must not automatically confer support on a derivative. Bazzite is not Fedora evidence; CachyOS is not Arch evidence; Pop!_OS is not Ubuntu evidence; Nobara is not Fedora evidence. |
| EV-04 | Secure Boot support requires proof for the complete loaded payload chain, not merely a signed initial iPXE shim. |
| EV-05 | UI badges, filters, download catalog entries, recipes, release notes, and documentation must derive from the same capability/evidence record. |

## 4. Image Library V2

### 4.1 Sources and scanning

| ID | Final requirement |
|---|---|
| IL-01 | The library must support any number of user-selected source folders. |
| IL-02 | Each source must support recursive or non-recursive scanning. |
| IL-03 | Each source must support include and exclude rules. Rules must be deterministic, inspectable, and validated before use. |
| IL-04 | Each source can be enabled or disabled without deleting its catalogue records or user-owned files. |
| IL-05 | The user can request a manual refresh. Automatic refresh is configurable per source. |
| IL-06 | Filesystem events are hints only. An authoritative reconciliation scan must correct dropped/coalesced events and state after relaunch, volume reconnect, or network-share interruption. |
| IL-07 | External-volume and network-share sources must expose explicit Online, Offline, Missing, Permission Required, and Reconciliation Required states. Temporary disconnection must not erase catalogue identity. |
| IL-08 | Folder access must use persisted security-scoped bookmarks in the sandboxed app. Access is opened only for a bounded scan/import operation and then released. Path strings are display hints, not authority. |
| IL-09 | Scanner traversal must not follow symlinks outside the selected source. It must handle packages, aliases, hidden files, permission failures, replacement, and concurrent changes deterministically. |
| IL-10 | Automatic scanning must be resource-bounded, cancellable, and lower priority than Stop, Quit, heartbeat, cleanup, and active boot transfers. |

### 4.2 Storage and identity

| ID | Final requirement |
|---|---|
| IL-11 | The library must support managed, referenced, and hybrid storage modes. |
| IL-12 | **Managed** means PXE Studio owns a copied file beneath its managed library and may delete it only through an explicit managed-copy deletion action. |
| IL-13 | **Referenced** means the user's original file remains at its source and PXE Studio stores only access/identity metadata and managed support assets. It must never be deleted implicitly. |
| IL-14 | **Hybrid** means the canonical image may have referenced source locations plus selected managed copies/caches/support assets. Each location's ownership must be explicit. |
| IL-15 | One canonical image may have multiple locations. Locations can independently be online, offline, missing, changed, or permission-blocked. |
| IL-16 | SHA-256 is the canonical content identity once calculated. Stable file-system/resource identity and normalized metadata may be used as provisional scan identity but cannot replace content verification. |
| IL-17 | Duplicate detection must distinguish exact content duplicates, probable duplicates awaiting hash, and different images with similar names. |
| IL-18 | The existing managed import behavior must be preserved during V2 migration. Existing managed ISO paths, hashes, assets, catalogue IDs, and readiness state must survive. |

### 4.3 Organisation and discovery

| ID | Final requirement |
|---|---|
| IL-19 | Images support categories and nested categories. Category membership is independent of image location. |
| IL-20 | The Gaming category is a normal user-editable category: it may be renamed, nested, reordered, or deleted, and its membership edited. It is not a hard-coded OS family. |
| IL-21 | Images support any number of tags. Tags are user-editable and can be applied in bulk. |
| IL-22 | The library provides search, compound filters, and sorting over name, provider, OS family, release, architecture, category, tags, compatibility, integrity, location, source, size, and dates. |
| IL-23 | The model and UI must expose Favourites, Recently Used, Hidden, Offline, Missing, Changed, Duplicate, Corrupt, Unsupported, and Action Required states. States are composable; an image may be both Favourite and Offline, for example. |
| IL-24 | Recently Used is based on authoritative boot/session evidence, not merely menu selection or simulated UI state. |

### 4.4 Selection and bulk actions

| ID | Final requirement |
|---|---|
| IL-25 | The native library table/list must support Command-toggle and Shift-range multi-selection with normal macOS semantics, keyboard focus, VoiceOver, context menus, and selection preservation across safe refreshes. |
| IL-26 | Bulk actions must include category, tag, boot profile, integrity verification, support-asset rebuild, hide/show, catalogue removal, and permitted deletion operations. |
| IL-27 | A bulk action must present the resolved item count, ownership consequences, unavailable items, and partial-failure result. It must not silently skip destructive failures. |

### 4.5 Removal and deletion semantics

| ID | Final requirement |
|---|---|
| IL-28 | **Catalogue removal** removes PXE Studio metadata/visibility while leaving every underlying user-owned referenced file intact. |
| IL-29 | **Location removal** detaches one recorded location from a canonical image without deleting that file unless a separate explicit deletion is chosen and authorized. |
| IL-30 | **Managed-copy deletion** deletes only a PXE Studio-owned copy beneath the managed root after an explicit confirmation that names the affected canonical image and remaining locations. |
| IL-31 | **Cache deletion** removes regenerable extracted/support/download cache bytes only; it must not delete the canonical managed ISO or user-owned source file. |
| IL-32 | **User-owned referenced ISO deletion** is a separate, high-friction action. It must identify the exact path/volume, require current security-scoped authority, explain irreversibility, reject offline/ambiguous targets, and never be the default removal action. |
| IL-33 | No import, rescan, deduplication, source disable/removal, category/tag action, profile action, or catalogue cleanup may implicitly delete a user-owned source file. |
| IL-34 | Destructive requests must be authorized for the approved management owner, idempotent, auditable, and scoped to resolved exact targets. |

## 5. Trusted declarative recipe packs

| ID | Final requirement |
|---|---|
| RP-01 | V2 must support trusted declarative recipe packs without loading executable third-party plugins from images or manifests. |
| RP-02 | Planned recipe coverage includes Bazzite, CachyOS, Pop!_OS, Nobara, Fedora derivatives, Arch derivatives, and Ubuntu derivatives. Each project/version earns its own evidence. |
| RP-03 | “Install what is required” means install/update trusted declarative recipe data and verified bootstrap/support assets inside PXE Studio's managed support area. It must not execute code from an ISO or install arbitrary system-wide software. |
| RP-04 | Every recipe declares identifier and version. |
| RP-05 | Every recipe declares provenance and a trusted hash/signature. |
| RP-06 | Every recipe declares supported release range and a deterministic mismatch result. |
| RP-07 | Every recipe declares supported firmware modes and an explicit Secure Boot policy. |
| RP-08 | Every recipe declares required files and minimum validation, including non-empty/plausibility and any publisher-signature requirement. |
| RP-09 | Every recipe declares kernel/initrd/WIM paths and destination names. |
| RP-10 | Every recipe declares kernel arguments with injection-safe typed rendering. |
| RP-11 | Every recipe declares the installation-source strategy: retained ISO, extracted tree, verified mirror, temporary SMB, or other explicit strategy. |
| RP-12 | Every recipe declares bounded extraction rules, expected capacity, output ownership, and rollback behavior. |
| RP-13 | Every recipe carries deterministic regression fixtures and acceptance evidence references. |
| RP-14 | Every recipe declares rollback compatibility so an updated pack cannot strand existing catalogue entries without an actionable state. |
| RP-15 | Recipe-pack updates must be atomic, versioned, reversible, and rejected on provenance/hash/signature or schema failure. |

## 6. Native direct ISO downloads

| ID | Final requirement |
|---|---|
| DL-01 | V2 should provide a native provider-based media catalogue, prioritising official Microsoft media sources, official Linux distribution sources, official project mirrors, and explicit user-configured providers. |
| DL-02 | Provider results must expose product, version, edition, architecture, variant, mirror, expected size, provenance, integrity methods, and current recipe compatibility. |
| DL-03 | Downloads support pause, resume, cancellation, bounded concurrency, network retry with backoff, and a clear terminal state. |
| DL-04 | Storage preflight must reserve the download, verification, managed-import/hybrid-copy, extraction, configured reserve, and rollback overhead as applicable. |
| DL-05 | SHA-256 verification is required when the publisher supplies it. Publisher signatures must be verified where available; “downloaded over HTTPS” is not equivalent to signed provenance. |
| DL-06 | Completed verified media may be automatically imported only when the user selected that option and the ownership/storage result is explicit. |
| DL-07 | Download history records provider, resolved URL/mirror, timestamps, byte count, expected/actual hash, signature result, cancellation/failure, import result, and retained file ownership. |
| DL-08 | Provider manifests are data, not executable code. They must be schema-bounded, signed or explicitly user-trusted, and unable to invoke shells or arbitrary system-wide installers. |
| DL-09 | Optional community provider manifests must display provenance and trust status and cannot silently override official providers. |
| DL-10 | If a Massgrave-related integration is ever considered, it may surface lawful links to official media. It must not bundle or invoke activation bypasses, executable activation tooling, hidden scripts, redistributed ISO images, license circumvention, or obfuscated behavior. |
| DL-11 | A downloaded image is not automatically boot-compatible. Download provenance, file integrity, recipe compatibility, and physical acceptance are separate states. |

## 7. Wi-Fi and IPv6 research boundary

| ID | Final requirement |
|---|---|
| NW-01 | Wired same-L2 IPv4 ProxyDHCP remains the primary supported and release-gated path. |
| NW-02 | Wi-Fi PXE is an experimental research track only. No UI or documentation may present it as supported without a complete tested preboot path. |
| NW-03 | Vendor-specific firmware or preboot Wi-Fi research is optional follow-up and is not an R0 acceptance requirement. |
| NW-04 | Optional future research may examine UEFI wireless-driver availability and firmware Wi-Fi security/authentication constraints; R0 remains vendor-neutral wired IPv4. |
| NW-05 | IPv6 research must cover DHCPv6 PXE and UEFI HTTP Boot, including router/client requirements and macOS listener behavior. |
| NW-06 | Research must examine iPXE wireless support and whether a wired bootstrap followed by another transfer path is useful, without calling that firmware Wi-Fi PXE. |
| NW-07 | Wi-Fi and IPv6 each require explicit packet, firmware, asset, installer, cleanup, hardware, and regression acceptance criteria before support claims. |
| NW-08 | Bundled dependency capability, a firmware menu item, or a successful ordinary Wi-Fi connection is not evidence of PXE support. |

## 8. Native macOS product and visual direction

| ID | Final requirement |
|---|---|
| UI-01 | The product direction is a premium native macOS network-control utility, not a web dashboard inside a desktop shell. |
| UI-02 | Surfaces use graphite/OLED foundations, cyan network status, and indigo/violet primary actions. Colour must not be the only status signal. |
| UI-03 | Liquid Glass is restrained and limited to navigation and transient/interactive controls; operational content remains readable and stable. |
| UI-04 | Use native sidebar, toolbar, table/list/outline, inspector, command, context-menu, drag/drop, focus, selection, and keyboard behaviors. |
| UI-05 | Operational layouts are dense but readable, with clear hierarchy, exact state, sortable columns, progressive disclosure, and no decorative telemetry. |
| UI-06 | Library V2 must accommodate sources, canonical images/locations, categories/tags, compound states, multi-selection, bulk actions, downloads, and recipe evidence without flattening them into one ambiguous list. |
| UI-07 | Accessibility is a release requirement: VoiceOver, keyboard-only operation, Reduce Motion, Reduce Transparency, Increase Contrast, Dynamic Type-equivalent macOS scaling, non-colour status, and meaningful labels. |
| UI-08 | Visual regression must be deterministic and cover representative empty, offline, importing, ready, action-required, multi-selected, bulk-confirmation, external-volume-offline, download, diagnostic, and failure states. |
| UI-09 | Parallel UI-branch work may implement this direction, but its changes must not be claimed in the baseline audit until integrated and verified. |

## 9. Lifecycle, security, and reliability

| ID | Final requirement |
|---|---|
| SR-01 | One approved management owner must be the default. Root service/library mutations require daemon-validated operator authorization appropriate to shared/public use. |
| SR-02 | XPC must retain reciprocal signing checks and add global/per-connection work limits, task ownership, interruption/invalidation cancellation or deliberate draining, stable busy/retry errors, and a reserved control lane for Stop, heartbeat, lease expiry, shutdown, and cleanup. |
| SR-03 | Leases must use monotonic elapsed time and fail closed. |
| SR-04 | Stop/Quit/crash/reboot/update/uninstall must close listeners and remove only PXE Studio-owned children, mounts, shares, and temporary resources. |
| SR-05 | The daemon must independently enforce active wired-interface selection and exact numeric IPv4 binding. |
| SR-06 | Session state, TFTP/HTTP connection/byte telemetry, diagnostics, and event history must be authoritative, bounded, privacy-aware, and exportable. |
| SR-07 | Imports and downloads must be capacity-safe across source growth, copying, extraction, verification, cache, reserve, commit, and rollback. |
| SR-08 | Media metadata and extracted paths must remain beneath the intended mount/managed root even in the presence of symlinks, aliases, races, and crafted filesystems. |
| SR-09 | Developer ID signing, Hardened Runtime, notarization, stapling, clean-machine helper approval, update, upgrade, downgrade rejection, and uninstall must be accepted before signed public binary release. |
| SR-10 | Public binary distribution must include corresponding-source/build materials and license obligations for bundled GPL components. |

## 10. First implementation sequencing decision

The first V2 code slice begins only after Phase 0 is reviewed. It is deliberately library-only:

1. persistent `LibrarySource` model;
2. SQLite schema migration;
3. one user-selected folder with sandbox-safe persisted access;
4. manual non-recursive `.iso` scan;
5. a discovered-image display contract;
6. preservation of existing managed import behavior;
7. deterministic model, migration, bookmark, and scan/reconciliation tests;
8. no change to current boot, readiness, menu, network, XPC Start/Stop, or service behavior.

The exact proposed files, symbols, schema, APIs, non-goals, rollback, and commands are in [`MASTER_HANDOFF_PXE_STUDIO_V2.md`](MASTER_HANDOFF_PXE_STUDIO_V2.md#19-first-safe-v2-implementation-slice).

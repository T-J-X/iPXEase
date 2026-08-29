# Architecture

## Process and trust boundaries

PXEase separates the signed user interface from privileged and network-facing work:

1. `PXEStudioApp` is the sandboxed SwiftUI application and menu-bar controller.
2. `PXEStudioDaemon` is installed as a root launch daemon through `SMAppService` after explicit administrator approval in the signed/notarized lane, or through the exact root-owned legacy `/Library/LaunchDaemons` package contract in the private local lane.
3. The daemon validates XPC clients before accepting a bounded, versioned request envelope: signed builds require the Developer ID team and `dev.pxestudio.app` bundle identifier, while the private ad-hoc lane requires the exact root-owned application CDHash pairing manifest. The current control-plane contract is protocol v21.
4. A pinned dnsmasq child supplies proxyDHCP and read-only TFTP. DNS and full DHCP are outside the supported configuration.
5. `PXEHTTPServer` streams larger assets from the managed content root with `GET`, `HEAD`, ranges, connection limits, and cancellation.
6. Ubuntu and Windows local readiness remain distinct from client qualification. Exact Q1 Linux attended/unattended evidence is retained; Pass 07/Q2 has a complete protected-SMB attended result and its unattended lane is running. Durable production publication still fails closed unless the helper-owned qualification authority contains exact admitted records for the image, firmware, generation, topology, and gate. The current SQLite catalog schema is 22; older schema receipt payloads remain migration fixtures, not the current schema number.

The managed library is the only filesystem tree exposed to clients. The daemon is intended to be the single writer for service configuration and catalog state.

## Current composition status

The service engine, production XPC client, helper registration, and authenticated daemon listener are implemented as separate pieces. Every ordinary app composition, including Debug, selects the production XPC facade; legacy demo and service-mode environment variables are ignored. Constructing the facade does not install the helper or start a listener.

The daemon's no-argument launch mode constructs a stateful `DaemonServiceRuntime`, reconciles orphaned mounts, child processes, and shares, and routes the versioned authenticated XPC control plane into the managed library and `PXEServiceCoordinator`. Construction remains inert: listeners start only after an authenticated explicit start request. The daemon journals bounded service events, persists and rehydrates observed client sessions, and projects real HTTP/TFTP transfer telemetry with explicit unavailable, stale, and discontinuity states. The daemon's explicit `--preflight` mode validates an engineering configuration without starting listeners.

The retained 2026-08-22/23 Q1 and 2026-08-29 Q2 transactions now prove exact
bridged-QEMU routes in addition to the local composition gates. They do not
prove physical-client, Secure Boot, or broad media/driver compatibility. See
the current [supported-image matrix](SUPPORTED_IMAGE_MATRIX_2026-08-29.md).

## Boot flow

The target production flow is:

1. A client broadcasts DHCP discovery with its PXE architecture.
2. The existing router supplies the address lease.
3. PXEase proxyDHCP supplies only the bootstrap server and filename.
4. Firmware downloads an architecture-appropriate bootstrap over TFTP.
5. The first iPXE request is detected and chained to `http://<numeric-mac-ip>:8080/boot/menu.ipxe`; option 175 prevents a chainload loop.
6. A selected image script requests its kernel/initrd or Windows WIM assets over HTTP.
7. For signed Linux qualification, iPXE loads the exact kernel and initrd, installs the exact distribution shim through its `shim` command, then boots. This path is rendered only from audited payload records and remains Action Required until firmware and entrypoint evidence pass Q2-SB.
8. For the exact LTSC qualification candidate, wimboot loads WinPE, the deterministic bootstrap files, and a hash-bound local media-layout ISO. The Rust bootstrap maps and verifies the session-scoped protected SMB source, compares mapped and UNC identities, attaches the local ISO read-only through Windows VirtDisk, detaches the temporary drive-letter mapping, and launches local Setup with `install.wim` on the authenticated deviceless UNC source. Durable client-menu admission still requires an exact helper-owned Q2 record after terminal gate adjudication.

## Supported bootstrap modes

- x86 legacy BIOS through `undionly.kpxe`
- x86-64 UEFI through `snponly.efi` with `ipxe.efi` as a hardware fallback
- x86-64 UEFI Secure Boot staging through the exact official iPXE 2.0.0 signed shim bundle; runtime activation is disabled pending a firmware-compatible first stage and retained Q2-SB evidence

ARM64 clients, firmware Wi-Fi PXE, routed/VLAN PXE, and full-DHCP mode are intentionally outside v1.

## Import and storage model

An import is copied into an application-managed root while its SHA-256 is calculated. On macOS 27, disk-image inspection attaches the exact managed ISO with `diskutil image attach --readOnly --noMount --plist`, proves its canonical image association and read-only virtual whole-device identity, then mounts an explicitly selected ISO9660 or UDF view beneath an owner-only staging root. An advertised UDF whole device is tried as UDF first so a mountable but incomplete ISO9660 compatibility view cannot pre-empt the qualified Windows layout. Every accepted mount is verified with `statfs` for its exact source, mount point, filesystem, and hardened flags before classification; cleanup unmounts the exact private mount point before ejecting the associated whole device and checking disappearance. The service then classifies media, matches a bundled recipe, and persists catalog metadata in SQLite. Catalog schema 16 preserves exact Windows qualification metadata, image locations, source-observation identity, and intent-bound reconciliation receipts across restart. Schema-12 receipt payloads remain readable migration fixtures where explicitly supported; they do not make the current catalog schema 12. Receipt replay is independent of mutable source rows and retains the exact committed response. Asset resolution rejects absolute paths, traversal, embedded NULs, and symlinks escaping the content root.

Folder scanning creates observations, not trusted images. For an explicit
identity check, the app sends a read-only descriptor plus a per-file bookmark;
the helper independently resolves the persisted folder bookmark, traverses the
stored relative path component by component without following links, and proves
that both bookmarks and the descriptor identify the same regular file. It
hashes the exact bytes outside the mutation lane, then commits only if the source
revision and full observation fingerprint still match. Exact content already in
the canonical catalog gains or reuses a referenced location.

The default verify-only intent leaves unmatched content as non-canonical
`verifiedUnmatched` evidence. A separate explicit **Add to Library as Reference**
intent is admitted only when the request repeats that exact prior fingerprint,
digest, and byte count and the helper revalidates the same bookmarks, descriptor,
metadata, and bytes. If another command has since created the same canonical
digest, the transaction attaches to that identity instead of creating a duplicate.
Otherwise it creates one canonical image whose only location is the user-owned
reference. That referenced-only record has no managed ISO filename, recipe,
profile, extracted assets, or integrity/readiness claims; it is classified as
unknown, remains `Action Required`, and is not included in boot publication.
Schema-12 receipts bind both the command intent and the admission evidence, while
migrated schema-11 receipts remain verify-only.

An attached referenced-primary image can then be explicitly **Prepared for
PXE**. The app reopens the exact current source observation and sends only its
read-only descriptor plus pathless identity evidence over the dedicated
method introduced in protocol v16 and retained in the current v19 contract.
The helper rebinds the descriptor to the persisted source
folder, relative path, selected-file bookmark, observation fingerprint,
canonical digest, byte count, source revision, catalog revision, and referenced
location. It copies and hashes the bytes into journaled managed staging, mounts
only the managed copy read-only, classifies the image, extracts bounded recipe
assets, and evaluates readiness. A single relational transaction then preserves
the referenced location as secondary, installs an exact managed primary,
persists the prepared metadata and optional initial manual profile, and advances
the catalog revision once. The user-owned source is never a cleanup target.

Preparation has its own durable operation kind and command-bound request/result
receipt. Startup recovery treats the pre-existing canonical row as no evidence
of success: commit visibility requires the exact managed location identifier,
filename, digest, byte count, retained referenced location, and minimum catalog
revision. Pre-commit cancellation or failure rolls back metadata and attempts
to remove only exact managed staging; cleanup failure remains durably pending
for startup retry. Post-commit publication remains retryable while the previous
immutable Active generation stays authoritative.

The source reconciliation path also projects missing, offline,
permission-blocked, changed, and restored state onto any linked referenced
location. Changed metadata invalidates the observation identity until the user
explicitly verifies it again.

Each image is designed to hold an immutable identifier, a managed or referenced
primary source, metadata, extracted boot assets, and a generated iPXE script.
Referenced-only admission is catalog visibility, not boot preparation: every
publisher/readiness/runtime path still requires a managed ISO. The explicit
preparation workflow can create that authority, but only an image whose managed
copy, recipe assets, integrity evidence, readiness result, enabled profile, and
publication all validate may appear in the PXE menu. Unsupported or
partially-prepared media remains visible and excluded. The current classifier
and recipes are an implementation foundation; release support for each named
distribution version is gated on actually reaching its installer/live
environment.

Client qualification is a separate product policy from local media readiness.
The current policy blocks Ubuntu or Windows before session preparation,
capacity planning, and immutable generation construction unless the helper-owned
authority contains exact admitted Q0/Q1 or Q0/Q2 records for every requested
dimension. Qualification capture can exercise one exact image/profile without
turning that capture into durable production authority.
If a configured default is blocked, the first eligible profile becomes the next
preferred default; a blocked-only desired menu publishes an empty immutable
generation so routes from the previous generation are revoked. The Studio
projection checks the image family directly, so an erroneously Ready cached
snapshot cannot preview an unqualified route. Protocol v21 prevents a new app
from negotiating with an older helper that lacks the current evidence and
protected-SMB contracts.

## Lifecycle

The coordinator issues one owner/PID-bound lease and expects a heartbeat every 10 seconds. An expired lease moves the service through graceful shutdown, terminating dnsmasq and HTTP children and reconciling temporary SMB shares. Start and stop transitions are serialized and commands carry stable IDs in the XPC envelope.

The app's dashboard can close while the menu-bar extra remains alive. Application termination authoritatively stops the helper even when the last cached snapshot said Offline, and helper removal/repair uses a bounded daemon-side maintenance reservation so new privileged mutations cannot race ServiceManagement. Manual Sparkle update checks are admitted only from authoritative idle state, and the maintenance gate remains held through installation. Crash, forced-quit, update, reboot, sleep/wake, and IP-change behavior remain part of the physical acceptance gate.

## Distribution layout

`Scripts/build-app.sh` generates the Xcode project and targets a universal `arm64`/`x86_64` app by default. The 2026-08-09 Xcode 27 beta checkpoint is validated only with `ARCHS=arm64`, because that toolchain selects arm64-only Swift compatibility libraries for this project; the checkpoint does not claim a universal Release archive. Xcode compiles the app icon, embeds Sparkle and resources, and runs the helper-copy phase. For Developer ID builds the script then re-signs the copied daemon with its entitlements, signs the HTTP child and dnsmasq, seals the outer app, and verifies the exact app identifier, team, designated requirement, architecture, and Gatekeeper disposition. The installer and appcast pipelines independently revalidate the exact signed/stapled release payload before packaging or using the Sparkle private key. iPXE and wimboot are non-Mach-O boot payloads; their authenticity is enforced by pinned SHA-256 values and the signed outer bundle seal.

The immediate R0 target is Terry's personal installation, not an App Store or public notarized release. `Scripts/build-local-helper-installer.sh` now produces a locally reproducible arm64 ad-hoc app/helper set, an exact per-build pairing manifest, and an unsigned package whose installation is checked for root ownership. Its private package path carries a separately validated legacy LaunchDaemon plist and bootstraps that exact job during administrator-approved installation; the app reports that lifecycle as installer-managed and does not offer SMAppService repair/remove actions for it. Live installation, replacement, rollback, rejection, uninstall, and protocol negotiation remain acceptance work; the package preflight alone is not live helper-capable evidence. Developer ID, notarization, stapling, and public Gatekeeper acceptance remain an optional later distribution lane and are not prerequisites for the personal R0 gate.

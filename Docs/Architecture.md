# Architecture

This describes the current source composition. The
[September 30 completion runbook](validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md)
and [native validation record](validation/UI_MODERNIZATION_2026-09-30.md)
separate current source and candidate checks from retained Build 116 evidence.

## Process and trust boundaries

IPXease separates the signed user interface from privileged and network-facing work:

1. `PXEStudioApp` is the SwiftUI application and menu-bar controller. Current app entitlements explicitly disable the App Sandbox; descriptor and bookmark checks still govern source access. Its `InProcessStudioService` hosts `DaemonServiceRuntime` as the operator, owns the catalog/profile/publication control plane, and supervises the user-level HTTP child.
2. `PXEStudioDaemon` is installed as a root launch daemon through `SMAppService` after explicit administrator approval in the signed/notarized lane, or through the exact root-owned legacy `/Library/LaunchDaemons` package contract in the private local lane.
3. The daemon validates XPC clients before accepting a bounded, versioned request envelope: signed builds require the Developer ID team and `dev.pxestudio.app` bundle identifier, while the private ad-hoc lane requires the exact root-owned schema-v2 application/helper CDHashes for both universal architectures. The current contract is protocol v23, which adds the authenticated local Test Boot bridge and durable pre-exec gate. The helper admits the restricted `RunnerSurface`, not the general catalog/control-plane handler.
4. The helper starts pinned dnsmasq for proxyDHCP, then dnsmasq drops to the authenticated operator's account. This configuration gives dnsmasq no TFTP file authority. A separate helper-owned mini-TFTP listener verifies and serves only its sealed bootstrap manifest on UDP 69. DNS and full DHCP are outside the supported configuration.
5. The app-hosted runtime supervises `PXEHTTPServer` as a user-level child. It streams admitted managed assets with `GET`, `HEAD`, ranges, connection limits, and cancellation. Protected Windows SMB admission, verification completion and revocation cross the authenticated helper boundary.
6. Ubuntu and Windows local readiness remain distinct from client qualification. Exact Q1 Linux and Pass 07/Q2 Windows protected-SMB attended/unattended evidence is retained. Durable publication still fails closed unless the runtime's qualification authority contains exact admitted records for the image, firmware, generation, topology, and gate. The current source declares SQLite schema 28. The last recorded installed Build 123 used schema 26. The catalog document schema and historical receipt payload versions are separate numbers.

HTTP publication resolves admitted material beneath the managed library; TFTP
serves the separately sealed bootstrap payload. Catalog mutation and publication
are serialized by the app-hosted runtime and managed library. The ordinary data
root is `~/Library/Application Support/PXEase`, owned by the operator. The helper
does not become a general catalog writer or accept arbitrary paths from the app.

## Current composition status

`StudioServiceEnvironment.makeDefault()` selects `InProcessStudioService` for
every ordinary app launch, including Debug. That adapter calls the hosted
runtime through `executeInProcess` with the real app PID/UID and uses
`ProductionStudioService(snapshotEnrichmentMode: .runnerSurface)` for the
authenticated helper. Legacy
demo and service-mode environment variables cannot reactivate the retired
privileged control-plane composition. Constructing these adapters does not
install the helper or start network listeners; test fixtures remain in tests.

The daemon's no-argument and `--runner-only` modes expose the same restricted
XPC runner. Startup attempts protected-SMB and proxyDHCP orphan recovery before
validating resources and opening admission. A retained `DaemonServiceRuntime`
is used only by the dedicated legacy-root migration method; generic lifecycle,
catalog and descriptor-import requests are not routed through it. The app-hosted
runtime maintains bounded events, observed client sessions and publication;
runner observations supply authoritative proxyDHCP/TFTP component state without
inventing aggregate client telemetry. Unavailable, stale and discontinuous data
remain distinct. `--preflight` validates an engineering dnsmasq configuration
without starting network listeners.

Explicit Start prepares the local runtime/HTTP lane, starts authenticated
proxyDHCP and installs the sealed mini-TFTP payload. Composite failure rolls back
both local and runner lanes. Stop attempts both and requires exact runner
Offline observations with no process or bound endpoint residue. The general
client-only QEMU Test Boot launcher is unavailable; explicit qualification
capture remains a separate workflow.

The retained 2026-08-22/23 Q1 and 2026-08-29 Q2 transactions now prove exact
bridged-QEMU routes in addition to the local composition gates. They do not
prove physical-client, Secure Boot, or broad media/driver compatibility. See
the current [supported-image matrix](SUPPORTED_IMAGE_MATRIX_2026-08-29.md).

## Boot flow

The production boot flow is:

1. A client broadcasts DHCP discovery with its PXE architecture.
2. The existing router supplies the address lease.
3. IPXease proxyDHCP supplies only the bootstrap server and filename.
4. Firmware downloads an architecture-appropriate bootstrap over TFTP.
5. The first iPXE request is detected and chained to `http://<numeric-mac-ip>:8080/boot/menu.ipxe`; option 175 prevents a chainload loop.
6. A selected image script requests its kernel/initrd or Windows WIM assets over HTTP.
7. For signed Linux qualification, iPXE loads the exact kernel and initrd, installs the exact distribution shim through its `shim` command, then boots. This path is rendered only from audited payload records and remains Action Required until firmware and entrypoint evidence pass Q2-SB.
8. For the exact LTSC qualification candidate, wimboot loads WinPE, the deterministic bootstrap files, and a hash-bound local media-layout ISO. The Rust bootstrap maps and verifies the session-scoped protected SMB source, compares mapped and UNC identities, attaches the local ISO read-only through Windows VirtDisk, detaches the temporary drive-letter mapping, and launches local Setup with `install.wim` on the authenticated deviceless UNC source. Durable client-menu admission still requires an exact admitted Q2 record after terminal gate adjudication.

## Supported bootstrap modes

- x86 legacy BIOS through `undionly.kpxe`
- x86-64 UEFI through `snponly-unsigned.efi`, with `ipxe-unsigned.efi` staged as a hardware fallback
- x86-64 UEFI Secure Boot staging through the exact official iPXE 2.0.0 signed shim bundle; runtime activation is disabled pending a firmware-compatible first stage and retained Q2-SB evidence

ARM64 clients, firmware Wi-Fi PXE, routed/VLAN PXE, and full-DHCP mode are intentionally outside v1.

## Import and storage model

An import is copied into an application-managed root while its SHA-256 is calculated. On macOS 27, disk-image inspection attaches the exact managed ISO with `diskutil image attach --readOnly --noMount --plist`, proves its canonical image association and read-only virtual whole-device identity, then mounts an explicitly selected ISO9660 or UDF view beneath an owner-only staging root. An advertised UDF whole device is tried as UDF first so a mountable but incomplete ISO9660 compatibility view cannot pre-empt the qualified Windows layout. Every accepted mount is verified with `statfs` for its exact source, mount point, filesystem, and hardened flags before classification; cleanup unmounts the exact private mount point before ejecting the associated whole device and checking disappearance. The app-hosted service then classifies media, matches a bundled recipe, and persists catalog metadata in SQLite. SQLite schema 28 retains Windows qualification metadata, image locations, source-observation identity, reconciliation generations and command-bound receipts, including safe metadata refresh of prepared Windows media. Earlier schema numbers describe migration history, not the current source reader. Receipt replay is independent of mutable source rows and retains the exact committed response. Asset resolution rejects absolute paths, traversal, embedded NULs, and symlinks escaping the content root.

Folder scanning creates observations, not trusted images. For an explicit
identity check, the app passes a read-only descriptor plus a per-file bookmark
to the hosted runtime's dedicated method. The verifier independently resolves
the persisted folder bookmark, traverses the
stored relative path component by component without following links, and proves
that both bookmarks and the descriptor identify the same regular file. It
hashes the exact bytes outside the mutation lane, then commits only if the source
revision and full observation fingerprint still match. Exact content already in
the canonical catalog gains or reuses a referenced location.

The default verify-only intent leaves unmatched content as non-canonical
`verifiedUnmatched` evidence. For fully hashed admission, the separate explicit
**Add to Library as Reference** intent requires the request to repeat that exact
prior fingerprint, digest and byte count. The runtime revalidates the same bookmarks, descriptor,
metadata, and bytes. If another command has since created the same canonical
digest, the transaction attaches to that identity instead of creating a duplicate.
Otherwise it creates one canonical image whose only location is the user-owned
reference. That referenced-only record has no managed ISO filename, recipe,
profile, extracted assets, or integrity/readiness claims; it is classified as
unknown, remains `Action Required`, and is not included in boot publication.
Schema-12 receipts bind both the command intent and the admission evidence, while
migrated schema-11 receipts remain verify-only.

The explicit metadata-first reference path is a separate admission option. It
validates the descriptor seal, bookmarks, fingerprint and byte count without
claiming a content digest, and creates pending-verification evidence. Full
verification upgrades that identity; metadata admission alone grants no managed
ISO, preparation or publication authority.

An attached referenced-primary image can then be explicitly **Prepared for
PXE**. The app reopens the exact current source observation and sends only its
read-only descriptor plus pathless identity evidence through the dedicated
hosted-runtime method. The current v23 contract also requires a validated
`LibrarySourceLease` binding descriptor mutation/publication authority.
The runtime rebinds the descriptor to the persisted source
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
capacity planning, and immutable generation construction unless the runtime-owned
authority contains exact admitted Q0/Q1 or Q0/Q2 records for every requested
dimension. Qualification capture can exercise one exact image/profile without
turning that capture into durable production authority.
If a configured default is blocked, the first eligible profile becomes the next
preferred default; a blocked-only desired menu publishes an empty immutable
generation so routes from the previous generation are revoked. The Studio
projection distinguishes saved configuration intent from publishable routes;
enabled/default metadata does not grant client-menu authority. Protocol v23 prevents a new app
from negotiating with an older helper that lacks the current evidence and
protected-SMB contracts.

## Lifecycle

The local runtime and privileged runner have separate lifecycle authority.
The app's normal observation cadence is ten seconds; runner heartbeat renews its
owner/connection-bound 30-second lease, while the local coordinator uses its own
lease. Runner request admission reaps expired leases, and loss of the owning XPC
connection triggers privileged proxyDHCP/TFTP and SMB cleanup. Explicit composite
Stop shuts down the local HTTP/publication lane and runner lane. Start and Stop
transitions are serialized and commands retain stable IDs in versioned envelopes.

The app's dashboard can close while the menu-bar extra remains alive.
Application termination attempts authoritative composite cleanup even when the
last cached snapshot said Offline. Helper removal/repair and manual Sparkle
updates retain their idle/maintenance prerequisites; the installer-managed
private helper does not expose SMAppService repair/remove actions. Crash,
forced-quit, update, reboot, sleep/wake and IP-change behavior still require
candidate-specific acceptance evidence.

## Distribution layout

`Scripts/build-app.sh` generates the Xcode project and targets a universal `arm64`/`x86_64` app by default. The 2026-08-09 Xcode 27 beta checkpoint is validated only with `ARCHS=arm64`, because that toolchain selects arm64-only Swift compatibility libraries for this project; the checkpoint does not claim a universal Release archive. Xcode compiles the app icon, embeds Sparkle and resources, and runs the helper-copy phase. For Developer ID builds the script then re-signs the copied daemon with its entitlements, signs the HTTP child and dnsmasq, seals the outer app, and verifies the exact app identifier, team, designated requirement, architecture, and Gatekeeper disposition. The installer and appcast pipelines independently revalidate the exact signed/stapled release payload before packaging or using the Sparkle private key. iPXE and wimboot are non-Mach-O boot payloads; their authenticity is enforced by pinned SHA-256 values and the signed outer bundle seal.

The immediate R0 target is Terry's personal installation, not an App Store or public notarized release. `Scripts/build-local-helper-installer.sh` produces a locally reproducible universal `arm64 x86_64` ad-hoc app/helper set, an exact per-build schema-v2 pairing manifest, and an unsigned package whose installation is checked for root ownership. Its private package path carries a separately validated legacy LaunchDaemon plist and bootstraps that exact job during administrator-approved installation; the app reports that lifecycle as installer-managed and does not offer SMAppService repair/remove actions for it. Build 116's retained installed results remain historical qualification evidence. Build 123's installed replacement, state preservation and bounded Windows preparation/menu results are recorded in the current runbook. The October 10 software changes require a new candidate and installed verification; package preflight alone is not live helper-capable evidence. Developer ID, notarization, stapling, and public Gatekeeper acceptance remain an optional later distribution lane and are not prerequisites for the personal R0 gate.

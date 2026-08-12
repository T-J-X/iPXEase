# PXEase R0 ExecutionScopeRecord

**Record:** `R0-ESR-2026-08-11-v3`
**Supersedes:** `R0-ESR-2026-08-11-v2`
**Current status:** superseded by `R0-ESR-2026-08-12-v4`; retained unchanged as historical authority/evidence.
**Plan:** `PXEASE-CAP-2026-08-11`
**Frozen:** 2026-08-11 (UTC timestamp recorded in the execution ledger)
**Repository:** `/Users/terry/Documents/PXE`
**Initial observed commit:** `d3d2439a43d95b9f85643fead6d2cad982464eb0`
**Initial observed branch:** `master` (integration branch is created after this record)
**Evidence root:** `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/`
**Release train:** R0 only. X0 is not selected by this invocation.

This is the frozen default scope approved by the one-line R0 Goal Mode prompt. It
does not waive a gate and does not convert missing evidence into `PASS`. A later
scope change requires a dated owner decision appended to this record and a new
record version; the implementation agent may not silently classify a difficult
gate as `OUT`.

## Dated owner decision amendment — 2026-08-11

Terry selected the personal/local arm64 R0 lane and explicitly deferred
Developer ID signing, notarization, public distribution, and public update
publication until after the local program is finished. This creates no public
claim and does not waive the private/local helper lifecycle, archive, cleanup,
or Gatekeeper-behavior evidence. For this R0 record version, S36/public
distribution is `OUT_OF_SCOPE` under the owner decision; it is a later
post-R0 lane. All other R0 MUST rows remain unchanged.

## Owner-approved scope amendment — 2026-08-11T21:41:34Z

The owner removed ASUS-specific acceptance, RST/VMD behavior, exact ASUS
hardware, and ASUS-specific driver-material dependencies from R0. This v3
record replaces those requirements with vendor-neutral IPv4 PXE/network-boot
qualification. Historical ASUS evidence and ledger rows remain historical and
optional; they cannot satisfy a current R0 gate.

The required network/data-plane proof remains DHCP/ProxyDHCP on 67/68/4011,
TFTP on 69, configured HTTP boot resources on 8080, interface binding,
no-listener-before-Start, correct client admission/resource selection, Linux
and Windows boot paths retained by R0, and cleanup. QEMU/VM evidence is valid;
any useful physical increment may use a representative supported x86_64 client.
BIOS/UEFI is capability-based, and a UEFI-only client is not failed for
lacking legacy BIOS.

## Owner functional amendment — 2026-08-11T21:45:02Z

The following functional rules are authoritative for the remaining R0 work.

### Reference-in-place source semantics

- User-selected folders are reference-in-place sources. PXEase must not
  import, duplicate, recursively copy, or take ownership of the original tree.
- With explicit user authorization, PXEase stores only the minimum durable
  reference/identity/metadata needed to reopen it, such as a security-scoped
  bookmark and versioned `SourceDescriptor`/`SourceLease`. The source remains
  user-owned and read-only to PXEase.
- Generated iPXE scripts, manifests, unattend files, indexes, hashes, bounded
  caches, and staging are PXEase-managed derived artifacts, disposable and
  rebuildable, and never written into the source folder. UI must distinguish
  “source referenced” from “derived cache created.”
- Moved, missing, permission-revoked, or changed sources fail closed with an
  actionable status. Release/Eject, Ask Every Time, refresh/revalidate, and
  derived-cache prune controls are required.
- The GUI-to-root-helper boundary remains capability-based: no arbitrary path
  strings or symlink following. Descriptor identity, file type/resource
  identity, and digest are revalidated at use time.

### Typed boot/customization profiles and Rufus parity

- Boot/install customization is a typed, versioned, reviewable
  `BootInstallCustomizationProfile` layered over a referenced source and
  producing only derived/session artifacts; it is never an arbitrary root
  shell command.
- The Windows 10/11 helper may opt into local-account setup and supported
  installer-compatibility options (including version-bound TPM/Secure
  Boot/RAM/CPU requirement bypasses). It must use documented/verified Setup,
  unattend, and offline-registry mechanisms, never patch Microsoft binaries,
  and must record exactly what changed.
- After the baseline UI campaign, research the current official Rufus
  “Windows User Experience” behavior from
  `https://github.com/pbatard/rufus` and
  `https://github.com/pbatard/rufus/wiki/FAQ`, then retain a parity matrix for
  local-account creation, Microsoft-account requirement handling,
  hardware-requirement checks, regional options, privacy/OOBE choices,
  automatic device encryption, and current CA-2023/Secure-Boot-media
  considerations. Bind every row to exact Windows image version/edition/
  architecture and mark unsupported rows fail closed. Rufus parity excludes
  unrelated USB formatting or destructive-disk features.
- Credentials and secrets never enter Git, ordinary logs, command lines,
  public evidence, or unrestricted packet captures. Every bypass is explicit
  opt-in, previewed before Start, security consequences are visible, a
  no-customization path remains, and guest/session answer files are cleaned.

### UI sequencing and dependency order

Functional and accessibility correctness belongs with the feature slice. Pure
visual refinement is deferred to the later UI audit/refinement slice after
behavior stabilizes; do not mix visual churn into SourceLease or Windows
profile contracts. Use the installed Xcode skills during that later refinement
and device-interaction proof.

The authoritative order is: finish skill/supply-chain and baseline evidence;
run the 14-method UI baseline; amend contracts/ADRs/negative tests; implement
and qualify reference-in-place `SourceLease`; implement and qualify typed
boot/customization profiles; implement and qualify the Windows helper and
Rufus-WUE parity matrix; run client/network qualification; perform later UI
accessibility/visual refinement; run complete regression/package/install/
fresh-clone/final matrix; freeze the candidate; then start the uninterrupted
24-hour soak and finish the claims/cleanup audit. Safe parallel work is
allowed only within the current stage.

Every progress checkpoint must state what completed, what is running, what is
open/next, whether a Human Gate or blocker exists, and the latest evidence
path/result. A compilation, zero-test result, interrupted XCResult, or
documentation-only change never closes a gate.

## Classification rules

- `MUST` is required to close R0.
- `CONDITIONAL(predicate)` is frozen now and resolves later to `MUST` or
  `OUT_OF_SCOPE` only with the predicate result and accepted evidence.
- `OUT(reference)` is deliberately excluded by this invocation. It is never
  executed or counted as `PASS`.
- Executed rows terminate only as `PASS`, `FAIL`, or `INCONCLUSIVE`.
- A false conditional and a planned exclusion close as `OUT_OF_SCOPE`, never as
  `PASS`. No entire slice A–T may be silently de-scoped.

## Frozen R0 surface

| Surface | Classification | Frozen scope / closure rule |
|---|---|---|
| Slice exits A–T | `MUST` | Every slice exit in the canonical plan is required; a conditional smoke changes only its named capability. |
| X0 / Slice U | `OUT(R0 release-train boundary)` | Separate post-R0 goal only; no X0 capability may move the R0 stopping condition. |
| Distribution lane | `MUST` personal/local | Arm64 private/local lane is the default R0 release architecture; expected ad-hoc/Gatekeeper behavior is tested honestly. |
| Public Developer ID distribution | `OUT(owner-deferred public lane; local-only R0)` | Developer ID/notarization/public publication are deferred until after the local R0 program; no public claim is permitted in this record. |
| macOS runtime | `MUST` | Exact declared minimum 26.0, requested 26.5, and current host/runtime 27.0 are separate runtime rows. SDK-only compilation is not runtime proof. |
| Architecture | `MUST` arm64 | No universal claim; any universal output requires real Intel build/runtime/lifecycle evidence and a scope decision. |
| Network topology | `MUST` | Wired same-L2 IPv4; the existing router is the sole lease DHCP authority; PXEase is ProxyDHCP/TFTP/HTTP only; no ordinary-LAN exposure. |
| Linux client matrix | `MUST` | Ubuntu 24.04.4 Desktop AMD64, exact hash recorded in each accepted manifest; x86_64 SeaBIOS and x86_64 UEFI manual and unattended rows are separate. |
| Windows client matrix | `MUST` | Windows 11 x86_64 UEFI manual, scoped source/Setup, driver-folder, true DISM injection, and unattended rows; exact licensed media/build/edition/index hash is frozen before each gate. |
| Windows BIOS | `OUT(default R0 has no Windows BIOS support claim)` | S24 is excluded only by this explicit default decision; no Windows BIOS support wording may remain. |
| Physical device | `MUST` for selected non-destructive rows | A representative supported x86_64 client may satisfy the physical IPv4 network-boot/admission rows; exact model/firmware/MAC/topology is captured before Q; no vendor-specific target is required. |
| Physical disk installation | `CONDITIONAL(Terry approves the exact disposable/backed-up physical disk after S31)` | Without approval, S33 closes only as explicit `OUT_OF_SCOPE`/Unsupported; no disk mutation. |
| Secure Boot | `CONDITIONAL(S30 passes and Terry approves the exact firmware change)` | Without both, S34 closes only as explicit `OUT_OF_SCOPE`/Unsupported; no firmware change is automated. |
| Secure Boot OVMF | `CONDITIONAL(a legally distributable exact signed chain and matching firmware trust state can be qualified)` | Prefer a 2023-signed chain; any CA-2011 compatibility path is a separate exact record. A false predicate requires an accepted fail-closed Unsupported decision. |
| Windows servicing worker | `MUST` | True injection requires an authenticated Microsoft-supported x86_64 Windows/WinPE worker for the target WIM architecture/build/edition/index with matching ADK/WinPE/DISM and servicing patch. macOS copying is not injection. |
| Driver source | `MUST` | Exact signed matching folder/Load Driver path and separate true injection; no “all drivers” or `/ForceUnsigned` path. |
| Terminal outcomes | `MUST` | Linux manual: declared live/installer entry outcome in both firmware modes. Linux unattended: completion, reboot, first-boot marker. Windows manual: WinPE, scoped source, Setup entry/selection without disk mutation. Windows unattended: first boot on an explicitly disposable VM disk. |
| Custom recipe | `MUST` | One bounded local `custom-r0` typed recipe over a frozen qualified input, no arbitrary shell/root execution; exact draft/generation digest and real client terminal outcome required. Trust alone never unlocks support. |
| Evidence authority | `MUST` | Exact artifact/generation/topology/toolchain/result binding, durable hashes, revocation, adversarial negatives, helper/domain authority; historical/scaffold evidence cannot unlock. |

## Slice exit classification

| Slice | Classification |
|---|---|
| A — baseline/truth | `MUST` |
| B — toolchain/API/dependency/provider currency | `MUST` |
| C — UI truth/control defects | `MUST` |
| D — visible PXEase brand | `MUST` |
| E — ProductBrandMigration and exact pair compatibility | `MUST` |
| F — SourceLease and OnDemandMediaCache | `MUST` |
| G — folder/import lifecycle | `MUST` |
| H — deterministic metadata/Action Required editor | `MUST` |
| I — qualification evidence authority and S19N | `MUST` |
| J — Q0 and Ubuntu manual Q1 | `MUST` |
| K — Ubuntu unattended | `MUST` |
| L — Windows UEFI Q2/session | `MUST` |
| M — driver folder and true DISM injection | `MUST` |
| N — Windows unattended | `MUST` |
| O — bounded custom recipe/boot | `MUST` |
| P — Secure Boot | `MUST` (S30/S34 conditionals remain named below) |
| Q — representative physical IPv4 client | `MUST` for the selected network-boot increment (S33/S34 conditionals remain named below) |
| R — lifecycle/updater/distribution | `MUST` (private/local lane; S36 is owner-deferred `OUT_OF_SCOPE` in v2) |
| S — UI/AX/localization/performance | `MUST` |
| T — soak/final audit/R0 freeze | `MUST` |

## Canonical smoke classification

| ID | Classification |
|---|---|
| S00 | `MUST` |
| S01 | `MUST` |
| S02 | `MUST` |
| S03 | `MUST` |
| S04 | `MUST` |
| S05 | `MUST` |
| S06 | `MUST` |
| S07 | `MUST` |
| S08P | `MUST` |
| S08A | `MUST` |
| S08B | `MUST` |
| S09 | `MUST` |
| S10 | `MUST` |
| S11 | `MUST` |
| S12 | `MUST` |
| S13 | `MUST` |
| S14A | `MUST` |
| S14B | `MUST` |
| S15 | `MUST` |
| S16 | `MUST` |
| S17 | `MUST` |
| S18 | `MUST` |
| S19 | `MUST` |
| S19N | `MUST` |
| S20 | `MUST` |
| S21 | `MUST` |
| S22 | `MUST` |
| S23 | `MUST` |
| S24 | `OUT(default R0 has no Windows BIOS support claim)` |
| S25 | `MUST` |
| S26 | `MUST` |
| S27 | `MUST` |
| S28 | `MUST` |
| S29 | `MUST` |
| S30 | `CONDITIONAL(a legally distributable exact signed chain and matching firmware trust state can be qualified)` |
| S31 | `MUST` — representative physical IPv4 non-destructive Linux/Windows entry where retained |
| S32 | `MUST` — representative physical IPv4 admission/resource selection; no RST/VMD/vendor-specific storage proof |
| S33 | `CONDITIONAL(Terry approves the exact disposable/backed-up physical disk after the non-destructive gate)` |
| S34 | `CONDITIONAL(S30 passes and Terry approves the exact firmware change)` |
| S35 | `MUST` |
| S36 | `OUT(owner-deferred public lane; local-only R0)` |
| S37 | `MUST` |
| S38 | `MUST` |
| S39 | `MUST` |
| S40 | `MUST` |
| S41 | `MUST` |
| S42 | `MUST` |
| S43 | `MUST` |
| S44 | `MUST` |

The aggregate S08 and S14 labels are not scope rows. Only S08P/S08A/S08B and
S14A/S14B close the respective work. S19N is independently required.

## OS / firmware / automation / distribution matrix

| Row | Classification | Exact scope |
|---|---|---|
| Ubuntu x86_64 BIOS manual | `MUST` | Ubuntu 24.04.4 AMD64; exact media, recipe, generation, toolchain, topology and SeaBIOS evidence. |
| Ubuntu x86_64 UEFI manual | `MUST` | Same exact input family, separate UEFI evidence. |
| Ubuntu x86_64 BIOS unattended | `MUST` | Disposable VM disk; completion/reboot/first boot; secret/session cleanup. |
| Ubuntu x86_64 UEFI unattended | `MUST` | Separate UEFI run and accepted record; BIOS evidence cannot substitute. |
| Windows 11 x86_64 UEFI manual | `MUST` | Exact licensed media/build/edition/index; WinPE/source/Setup terminal outcome. |
| Windows exact signed driver folder/Load Driver | `MUST` | Exact driver closure bound to target hardware profile and Windows path. |
| Windows ADK/DISM injection | `MUST` | Supported x86_64 worker and matching ADK/WinPE/DISM/CVE patch; pristine input and verified new output. |
| Windows unattended UEFI | `MUST` | Version-bound typed bundle, disposable disk, first boot, answer-file/secret cleanup. |
| Windows BIOS | `OUT(default R0 has no Windows BIOS support claim)` | No support claim and no execution counted. |
| Custom recipe/boot | `MUST` | Bounded local recipe, exact assets/digest, real client outcome, rollback; no arbitrary root script. |
| Secure Boot OVMF | `CONDITIONAL` | Exact chain/trust-store predicate above; otherwise fail-closed Unsupported. |
| Representative physical Linux non-destructive entry | `MUST` | Controlled wired topology and exact client capability record; no disk mutation. |
| Representative physical Windows non-destructive Setup entry | `MUST` | Controlled wired topology and exact client capability record; no disk mutation. |
| Vendor-specific storage/RST/VMD behavior | `OUT(owner amendment)` | No ASUS-specific hardware, RST/VMD behavior, or exact vendor driver material is required for R0. |
| Representative physical unattended disk install | `CONDITIONAL` | Only after exact disposable/backed-up disk approval. |
| Representative physical Secure Boot | `CONDITIONAL` | Only after S30 and exact firmware approval. |
| macOS 26.0 / 26.5 / 27 | `MUST` | Installed-product runtime qualification, not SDK substitution. |
| Personal/local distribution | `MUST` | Arm64 ad-hoc/private lane with expected Gatekeeper behavior and full helper lifecycle. |
| Public Developer ID/notarized distribution | `OUT(owner-deferred public lane; local-only R0)` | Deferred until after the local R0 program; no public claim. |

## Allowed fail-closed closure

The following may close without a positive capability only through an evidence
record that says `OUT_OF_SCOPE` or `Unsupported`, names this scope record and the
predicate/approval, and leaves the product visibly fail closed: S24/Windows BIOS;
false S30/Secure Boot OVMF; unapproved S33/physical unattended disk install;
false/unapproved S34/physical Secure Boot; and the owner-deferred S36/public
distribution lane. No other MUST row is allowed to close as OUT without a later
owner decision.
No other MUST row is allowed to close as OUT without a later owner decision.

## Freeze invariant

Every accepted qualification record must repeat this scope record ID and bind the
exact media/edition, firmware, architecture, mode, generation, topology, helper,
toolchain, result, and evidence hashes. A changed input or capability is a new
record and cannot inherit this scope's evidence.

## Owner Windows driver-source amendment — 2026-08-11T22:10:08Z

This owner-approved amendment adds the Windows driver-source contract to the
dependency order after reference-in-place `SourceLease` and before DISM
injection/unattended Windows implementation. The same typed, versioned
`DriverSource`/`DriverPackage` catalog serves attended and unattended Windows
10/11 deployment. A selected folder remains user-owned and read-only; an
optional ZIP is safely inspected and may be extracted only into a bounded,
disposable PXEase-derived/session cache. Original sources and ISO/WIM inputs are
never copied or mutated.

Each package records provider, class, date/version, catalog and complete payload
closure, architecture/decorated OS constraints, exact PnP hardware IDs, source
identity/digest, signature/trust result, license, and provenance. Selection is
by exact compatible hardware ID, architecture, and OS. A profile explicitly
declares attended Setup, unattended Setup, or both. Attended Setup may expose a
clearly named, per-session, read-only SMB2/3 repository with scoped one-time
credentials for Load driver; HTTP-only browse, SMB1, guest access, persistent
credentials, and secrets in answer files, logs, commands, evidence, or PCAPs
are prohibited. A missing WinPE NIC is a boot.wim/bootstrap-driver problem, not
a network-share problem; a missing storage driver may use the share only after
WinPE networking is available. Manual Load driver remains a fail-closed
recovery path for unattended profiles.

Unattended profiles bind exact target hardware inventory to a reviewed set of
signed INF/CAT/payload hashes, preview that selection before Start, and service
only the required packages in the correct WinPE/windowsPE,
offlineServicing/PnP, or first-boot phase. Missing, stale, unavailable,
wrong-HWID, wrong-architecture/OS, unsigned, tampered, or unverifiable inputs
must stop before disk mutation and offer attended recovery. Intel, AMD, and
other vendors use the same schema. The supplied `/Volumes/Ventoy/Drivers/Archive.zip`
is an external non-redistributable fixture only, bound by SHA-256
`a674f5d89bcb16109eeb57e401c4f3f6ea598906672b6253d4c19d340ce2155a`; it does
not prove Authenticode/catalog trust.

The required acceptance and negative-test matrix is
`Docs/validation/WINDOWS_DRIVER_ATTENDED_UNATTENDED_ACCEPTANCE_MATRIX_2026-08-11.md`.
No driver implementation, servicing-worker qualification, Windows client gate,
or acceptance claim is closed by this amendment alone.

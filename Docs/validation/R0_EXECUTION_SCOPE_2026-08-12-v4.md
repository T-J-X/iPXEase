# PXEase R0 ExecutionScopeRecord — v4 authority

**Record:** `R0-ESR-2026-08-12-v4`

**Supersedes:** `R0-ESR-2026-08-11-v3`

**Plan:** `PXEASE-CAP-2026-08-11`

**Owner amendment recorded:** 2026-08-12 UTC

**Repository:** `/Users/terry/Documents/PXE`
**Evidence root:** `/Users/terry/Documents/PXE-Evidence/2026-08-12/`

This is the current authority. The v3 file and its historical evidence remain
unchanged. This v4 exists because the attended/unattended Windows driver-source
amendment was added after v3 and must be bound to a new record version.

## Owner-approved current scope

R0 claims general vendor-neutral IPv4 PXE/network boot. A representative
supported x86_64 client and capability-based BIOS/UEFI path are valid. ASUS,
RST, VMD, and any other vendor-specific hardware or storage-driver behavior are
not R0 requirements. Historical vendor-specific records are informational only
and cannot satisfy a current gate.

The retained data-plane contract is DHCP/ProxyDHCP on 67/68/4011, TFTP on 69,
configured HTTP boot resources on 8080, interface binding,
no-listener-before-Start, correct client admission/resource selection, Linux and
Windows boot paths where selected by R0, and cleanup. A UEFI-only client is not
failed for lacking legacy BIOS capability.

User-selected folders are reference-in-place, read-only sources. PXEase stores
only the minimum bookmark/identity/metadata needed to reopen them. Generated
scripts, manifests, indexes, hashes, bounded caches, staging, driver-share
material, and answer files are disposable PXEase-managed derived/session
artifacts and never write back to the source. Moved, missing, changed,
permission-revoked, symlink-substituted, or stale sources fail closed. Release,
Ask Every Time, refresh/revalidate, and derived-cache prune are explicit
controls. The GUI-to-root-helper boundary receives typed capabilities and
read-only descriptors, not arbitrary path authority.

Boot/install customization is typed, versioned, reviewable, and layered over a
referenced source; arbitrary root shell commands are out of the product model.
Windows 10/11 attended and unattended deployment share one vendor-neutral
DriverSource/DriverPackage catalog. Selection is exact by hardware ID,
architecture, and OS, and binds INF/CAT/payload hashes, trust, provenance, and
license. Attended Load Driver uses a per-session read-only SMB2/3 or equivalent
Setup-browsable repository. Unattended servicing injects only selected signed
packages into derived boot.wim/install artifacts at the correct phase. A
missing NIC is a boot.wim bootstrap case; a storage driver may use the mapped
share only after WinPE networking is available. The external Intel archive
fixture is optional and non-redistributable by path/hash; it is not a mandatory
Intel/VMD/RST outcome and does not prove trust.

The exact driver acceptance contract is
`Docs/validation/WINDOWS_DRIVER_ATTENDED_UNATTENDED_ACCEPTANCE_MATRIX_2026-08-11.md`.

## Dependency order and current stage

1. Skill installation/supply-chain and baseline evidence — complete.
2. 14-method UI baseline — complete as baseline only (9 pass, 5 retained
   failures); S06/S37 remain open and visual refinement is later.
3. Scope/contracts amendments — recorded by this v4 and prior owner amendments.
4. Reference-in-place SourceLease and full applicable qualification — **current**.
5. Typed Boot/Install Customization Profiles.
6. Rufus-WUE parity and vendor-neutral attended/unattended driver catalog and
   qualified Windows worker.
7. Linux/Windows client and network qualification.
8. UI/accessibility/visual refinement.
9. Complete regression, package, install, fresh-clone, and final matrix.
10. Freeze the candidate, then run the uninterrupted 24-hour soak and claims/
    cleanup audit.

No later stage may be used to declare Stage 4 complete. Safe work inside the
current stage may be parallelized, but package/install/fresh-clone/soak cycles
are deferred until the candidate is genuinely frozen.

## Gate-count and stopping rule

The named S00–S44 catalogue contains 49 rows. Two are explicit R0
`OUT_OF_SCOPE` rows (Windows BIOS and public Developer ID distribution), so 47
named rows remain in scope; bounded PASS/subset evidence does not remove their
broader closure work. A fixed time ETA is not evidence and is intentionally not
claimed. R0 remains open until every MUST row, every applicable conditional,
and Section 19.1 has retained authoritative proof.

## Evidence-integrity rules

- Compilation, zero-test output, an interrupted XCResult, screenshots, or
  documentation alone never closes a gate.
- Xcode security-settings collection is currently a subset result only. The
  retained `ENABLE_ENHANCED_SECURITY=NO`,
  `ENABLE_POINTER_AUTHENTICATION=NO`, and
  `ENABLE_SECURITY_COMPILER_WARNINGS=NO` values require target-by-target
  applicability/default-off classification and owner review later; no setting
  mutation is authorized in Stage 4.
- OpenPGP fixture-process cleanup is distinct from fixture-home cleanup. The
  validated homes were moved to the user Trash, not irreversibly deleted, and
  the correction is recorded in the current ledger.
- The current source/test tip is not fresh-clone, package, installed, or final
  soak qualified. S39 is stopped/invalidated until a frozen, hash-bound
  candidate exists.

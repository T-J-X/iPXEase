# PXEase Windows driver attended/unattended acceptance matrix

Status: owner-approved acceptance contract, recorded 2026-08-11; planning only.
No row below is closed by this document. Execution remains after the
reference-in-place SourceLease stage and before Windows DISM/unattended gates.

## Common contract

| Area | Required proof | Failure classification |
|---|---|---|
| SourceLease | Folder is referenced in place under explicit authorization; optional ZIP is bounded, safely inspected, and extracted only to disposable PXEase-derived/session storage; source identity and digest are retained; original source remains unchanged | Moved, missing, revoked, changed, or unauthorized source fails closed |
| Safe parsing | Path traversal, symlink, special-file, malformed INF, case collision, missing payload, decompression-budget/zip-bomb fixtures | Reject before indexing or extraction |
| DriverPackage catalog | Provider, class, date/version, catalog, complete payload closure, exact HWIDs, architecture/decorated OS constraints, source digest, signature/trust, license and provenance | Incomplete or ambiguous package is unavailable |
| Matching | Exact compatible HWID + architecture + OS; Intel, AMD, and another-vendor fixtures use the same schema | Generation-label or marketing-only match is rejected |
| Trust | Authenticode/catalog/publisher and revocation verification on the supported Windows worker; every selected INF/CAT/payload is bound by hash | Unsigned, tampered, revoked, expired, or unverifiable package fails closed except a separately approved lab-only policy |
| Source/WIM immutability | Hash the referenced folder/archive and original ISO/WIM before and after; derived artifacts have provenance, worker/toolchain identity, backup and rollback | Any source/input mutation is a failure |

## Attended Setup

| Scenario | Required evidence | Status |
|---|---|---|
| Load driver over IPv4 | With WinPE networking already initialized, a clearly named PXEase Drivers repository is reachable through read-only SMB2/SMB3 or an equivalent Setup-browsable filesystem; no SMB1 or guest access | MUST; execute on supported x64 Windows Setup |
| Positive storage case | Select one exact compatible storage-controller INF from the mapped repository by hardware ID, architecture, and OS; the previously hidden target disk becomes visible; source remains unchanged | MUST; Intel VMD/RAID/AHCI is an optional fixture/example, not an R0 vendor requirement |
| Wrong package | Wrong HWID, architecture, OS, vendor, unsigned/tampered, or incomplete closure is visibly rejected; no destructive disk action occurs | MUST negative |
| Missing NIC | Prove the share is unavailable when WinPE lacks its NIC driver and route to derived boot.wim/bootstrap-driver workflow; do not claim HTTP/SMB solves it | MUST negative |
| Session controls | Per-session ACL, one-time credential, read-only share, clear Browse/Load Driver fallback card, mapping teardown on success/failure, and no secret in logs/commands/answer files/PCAP | MUST |

## Unattended Setup

| Scenario | Required evidence | Status |
|---|---|---|
| Reviewed selection | Exact target hardware inventory maps to explicit INF/CAT/payload hashes; selection and changes are shown before Start | MUST |
| Phase placement | Only required signed packages are placed in derived boot.wim for WinPE NIC/storage bootstrap, referenced during windowsPE when networking is available, or staged through qualified offlineServicing/PnP/first-boot paths | MUST; no recursive vendor-archive injection |
| Positive compatible storage-controller driver | Disposable target disk is discovered, partitioned/applied, first boot succeeds, and guest verifies provider/version/driver for the exact selected package; Intel, AMD, and other vendors use the same schema | MUST; no vendor-specific RST/VMD hardware outcome is required |
| NIC bootstrap | Without the NIC package network access fails; a derived boot.wim containing only the selected signed package enables PXE/share access; worker, ADK, servicing log, artifact hash and cleanup are retained | MUST |
| No-driver path | A target needing no driver receives no unnecessary package and still completes the qualified path | MUST negative |
| Fail-closed negatives | Wrong HWID/architecture/OS, unsigned/tampered package, stale/missing source, unavailable share, signature failure, or ambiguous selection stops before disk mutation and offers attended recovery | MUST |
| Cleanup | Remove session mappings, answer files, credentials and disposable caches after success/failure; verify no secret leakage | MUST |

## Qualification fixture and authority

The supplied external fixture is `/Volumes/Ventoy/Drivers/Archive.zip`, expected
size 17,116,211 bytes and SHA-256
`a674f5d89bcb16109eeb57e401c4f3f6ea598906672b6253d4c19d340ce2155a`. It is a
non-redistributable user-provided test input only. Its archive integrity and
INF inventory do not establish Authenticode/catalog trust; the supported
Windows worker must perform that verification. No path is hard-coded into the
product, and no Intel-only claim may be inferred from this example.

The Microsoft behavior references are the `drvload`, Windows Setup driver,
offline image servicing, and WinPE network-driver documentation named in the
canonical plan. Any actual acceptance record must bind exact Windows
edition/build/architecture, ADK/WinPE/DISM worker identity and patch level,
target inventory, source and derived artifact hashes, signature result,
servicing log, terminal outcome, and cleanup result.

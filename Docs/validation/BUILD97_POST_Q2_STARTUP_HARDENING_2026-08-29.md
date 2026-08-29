# Build 97 post-Q2 startup hardening — 2026-08-29

**Disposition:** `PASS` for exact source/test/package/install/offline-startup
scope. This is not a new Windows client qualification and does not replace
Build 95's Q2 authority.

## Exact identity

| Dimension | Value |
| --- | --- |
| Source commit | `ea59617430ae392c22ecef9e7f3f249de5b08a5c` |
| Package | `/Users/terry/Documents/PXE/dist/post-q2-startup-hardening-build97/PXEStudio-local-helper-0.1.0-97-20260829T150437Z.pkg` |
| Package SHA-256 | `c5639bffbc3852285bfbeb268286732db4e02d218785b5c1ca974a1cb4ae33c5` |
| Package size | 77,871,710 bytes |
| Receipt | `dev.pxestudio.local-helper.component`, version `97` |
| App CDHash | `085b2be948c30e73cccebf9884e0610231f74294` |
| Helper CDHash | `b842b4dff4437fab1a335c09dba32e553c0f89f5` |
| App architectures | `x86_64 arm64` |
| Helper architectures | `x86_64 arm64` |
| Toolchain | Xcode 27 beta 6 `27A5252f`; Apple Swift 6.4 |

The private package is deliberately unsigned at the package layer. Its app and
embedded code are ad-hoc signed, and the root-owned pairing manifest binds the
exact application/helper identifiers and CDHashes.

## Why Build 97 was needed

Build 96 completed the broad post-Q2 Swift/Xcode/Rust cleanup and installed
successfully. Its first normal offline launch exposed two composition defects:

1. `InProcessStudioService` looked only for the legacy top-level
   `catalog.sqlite3` before attempting migration. A valid current root stores
   that database at `Library/catalog.sqlite3`, so the app attempted an
   unnecessary migration and collided with the initialized `State` databases.
2. `ProductionStudioService` always enriched decoded snapshots with catalog
   metadata and service events. The ordinary app's runner-only helper surface
   correctly rejects those control-plane commands, causing repeated
   `listCatalogMetadata` and `listServiceEvents` `runnerOnly` errors at the
   heartbeat cadence.

The predecessor log retained 149 matching lines. These errors did not invalidate
the already-completed Build 95 Windows lanes, but they were real installed-app
defects and could not be left as the post-Q2 baseline.

## Focused correction

- `ProductionStudioService` now has explicit control-plane and runner-surface
  snapshot-enrichment modes. Runner composition skips unsupported enrichment
  rather than issuing commands that are guaranteed to fail.
- The app recognizes current `Library/catalog.sqlite3`, `State` databases, and
  the migration marker before considering a legacy migration.
- Data-root migration maps the legacy top-level catalog into the current
  `Library` layout, preflights every destination before copying, includes SQLite
  WAL/SHM peers, adopts the destination ownership contract, and rolls back only
  files created by the failed transaction.
- Regression coverage includes initialized-root startup, runner-surface decode,
  current-layout migration, ownership, collision refusal, and no-partial-copy
  behavior.

No protected SMB, WinPE, VirtDisk, one-time-token, package transaction-order, or
Q2 qualification launcher behavior changed in Build 97.

## Source and test evidence

Evidence root:
`/Users/terry/Documents/PXE-Evidence/2026-08-29/build97-swift64-ea59617-20260829T150037Z/`

- Detached no-hardlink source at exact clean commit `ea59617`.
- 30 integration, 228 app, 608 service, and 102 core declarations.
- 968 tests passed; 0 failed; 0 skipped.
- One expected macOS-beta mini-TFTP loopback issue.
- Structured total: 969, result `Passed`.
- `public-summary.json` SHA-256:
  `68f88725ea8693c9e53cb2b5af69d40ee65fb3b24ae18add0860aba210c7b44d`.
- Build/test logs contain no source compiler or deprecation warning. The known
  AppIntents metadata/runtime messages come from unavailable macOS beta system
  services and are not a PXEase source warning.

The 14 focused startup/migration tests also passed before the exact full run.

## Package audit

Evidence root:
`/Users/terry/Documents/PXE-Evidence/2026-08-29/build97-package-ea59617-20260829T150424Z/`

Independent expansion and audit proved:

- source worktree exact and clean;
- package version 97 and app version `0.1.0 (97)`;
- 537 payload entries;
- universal app, helper, HTTP server, PXECore, and PXEServiceKit;
- deep code-sign verification;
- package CDHashes exactly match the root-owned pairing manifest;
- installer scripts exactly match their repository sources;
- protected metadata modes are root:wheel `0444` for the pair and `0644` for
  the LaunchDaemon plist;
- 268 `pkgbuild` AppleDouble BOM entries are metadata-only diagnostics, with
  zero literal `._*` files in the expanded payload or published output.

`package-audit-v2-result.txt` records `PASS`.

## Installed offline smoke

Evidence root:
`/Users/terry/Documents/PXE-Evidence/2026-08-29/build97-installed-smoke-ea59617-20260829T151242Z/`

The old app was quit normally with the server offline and no QEMU process. The
retained root shell was re-resolved as UID 0 on `/dev/ttys003`; the exact whole
package upgraded successfully and the shell was left open.

Installed audit proved receipt 97, exact app/helper CDHashes, root-owned
metadata, universal binaries, and valid deep signatures. The app then launched
normally and retained the current library state:

- 2 images;
- 7 boot profiles;
- 11.8 GB managed storage;
- server Offline / preflight not run;
- no QEMU process;
- no TCP 445 listener.

After 15 minutes 48 seconds—covering many heartbeat periods—the combined
current app/runner log contained zero occurrences of `migrateDataRoot`, `listCatalogMetadata`,
`listServiceEvents`, or `runnerOnly`. `smoke-result.txt` records `PASS`. The
window screenshot is SHA-256
`4471e289bf4f74168905a6cb7c9f597fe876727a224b3c35aa1667920ef0d5ca`.

## Authority boundary

Build 95 remains the exact Q2 live authority:

- attended:
  `/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-controlled-diagnostic-smb-build95-20260829T091817Z/`;
- unattended:
  `/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-unattended-smb-build95-20260829T110140Z/`.

Build 97 is the installed post-closeout engineering baseline. Its offline smoke
does not claim a second Windows installation, physical-client result, Secure
Boot result, complete lifecycle matrix, public distribution, or final R0
candidate. Those dimensions remain in Passes 08–16.

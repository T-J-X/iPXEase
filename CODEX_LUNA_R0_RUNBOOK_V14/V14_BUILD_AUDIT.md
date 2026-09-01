# V14 build and installed-candidate audit

Build numbers are labels, not identities. A release claim must bind source,
package, installed bytes, and runtime observations.

## Reconciled historical builds

| Build | Proven role | Package/source identity | Claim boundary |
|---|---|---|---|
| 13 | Pass 05 Ubuntu unattended campaign | Launch source `a5475724bfda9ac990d3c58c9b6383ea164509f2`; exact profile `964DFC34-D43A-4BF3-8347-663F17E2979C` | Historical Q1 zero-touch result only |
| 95 | Immutable Pass 07 Windows protected-SMB campaign | Package SHA-256 `48e33a588797dcd2b7e4dfabc9d52e08570139695f516e5ad919c3bba19b8899` | Historical Q2 attended + unattended PASS only |
| 97 | Post-Q2 startup-hardening engineering baseline | Source `ea59617430ae392c22ecef9e7f3f249de5b08a5c`; package SHA-256 `c5639bffbc3852285bfbeb268286732db4e02d218785b5c1ca974a1cb4ae33c5` | Not live Q2 evidence and not Build 98 |
| 98 | Required fresh Pass 10 candidate | **Not yet established by V14** | No lifecycle, protected-SMB, installed, physical, soak, or release claim until fresh evidence exists |

The authoring checkout can contain newer native work and a separate
`PXEase-Website/` product commit. Neither the current branch label nor a build
number binds those bytes to an accepted native package.

## Required candidate identity record

For each packaged candidate retain, at minimum:

- source commit and source tree, plus an explicit dirty-worktree inventory;
- product version/build and bundle identifiers;
- package path, byte size, SHA-256, component/package manifests, Bom/receipt
  details, and creation time;
- app path, designated requirement, signing authority, Team ID where
  applicable, CDHash, entitlements, embedded frameworks/resources, and
  notarization/stapling outcome;
- helper path, Mach service/launchd identity, designated requirement, signing
  authority, CDHash, version, and app↔helper static-code relationship;
- installed receipt/version, registration state, ownership/modes, and exact
  installed-byte comparison to the package;
- HTTP/runtime payload, mini-TFTP manifest, proxyDHCP/dnsmasq identity,
  protected-SMB components, and every bundled executable/resource hash that
  the candidate authority requires;
- cold-launch PID/process/XPC identity, listener ownership, data-root schema and
  ownership, selected interface/address/port, and Stop/cleanup state;
- signing lane: credentialed public Developer ID + notarization, personal or
  ad-hoc engineering, `NOT_APPLICABLE`, or `BLOCKED`—never a blended label.

## Build 98 creation rules

1. Begin from inventoried source and sufficient disk headroom.
2. Prune only named reproducible caches/temporary build products. Retain exact
   targets and capacity delta. Never broadly delete by glob or unresolved
   variable.
3. Build every candidate component fresh. Do not transplant a helper,
   framework, manifest, runtime resource, or package payload from Build 95/97.
4. Run tests and static/signing checks before creating the package, then inspect
   the package and installed bytes independently.
5. Install through the actual supported lifecycle. Source-tree execution is
   diagnostic evidence, not installed-candidate proof.
6. If a defect changes packaged bytes, Build 98 is immutable as produced.
   Allocate a new build identity and rerun all affected lifecycle and live
   operations in fresh evidence.
7. A package that cannot be notarized because credentials are unavailable may
   still have an engineering disposition, but it cannot claim public
   notarization.

## Installed lifecycle matrix

Pass 10 must give each applicable row a separate result and evidence pointer:

| Area | Required observations |
|---|---|
| First install | package verification, admin gate, receipt, registration, ownership, cold launch |
| Deny/cancel/retry | truthful UI state, no partial serving, bounded recovery |
| Readiness | helper status, authenticated XPC, immediate/settled heartbeat behavior, actionable failure |
| Start/Stop | preflight, authorization, Online convergence, owned listeners/processes, rollback and cleanup |
| Repair/replace/update | exact old/new pairs, migration, no mixed-pair acceptance, no stale child/runtime payload |
| Rollback | exact restored pair and receipts, compatible state/data, no identity ambiguity |
| Reboot | expected helper persistence, app readiness, no serving listeners before Start |
| Uninstall/reinstall | bounded removal, retained user data policy, receipts/services reconciled |
| Tamper | altered manifest/component/helper/package rejected fail closed |
| Protected SMB | temporary share/session ownership, protected UNC, bounded local media-layout ISO, secrets redacted, cleanup |

## Audit dispositions

- `BUILD_CREATED` does not mean `PACKAGE_ACCEPTED`.
- `PACKAGE_ACCEPTED` does not mean `INSTALLED_LIFECYCLE_PASS`.
- `INSTALLED_LIFECYCLE_PASS` does not mean `PROTECTED_SMB_PASS`.
- A historical Build 95 PASS does not transfer to Build 98.
- A later build after a repair requires a new identity and affected reruns.
- Physical, soak, and final-release claims remain Passes 14–16.

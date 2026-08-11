# S19N source-backed security audit

Date (UTC): 2026-08-11  
Reviewed commit: `3104c3d2e0d386b24da28be9c62dd3beb2e15718`  
Audit mode: offline, sequential source review; no independent worker was
available in this host

## Result

No currently reportable critical or high source finding remains in the
reviewed state. The audit is partial by design and does not close S19N: live
malformed/spoofed packet tests, wrong-interface/client tests, resource/rate
tests, Windows SMB protocol hardening, and real client outcomes remain open.

The machine-readable Codex Security contract, SARIF export, and generated
report are retained at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/security-scan-s19n-20260811/`

The contract records no current reportable findings and marks the Windows
session surface `needs_follow_up`; it does not infer a pass from that absence.

## Source-backed review

Reviewed the authority and XPC boundary, HTTP publication router and bounded
transfer handlers, ProxyDHCP/TFTP configuration and supervised process
lifecycle, helper-owned state/publication path validation, and the Windows
SMB session source and tests.

The review confirmed bounded URI/range/request-body/connection handling,
manifest-bound asset routing, owner-gated evidence transactions, durable
fail-closed evidence loading, path and ownership checks, and bounded cleanup
ledgers. The live LAN and client gates remain separate evidence obligations.

## Remediation applied

The prior source path created guest-readable SMB shares and generated an empty
Guest `net use` credential. That unsafe path was removed in `23fd285`:

- `/usr/sbin/sharing` now requests SMB guest access `000`, SMB encryption, and
  read-only mode in
  [`TemporarySMBShareManager.swift`](/Users/terry/Documents/PXE/Sources/PXEServiceKit/TemporarySMBShareManager.swift:43).
- Windows session preparation fails before mounting or creating a share until
  a session-scoped one-time credential and ACL provider exists in
  [`WindowsInstallSessionManager.swift`](/Users/terry/Documents/PXE/Sources/PXEServiceKit/WindowsInstallSessionManager.swift:186).
- The qualification authority now fails closed if its parent directory cannot
  be proven helper-owned and private in
  [`QualificationEvidenceAuthority.swift`](/Users/terry/Documents/PXE/Sources/PXEServiceKit/QualificationEvidenceAuthority.swift:115).

Focused beta-5 tests passed: 13 tests across the exact Windows orchestration,
SMB command-safety, and qualification-authority suites. The Windows test now
proves guest admission fails before mount/share creation; it is not a Q2
qualification result.

## Deferred S19N proof

The remaining Windows Human Gate is named in the canonical plan: licensed
Windows/ADK media and administrator approval for the session share or capture.
Before any Windows claim, implement and prove one-time credentials, scoped
ACLs, SMB1/guest absence, applicable signing/encryption, wrong-client denial,
expiry, and teardown. The current product intentionally exposes no Windows
SMB session capability until then.

# Current-tip beta-5 canonical check

Date (UTC): 2026-08-11

## Command and result

The current branch tip was checked locally with Xcode 27.0 beta 5
(`27A5237l`) and the declared arm64 lane:

```text
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer
ARCHS=arm64 ./Scripts/check.sh
```

Result: `PASS`, exit `0`.

Retained log:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/current-tip-s19n-remediation-check-20260811/check.log`

The run passed the manifest/property-list checks, SwiftPM tests, production
fixture guard, generated Xcode Debug build, and Q2 workflow smoke. The current
Swift test floor is 676 tests: 84 core, 393 service, 178 app, and 21
integration. The Xcode build and Q2 workflow were validated for arm64.

The daemon now loads the helper-owned qualification authority at its
authoritative snapshot boundary; a corrupt persisted authority therefore fails
closed before UI or publication state is projected.

This run also includes the owner-gated XPC qualification-evidence
accept/revoke transaction boundary and its durable restart test. The focused
beta-5 logs are retained at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S19-qualification-xpc-beta5-20260811/`

The same run includes the guest-SMB fail-closed remediation: the Windows
session path no longer mounts or creates a share without a session-scoped
credential and ACL; the SMB manager requests guest disabled and encryption.

This is local reproducibility evidence. It does not close Q0/Q1/Q2 client
outcomes, physical ASUS qualification, Secure Boot, the formal UI matrix,
24-hour soak, or the final Section 19.1 audit.

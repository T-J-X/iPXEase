# PXEase protected-SMB qualification bundle

This directory makes the installed Build 116 application self-contained for
the retained Windows protected-SMB qualification route. It includes:

- the exact Build 95 diagnostic, attended, and unattended reference launchers;
- the retained Build 115 attended and unattended launchers;
- the repaired Build 116 attended and unattended launchers;
- the current product-transaction, preflight, process-ownership, stale-cleanup,
  and runtime-manifest support scripts;
- the three source files hashed by the product-transaction evidence boundary;
- `SOURCE_IDENTITY` and `SHA256SUMS`, generated before the app is sealed.

The normal current route is:

```sh
sudo "/Applications/PXE Studio.app/Contents/Resources/QualificationBundle/Scripts/run-pass10-windows-unattended-smb-build116.sh"
```

The Build 95 files are retained references and still require the historical
Build 95 installed identity if executed directly. Build 115 contains the
restored Build 95 verification-detach behavior in its compiled helper, and
Build 116 carries that same qualification bundle with the transaction
ownership repair. If
macOS stalls both normal Build 95 detach routes, Build 115 revalidates the exact
UUID-shaped, read-only SMB mount, rotates the still-unpublished local proof
credential, waits two seconds, and force-detaches only that now-invalidated
network mount through forced Disk Arbitration in the mount owner's login/audit
session. The native Disk Arbitration service performs the privileged kernel
detach. This narrow fallback handles macOS metadata services retaining a
directory handle after the SMB session dies; it is never used before both
normal Build 95 routes fail. The fresh replacement credential remains only in
memory for the Windows handoff; the local proof credential is never published.
Build 115 and Build 116 launchers do not execute or source a Build 95 launcher.

These are host qualification tools, not application startup scripts. They run
only when an operator explicitly invokes them, require root for the controlled
QEMU/vmnet lane, and retain their evidence outside the app under
`/Users/terry/Documents/PXE-Evidence`.

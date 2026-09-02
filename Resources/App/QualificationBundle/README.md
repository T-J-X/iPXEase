# PXEase protected-SMB qualification bundle

This directory makes the installed Build 115 application self-contained for
the retained Windows protected-SMB qualification route. It includes:

- the exact Build 95 diagnostic, attended, and unattended reference launchers;
- the current Build 115 attended and unattended launchers;
- the current product-transaction, preflight, process-ownership, stale-cleanup,
  and runtime-manifest support scripts;
- the three source files hashed by the product-transaction evidence boundary;
- `SOURCE_IDENTITY` and `SHA256SUMS`, generated before the app is sealed.

The normal current route is:

```sh
sudo "/Applications/PXE Studio.app/Contents/Resources/QualificationBundle/Scripts/run-pass10-windows-unattended-smb-build115.sh"
```

The Build 95 files are retained references and still require the historical
Build 95 installed identity if executed directly. Build 115 contains the
restored Build 95 verification-detach behavior in its compiled helper. It also
retains a bounded, non-forced, owner-session Disk Arbitration eject fallback
for macOS StorageKit stalls after both Build 95 detach routes. Every route is
restricted to the same UUID-shaped verification path and authenticated SMB
source. Build 115's launchers do not execute or source a Build 95 launcher.

These are host qualification tools, not application startup scripts. They run
only when an operator explicitly invokes them, require root for the controlled
QEMU/vmnet lane, and retain their evidence outside the app under
`/Users/terry/Documents/PXE-Evidence`.

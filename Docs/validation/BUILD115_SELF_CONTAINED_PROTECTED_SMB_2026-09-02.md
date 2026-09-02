# PXEase Build 115 self-contained protected SMB qualification

Date: 2026-09-02  
Status: packaged, independently audited, installed, and live-qualified through unattended Windows Setup.  
Signing: the private package is unsigned; the app and helper are ad-hoc signed and not notarized. It is not a stable/public release artifact.

## Canonical package

- Source commit: `35cd1db7033ab162f007e905db9f2d29f87a0f47`
- Source tree: `59fc3aab3773a9ccf0b3fe3180edd4b189b7fd03`
- Package: `dist/pass10-build115-final-owner-app-detach-tmp-staging/PXEStudio-local-helper-0.1.0-115-20260902T044234Z.pkg`
- Package SHA-256: `99b99e41d0ce09ff0c2d1979213d948c9378c79ac7b9e87407ae636cb0d1ac3f`
- Package size: `80,642,616` bytes
- Pair manifest SHA-256: `117753f57e2a76c1adbcc54835b26924210c5fa6ca066d195b7b60f802b0c41d`

The package contains the app, privileged helper, runtime payload, Build 115 qualification scripts, and the exact retained Build 95 SMB scripts. The Build 95 script hashes are:

| Embedded script | SHA-256 |
| --- | --- |
| `run-pass07-windows-diagnostic-smb-build95.sh` | `61307646ced1507e12f7c15e8a2af5b0e181471483a7aa1881838113a3db4b4b` |
| `run-pass07-windows-attended-smb-build95.sh` | `d90fe4144d8eafde38303f96b9e5bf20baaf90f7fb1551b30f15c251c49d6c36` |
| `run-pass07-windows-unattended-smb-build95.sh` | `8d258874154ac3e959018655d763f5fde48f3c0b3debd627b905b3cc15083a47` |

Each embedded file was compared byte-for-byte with the corresponding repository file.

## Verification and installation

- Full clean test suite: release/integration 34 tests, app 301 tests, service 926 tests, core 132 tests, and native XCTest 1 test; all passed.
- Targeted release/staging tests: `LocalHelperPackagingTests` 1/1 and `ReleaseToolingTests` 33/33.
- Shell syntax validation passed.
- Independent audit: PASS. The audit verified package/source/tree identity, fixed payload, BOM (581 entries), ownership/modes, symlinks, universal app/helper identities, installer scripts, runtime/Gemma/fixture/license gates, and the pair manifest.
- Exact package installation through the retained root Terminal shell: PASS at `2026-09-02T04:50:40Z`.
- Post-install verification: PASS. Receipt and app are Build 115, installed files and symlinks match, ownership is root-owned, group/other writes are absent, code-signature checks pass, and launchd registration is visible.

## Protected SMB proof

The helper created a private APFS snapshot containing 1,062 entries and 5,139,192,405 bytes, exposed it through a per-transaction account with a read-only ACL, and required SMB2/3 signing plus session/share encryption. The installed app then:

1. mounted only the exact UUID-shaped verification path;
2. validated the `smbfs`, source, read-only, server-address, share, and principal identities;
3. read and hashed the required Setup/boot/BCD probes;
4. proved writes were rejected with `EROFS`;
5. detached the mount in the logged-in app owner context using the Build 95 Disk Arbitration command; and
6. returned the proof only after the root helper independently confirmed that the mount was gone.

The retained helper log records `signingRequired=true`, `sessionEncryptionRequired=true`, `shareEncryptionRequired=true`, `smb2Or3=true`, `signing=true`, and `encryption=true`. It also records the owner-app detach with `commandStatus=0` and one confirmation attempt.

## Live unattended Windows qualification

Evidence roots:

- First run, preserved consent-timeout evidence: `/Users/terry/Documents/PXE-Evidence/2026-09-02/pass10-windows-unattended-smb-build115-20260902T045148Z`
- Second run, installed-package qualification: `/Users/terry/Documents/PXE-Evidence/2026-09-02/pass10-windows-unattended-smb-build115-20260902T050249Z`

The first run surfaced macOS's one-time Network Volumes consent dialog. After `Allow` was granted, the verification mount detached successfully and cleanup passed; the six-minute startup bound expired because the consent dialog had consumed the window. That log and screenshot were retained separately and were not treated as an implementation failure.

The second run then passed the required sequence: 90-second app stabilization, all 10 preflight checks, server startup in 122 seconds, four-minute Online stabilization, protected-SMB app health, and the pre-QEMU boundary. QEMU booted the `UNATTENDED_SMB` menu, fetched the boot assets, proved mapped-`Z:` and UNC identities matched, detached `Z:`, continued with protected UNC only, and launched Windows Setup unattended. Captures show Windows Setup at 10%, 19%, 24%, 30%, 35%, 42%, and 45%, followed by the expected reboot into the second `Installing` phase. The live SMB connection from guest `192.168.68.126` to Mac `192.168.68.107:445` transferred multiple gigabytes during the observed install.

The QEMU process was left running under the retained root shell at handoff so the long Windows completion path could finish without interruption. The decisive SMB admission, detach, UNC handoff, and unattended Setup gates had already passed.

## Packaging note

On macOS 27, `pkgbuild` rejected a valid app bundle when its captured component was staged beneath `~/Documents`, even though the same component succeeded from `/private/tmp`. The release builder now creates a mode-0700, identity-bound temporary staging directory outside Documents, cleans it only when its device/inode/owner/mode identity still matches, and leaves completed artifacts under the requested output root. Failed package roots remain preserved as diagnostic evidence.

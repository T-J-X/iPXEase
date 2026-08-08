# macOS 27 hybrid ISO mounting — 2026-08-09

## Result

The local disk-image inspection path is `REAL_MEDIA_VALIDATED` on macOS 27 for
the retained Ubuntu 24.04.4 and Windows 11 IoT Enterprise LTSC 2024 images.
This closes a macOS 27 import regression in the local S4/S9 software path. It is
not Q0, Q1, Q2, helper-XPC, VM-entrypoint, physical-client, or release evidence.

Validation host:

```text
macOS: 27.0 (26A5388g)
architecture: arm64
Swift: 6.4 (swiftlang-6.4.0.25.4)
base commit: bed2e69ee1aa9a01a57afd0c1fa041e0110d47b6
corrective manifest/source/test diff SHA-256: 665a94d423a5f40e6eac9f4c5b885853cffd72b9f1a7f61cab205c6370351e18
```

## macOS 27 failure and replacement

The former production command used hdiutil automount. On this host it exits 1
with `attach failed - no mountable file systems` for the exact Ubuntu image.
The default `diskutil image attach` behavior is also unsuitable for hybrid
media because it may mount only an EFI system partition.

The replacement path is deterministic and has no new dependency:

1. Resolve the managed ISO to its canonical regular-file identity and size.
2. Create or reopen an owner-controlled, exact-0700, no-ACL staging root and an
   owner-only empty UUID mount directory.
3. Run fixed `/usr/sbin/diskutil image attach --readOnly --noMount --plist`.
4. Strictly parse one whole `/dev/diskN` plus only its bounded child slices.
5. Require `diskutil info -plist` to report the exact device node, whole disk,
   virtual media, non-writable media/device, and the managed ISO's exact size.
6. Cross-check one canonical hdiutil image association to that whole device.
7. Prefer `/sbin/mount_udf` when the whole device explicitly advertises UDF;
   otherwise try `/sbin/mount_cd9660` before the bounded UDF fallback. Both use
   `rdonly,nobrowse,nodev,noexec,nosuid,noowners,quarantine`.
8. Accept the mount only when `statfs` proves the exact private mount point,
   expected whole/slice source, ISO9660/UDF type, and every required flag.
9. On success, failure, cancellation, or recovery, attempt `/sbin/umount` on the
   exact mount point before eject/detach of the exact associated whole device.
   Clear the durable ledger only after the association and filesystem have
   disappeared.

All external programs are fixed absolute paths invoked with argument arrays.
No shell interpolation, guessed shortest device identifier, recursive mount-root
deletion, or detach of an unassociated device is used.

## Retained Ubuntu pipeline

Source outside Git:

```text
/Users/terry/Documents/ISOS/ubuntu-24.04.4-desktop-amd64.iso
bytes: 6,655,619,072
SHA-256: 3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e
```

Retained report:

```text
/Users/terry/Documents/PXE-Evidence/2026-08-09/
  real-ubuntu-pipeline-20260808T233518Z-retry2/report.json
```

The current worktree mounted the managed copy, classified Ubuntu 24.04.4
x86-64 as Ready for legacy BIOS and UEFI x86-64, extracted `casper/vmlinuz` and
`casper/initrd`, created the default manual profile, and published an immutable,
self-contained generation. The journal finished `complete` with zero pending
operations. Independent source/published hashes matched:

| Asset | SHA-256 |
|---|---|
| source ISO | `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e` |
| `casper/vmlinuz` | `d3f1cc6693d93fcf6663cd1e04d31031f41e8abd0c14b0ca953ef524a62e4489` |
| `casper/initrd` | `b5dd55a35ccb0e43f597531f8c5fc27bf10169bbf675c4ac902980667f493f50` |

The post-run check found no matching hdiutil association, mounted filesystem, or
ISO-mount ledger. `hashes.sha256` retains the independently compared values; the
temporary 13 GB managed/published tree was removed after those values and the
report were retained. This proves the direct local `ManagedLibrary` and
`BootScriptPublisher` path, not app/helper end to end.

## Retained Windows pipeline

Source outside Git:

```text
/Users/terry/Documents/ISOS/en-us_windows_11_iot_enterprise_ltsc_2024_x64_dvd_f6b14814.iso
bytes: 5,144,817,664
SHA-256: 4f59662a96fc1da48c1b415d6c369d08af55ddd64e8f1c84e0166d9e50405d7a
```

`diskutil` reports this exact read-only virtual whole device as UDF. A controlled
diagnostic proved why filesystem ordering is semantic, not cosmetic:

- `mount_cd9660` returns success but exposes only `README.TXT`;
- `mount_udf` exposes the qualified lowercase paths and exact byte counts for
  `boot/bcd`, `boot/boot.sdi`, `sources/boot.wim`, `sources/install.wim`, and
  `setup.exe`.

The production mounter now honors that explicit UDF type before attempting the
ISO9660 compatibility view. The environment-gated retained-media test then
passed: it copied and hashed the ISO, revalidated all five qualified paths,
extracted and integrity-bound the three PXE boot assets, persisted Ready LTSC
metadata, reopened the catalog, and confirmed the ledger was gone. A fresh
Windows session also repeats the five-file layout validation before an SMB share
can be created; an incomplete view is unmounted and never shared.

The diagnostic device was unmounted with `/sbin/umount`, ejected as its proven
whole attachment, and its private mount directory removed. Post-run checks found
no retained ISO association or mount.

## Automated validation

Focused regression coverage includes:

- ISO9660 success and unknown-type fallback to UDF;
- explicit UDF preference when both helpers would return success;
- explicit ISO9660 preference for Linux media;
- exact device/size/virtual/read-only association validation;
- malformed and ambiguous plist/device rejection;
- hardened mount flags and private-root policy;
- cancellation after a mount side effect with `umount` before eject;
- command-throw, parse-failure, detach-failure, and crash-ledger cleanup;
- legacy slice-ledger migration to its unique whole attachment;
- Windows incomplete-layout rejection before SMB creation;
- retained exact Windows import, asset integrity, persistence, and detach.

The final direct Swift 6.4 package run passed:

| Test target | Passed |
|---|---:|
| `PXEStudioIntegrationTests` | 18 |
| `PXEStudioAppTests` | 126 |
| `PXEServiceKitTests` | 347 |
| `PXECoreTests` | 73 |
| **Total** | **564** |

The retained Windows test was run separately with
`PXE_STUDIO_WINDOWS_ISO` pointing to the exact path above and passed in 16.4
seconds. `git diff --check` was clean. The repository's complete
`./Scripts/check.sh` gate then exited zero: manifest checks, SwiftPM tests, the
Xcode project build, the production-content guard, and the Q2 evidence
workflow smoke all passed. The workflow smoke proves only that the Q2 evidence
tracks can be generated and checked; it is not a client-boot result.

The host's Xcode 27 beta 3 `xcrun` remains incompatible with the arm64e host
userland, so the direct package run invoked its Swift 6.4 binary with the macOS
27 SDK and test-framework runtime paths. The complete gate invoked the selected
Xcode build tool by its absolute path. Its requested `arm64 x86_64` build fell
back explicitly to `arm64`; the retained app, daemon, HTTP server, `PXECore`, and
`PXEServiceKit` products are arm64-only. This is a host tool-dispatch limitation,
not a source compilation failure, and no universal-build claim is made here.

## Remaining gates

- No claim here covers the app-to-helper XPC path or an installed privileged
  helper.
- No claim here proves PXE DHCP/TFTP/HTTP traffic, a VM menu, a Linux
  installer/live entrypoint, Windows PE, Setup, a physical ASUS client, or
  Secure Boot.
- Q0/Q1/Q2 remain required with retained network, firmware, entrypoint, and
  cleanup evidence.
- The current personal distribution lane still needs an ad-hoc peer-identity
  contract and administrator-approved installed-helper validation before R0.

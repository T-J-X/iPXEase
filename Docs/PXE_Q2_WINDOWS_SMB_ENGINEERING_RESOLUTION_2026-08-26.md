# PXE Studio — Q2 Protected Windows SMB Engineering Resolution

**Date:** 2026-08-26  
**Status:** Build 74 APFS publication verified locally; first live attended gate failed closed at the authenticated BCD open
**Milestone:** Pass 07 / Q2 Windows Attended & Unattended Protected SMB Qualification  
**Supersedes:** Build 70 junction hypothesis, Build 71 Beta 5 diagnostic build, Build 72 timing candidate, and Build 73 direct-UDF candidate

---

## 1. Outcome

The authenticated SMB transport is working. WinPE successfully obtains its one-time credential and maps the protected share to `Z:`. The Build 70 failure occurs after that boundary because macOS was sharing a staging directory whose ISO-root entries were absolute POSIX symbolic links.

SMB2 exposed those links to Windows as reparse points containing server-local macOS paths such as:

```text
\Users\terry\Library\Application Support\PXEase\Library\WindowsSessions\Mounts\<UUID>\setup.exe
```

Those paths do not exist in the WinPE namespace. Consequently `Z:\setup.exe`, `Z:\boot\bcd`, and `Z:\sources\install.wim` were not usable Setup files even though authentication and drive mapping succeeded.

Build 73 removed the symlink staging layer and directly shared the read-only UDF mount. Its retained live evidence proved that topology traversal, account authentication, SMB3 signing, and encryption all worked, but the first real `boot/bcd` content read through macOS `smbd` stalled. Direct UDF publication is therefore also superseded.

Build 74 materializes the qualified UDF tree into one private root-owned APFS session directory as independent regular files and directories, then shares that APFS tree read-only. The `Z:` mapping and one-time authenticated SMB design are unchanged. The runner launches the app without a stale pre-launch delay and enforces the requested 240-second continuously healthy server gate only after `service-started`.

The first Build 74 live attended transaction proved the full APFS copy, protected share activation, 90-second internal share stabilization, signed/encrypted SMB3 negotiation, and client-visible Setup topology. It then failed closed because the verifier's authenticated `open` of `boot/BCD` returned `EPERM` (`errno=1`). `service-started` was not emitted, the four-minute outer gate did not begin, and QEMU was correctly never launched. This is now the narrow unresolved boundary; Build 74 is not a Q2 pass.

Q2 is not declared passed until the Build 74 attended and unattended live transactions retain their required evidence.

---

## 2. Corrected Architecture

1. **Network boot:** UEFI PXE receives ProxyDHCP, downloads iPXE/WinPE boot assets through TFTP and HTTP, and starts WinPE.
2. **Credential handoff:** `pxease-winpe-bootstrap.exe` redeems an ephemeral token from the local broker without placing the SMB secret in logs, batch files, or process arguments.
3. **Authenticated SMB mapping:** the bootstrap maps `\\<server>\<session-share>` to `Z:` with `WNetAddConnection2W`.
4. **APFS media publication:** the root helper copies the qualified UDF tree into one bounded, private APFS session snapshot containing no links or special files; macOS `smbd` exports that snapshot read-only.
5. **Fail-closed preflight:** before external activation, the helper loopback-mounts the share with the one-time account and proves SMB2/3, signing, encryption, real Setup paths, readable BCD, and write rejection.
6. **Setup launch:** WinPE verifies `Z:\setup.exe` and `Z:\boot\bcd`, then launches Setup directly from `Z:`.

```text
qualified ISO -> read-only UDF mount -> private APFS real-file snapshot
                                                     |
                                          encrypted read-only SMB share
                                                     |
                                          authenticated one-time account
                                                     |
                                           WinPE Z: -> setup.exe
```

There is no `fsutil SymlinkEvaluation`, `mklink /J`, POSIX-link staging, or direct-UDF SMB publication stage in Build 74.

---

## 3. Root Cause and Why Build 70 Could Not Work

### Observed evidence

The 2026-08-26 QEMU capture shows:

- `PXEase authenticated SMB source mapped to Z:`
- `dir Z:\` reports the ISO root as eight `<SYMLINK>` entries
- every target is an absolute path in the macOS host namespace
- Setup reports that the authenticated source is missing required files

This separates the working authentication/mapping boundary from the broken publication topology.

### Server-side defect

`PrivilegedWindowsSMBSessionCoordinator.stageReadOnlyView` created one absolute symbolic link per ISO-root entry and registered that staging directory with `/usr/sbin/sharing`. The links were valid to macOS but were not valid Windows paths when encoded as SMB2 symbolic-link reparse data.

### Build 73 direct-UDF finding

The retained Build 73 attended evidence is:

```text
/Users/terry/Documents/PXE-Evidence/2026-08-26/
  pass07-windows-attended-smb-build73-20260826T201548Z
```

It proves the app launched, the catalog became authoritative, the 90-second app stabilization completed, ten preflight checks passed, and protected SMB preparation began. The helper mounted the exact UDF source, activated the ephemeral role account and encrypted read-only share, authenticated through NetFS, and verified signed/encrypted SMB3 negotiation. It then failed on actual `boot/bcd` data I/O through the SMB loopback mount. `service-started` was never emitted, QEMU was never launched, and `transaction-cleanup-result: PASS` was retained.

This separates a second server representation defect from authentication: macOS can traverse the UDF metadata through `smbd`, but this host/build cannot reliably serve its file contents. Waiting longer cannot change that representation. Build 74 moves only the publication copy to local APFS while preserving the already-working credential and `Z:` boundaries.

### Build 74 live APFS finding

The retained first Build 74 attended evidence is:

```text
/Users/terry/Documents/PXE-Evidence/2026-08-26/
  pass07-windows-attended-smb-build74-20260826T215538Z
```

The helper copied all 1,062 entries / 5,139,192,405 logical bytes to APFS in approximately 3.3 seconds, activated the ephemeral role account and sealed read-only share, and held the share for the required internal 90-second stabilization. The authenticated loopback then verified SMB2/3, signing, encryption, and the ordinary Setup topology. At `2026-08-26 22:58:51` local time, the one-byte BCD verifier logged `authenticated boot/BCD read failed operation=open errno=1`.

This differs from Build 73: APFS publication removed the UDF content-I/O stall and reached the explicit BCD open immediately, but that open was rejected with `EPERM`. The transaction failed before `service-started`; QEMU was absent throughout; cleanup rotated the credential, removed the transaction share/snapshot, restored the pre-existing native SMB state, and recorded `transaction-cleanup-result: PASS`. The next investigation must distinguish verifier open-flag incompatibility on an SMB-mounted filesystem from an ACL or macOS SMB authorization rejection before changing the publication design again.

### Invalid Build 70 workaround

Build 70 attempted to enable all Windows symbolic-link evaluation classes and create a local NTFS junction back to `Z:`. This cannot translate arbitrary absolute macOS targets into an SMB share-relative path. Microsoft also documents that junction targets cannot be mapped network drives. The workaround was therefore removed rather than expanded.

### Authoritative protocol basis

- [MS-SMB2 2.2.2.2.1 — symbolic-link error response](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-smb2/a8da655c-8b0b-415a-b726-16dc33fa5827)
- [MS-SMB2 2.2.2.2.1.1 — symbolic-link reparse data](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-smb2/f15ae37d-a787-4bf2-9940-025a8c9c0022)
- [MS-SMB2 3.3.5.9 — server handling of symbolic links](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-smb2/8c61e928-9242-44ed-96a0-98d1032d0d39)
- [Microsoft — hard links and junctions](https://learn.microsoft.com/en-us/windows/win32/fileio/hard-links-and-junctions)
- [Microsoft — fsutil behavior](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/fsutil-behavior)

---

## 4. Build 74 Implementation

### Private APFS real-file publication

- `PrivilegedWindowsSMBPublicationSnapshot` enumerates and copies the validated ISO mount into the exact root-owned session directory before external share activation.
- The copy is bounded to 65,536 entries, 16 GiB logical bytes, depth 64, and available APFS capacity with a 2 GiB reserve.
- Source entries are opened with `O_NOFOLLOW`, checked by device/inode/type/size before and after reads, and limited to regular files and directories. All links and special files fail closed.
- Destination files use `O_EXCL | O_NOFOLLOW`, are independently written and `fsync`ed, and are sealed `0444`; child directories are sealed `0555`; the private share root remains `0700`.
- `TemporarySMBShareManager` still registers the share as encrypted, guest-disabled, and read-only.
- The one-time account receives one scoped read-directory ACL on the private session root. Build 74 grants no traversal ACL on the user's home, library, managed data root, or UDF mount.
- Session state and the ownership ledger remain outside the shared tree under the root-owned runtime directory. Cleanup removes the exact owned share/account/session snapshot and never mutates the source ISO mount.

### Client-visible topology validation

Before publication, after snapshot creation, and again through the authenticated SMB loopback mount, Build 74 requires these paths to be real, non-empty objects of the expected type rather than symbolic links:

- `setup.exe`
- `boot/`
- `boot/bcd`
- `sources/`
- `sources/install.wim`

The exact LTSC qualification mount snapshots to 1,062 entries and 5,139,192,405 logical bytes. Its `boot/bcd` is readable and `sources/install.wim` is a 4,332,322,774-byte regular file in the APFS result.

### WinPE script

The generated installation script retains the direct existence checks and diagnostic dump but contains neither `SymlinkEvaluation` nor `mklink`.

---

## 5. Xcode 27 Beta 6 Rebaseline

The requested skills package was updated from [mariusfanu/xcode-skills](https://github.com/mariusfanu/xcode-skills) to plugin 1.4.0 at commit `eac75420373906011b1768b4548ec56318fa48e6` (`Update for Xcode 27 beta 6`). The ten shipped Apple skills and their references match the skills exported from the installed Beta 6 toolchain.

Exact toolchain used for Build 74:

- Application: `/Applications/Xcode-beta 2.app`
- Developer directory: `/Applications/Xcode-beta 2.app/Contents/Developer`
- Xcode: 27.0 (`27A5252f`)
- Apple Swift: 6.4 (`swiftlang-6.4.0.33.1`, `clang-2100.3.33.1`)
- SDK build: `26A5419a`

The project audit found that build scripts preferred the older `/Applications/Xcode-beta.app` Beta 5 bundle even after `xcode-select` pointed to Beta 6. Build and qualification scripts now honor explicit `DEVELOPER_DIR`, otherwise use the selected developer directory, and fail closed when it is unavailable. Build 71 is retained only as a superseded Beta 5 diagnostic artifact.

No Beta 6 source migration is required for the Q2 path. The Beta 6 compile does expose existing strict-concurrency warnings in `HTTPAssetServer.swift`; they are outside this SMB fix and should be handled as a separate bounded refactor after Q2.

---

## 6. Verification

### Automated gates under the exact Beta 6 toolchain

- Snapshot/source validation: **9/9 passed**
- Native SMB preparation: **15/15 passed**
- Windows install orchestration: **26/26 passed**
- Build 74 release lifecycle tooling: **25/25 passed**
- Exact LTSC full-tree snapshot: **1,062 entries / 5,139,192,405 bytes in 5.454 seconds**, with readable BCD and exact `install.wim` size
- Complete repository matrix: **931/931 passed** across service, app, core, integration/release, and legacy XCTest targets
- `zsh -n` coverage for the Build 74 install and qualification entry points: passed
- `git diff --check`: passed

### Build 74 artifact

- Package: `dist/pass07-smb-ntlm-fix/PXEStudio-local-helper-0.1.0-74-20260826T205949Z.pkg`
- Package SHA-256: `e1a305894e13a5f4792d8b1849805a503acdae876c54a95bcfe3300278a5f799`
- App executable SHA-256: `755f0f1dfebb26047d4c8cf773dfdf45810648967d5b84a0ec2032f006cef6e7`
- Helper SHA-256: `899d4570c113a01df5c24377e0871bc3c8d9c7e355282383aeb700486b187c7c`
- HTTP server SHA-256: `68cd10918360aa6ae1e8746cc2f999336869c8bff76478c8dcbe8aae6e35630c`
- `PXECore` SHA-256: `3a8b23644eaa7c5a5ee098e0f00de98bd6bd5ce2d22959dbe84abf07f04d706f`
- `PXEServiceKit` SHA-256: `41b6f8dbd7bf9d67015e71396e173f7baae40cd8206d18b65673e2622e34eea5`
- WinPE bootstrap SHA-256: `b5a29308366038b5eab318e281476554679bd01f58a37bc325f820a8a840f9a3`
- App CDHash: `f48a415dd275dcd85b3c6d9ec18576ba3ba8557e`
- Helper CDHash: `58b43f78f24f0c63ebe7c2eb6aac107b197b7083`
- Architectures: `arm64`, `x86_64`
- Minimum macOS: 26.0
- SDK: 27.0

The package payload was expanded and independently verified. Its app passes strict/deep code-sign validation, every critical Mach-O contains both `arm64` and `x86_64`, and a symlink-aware 249-entry manifest matches the published app and expanded installer payload exactly. The attended and unattended runners pin receipt and app build 74 plus every executable/framework/bootstrap and OVMF firmware hash before starting the transaction.

### Timed startup order

Build 74 deliberately treats startup and publication as separate bounded phases:

1. install/restart the helper, then launch the app immediately; there is no pre-app fixed sleep;
2. establish the app's authoritative catalog and complete its 90-second startup gate;
3. run the app's ten-check preflight, then begin server preparation;
4. create and validate the private APFS snapshot, activate the protected share, and keep it alive for 90 seconds before authenticated loopback verification;
5. permit up to 600 seconds through the app/helper XPC layers and 360 seconds in the outer readiness gate for protected SMB preparation;
6. require the app's explicit `service-started` plus HTTP, TFTP, ProxyDHCP, SMB, and broker readiness;
7. enforce `--server-stabilization 240`, checking every boundary continuously;
8. only after that four-minute post-server gate may the runner collect final pre-QEMU evidence and launch QEMU.

---

## 7. Remaining Live Q2 Gate

Build 74 is installed and its first attended qualification attempt is retained at the evidence root above. It failed closed during authenticated BCD open with `EPERM`, before `service-started` and before QEMU. Resolve and independently verify that exact boundary before rerunning the attended transaction.

Run the attended transaction first:

```sh
sudo /Users/terry/Documents/PXE/Scripts/run.sh
```

After server-side verification succeeds and the exact four-minute post-`service-started` gate completes, the first decisive WinPE observation is that `dir Z:\` shows ordinary files and directories, not `<SYMLINK>` entries. The attended gate then requires Setup to launch and continue through installation/reboot with retained evidence.

Only after attended succeeds, run:

```sh
cd /Users/terry/Documents/PXE
sudo ./Scripts/run-unattended.sh
```

Q2 may be marked passed only when both Build 74 evidence roots contain the required transaction manifest, network captures, application/helper logs, screenshots, and completed Windows installation outcome.

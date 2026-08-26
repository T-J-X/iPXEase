# PXE Studio — Q2 Protected Windows SMB Engineering Resolution

**Date:** 2026-08-26  
**Status:** Build 72 candidate ready; live attended and unattended gates remain open  
**Milestone:** Pass 07 / Q2 Windows Attended & Unattended Protected SMB Qualification  
**Supersedes:** Build 70 junction hypothesis and Build 71 Beta 5 diagnostic build

---

## 1. Outcome

The authenticated SMB transport is working. WinPE successfully obtains its one-time credential and maps the protected share to `Z:`. The Build 70 failure occurs after that boundary because macOS was sharing a staging directory whose ISO-root entries were absolute POSIX symbolic links.

SMB2 exposed those links to Windows as reparse points containing server-local macOS paths such as:

```text
\Users\terry\Library\Application Support\PXEase\Library\WindowsSessions\Mounts\<UUID>\setup.exe
```

Those paths do not exist in the WinPE namespace. Consequently `Z:\setup.exe`, `Z:\boot\bcd`, and `Z:\sources\install.wim` were not usable Setup files even though authentication and drive mapping succeeded.

Build 72 removes the symlink staging layer. The root helper now publishes the already-qualified, immutable, read-only UDF ISO mount directly. The `Z:` mapping and one-time authenticated SMB design are unchanged.

Q2 is not declared passed until the Build 72 attended and unattended live transactions retain their required evidence.

---

## 2. Corrected Architecture

1. **Network boot:** UEFI PXE receives ProxyDHCP, downloads iPXE/WinPE boot assets through TFTP and HTTP, and starts WinPE.
2. **Credential handoff:** `pxease-winpe-bootstrap.exe` redeems an ephemeral token from the local broker without placing the SMB secret in logs, batch files, or process arguments.
3. **Authenticated SMB mapping:** the bootstrap maps `\\<server>\<session-share>` to `Z:` with `WNetAddConnection2W`.
4. **Direct media publication:** macOS `smbd` exports the exact read-only UDF mount, not a directory of POSIX links.
5. **Fail-closed preflight:** before external activation, the helper loopback-mounts the share with the one-time account and proves SMB2/3, signing, encryption, real Setup paths, readable BCD, and write rejection.
6. **Setup launch:** WinPE verifies `Z:\setup.exe` and `Z:\boot\bcd`, then launches Setup directly from `Z:`.

```text
qualified ISO -> read-only UDF mount -> encrypted read-only macOS SMB share
                                                 |
                                      authenticated one-time account
                                                 |
                                       WinPE Z: -> setup.exe
```

There is no `fsutil SymlinkEvaluation` or `mklink /J` stage in Build 72.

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

### Invalid Build 70 workaround

Build 70 attempted to enable all Windows symbolic-link evaluation classes and create a local NTFS junction back to `Z:`. This cannot translate arbitrary absolute macOS targets into an SMB share-relative path. Microsoft also documents that junction targets cannot be mapped network drives. The workaround was therefore removed rather than expanded.

### Authoritative protocol basis

- [MS-SMB2 2.2.2.2.1 — symbolic-link error response](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-smb2/a8da655c-8b0b-415a-b726-16dc33fa5827)
- [MS-SMB2 2.2.2.2.1.1 — symbolic-link reparse data](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-smb2/f15ae37d-a787-4bf2-9940-025a8c9c0022)
- [MS-SMB2 3.3.5.9 — server handling of symbolic links](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-smb2/8c61e928-9242-44ed-96a0-98d1032d0d39)
- [Microsoft — hard links and junctions](https://learn.microsoft.com/en-us/windows/win32/fileio/hard-links-and-junctions)
- [Microsoft — fsutil behavior](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/fsutil-behavior)

---

## 4. Build 72 Implementation

### Direct, immutable publication

- `PrivilegedWindowsSMBSessionCoordinator` shares the validated ISO mount itself.
- `TemporarySMBShareManager` still registers the share as encrypted, guest-disabled, and read-only.
- Session state and the ownership ledger remain under the root-owned runtime directory; cleanup removes only those runtime objects and the exact owned SMB record, never the ISO mount.
- The one-time account receives only the traversal ACLs needed to reach the mount. The UDF tree itself is read-only and world-readable.

### Client-visible topology validation

Before publication, and again through the authenticated SMB loopback mount, Build 72 requires these paths to be real, non-empty objects of the expected type rather than symbolic links:

- `setup.exe`
- `boot/`
- `boot/bcd`
- `sources/`
- `sources/install.wim`

The retained LTSC mount was independently inspected as UDF, read-only, `noexec`, `nosuid`, `nodev`, and `nobrowse`. Its required Setup entries are real files/directories; `sources/install.wim` is 4,332,322,774 bytes.

### WinPE script

The generated installation script retains the direct existence checks and diagnostic dump but contains neither `SymlinkEvaluation` nor `mklink`.

---

## 5. Xcode 27 Beta 6 Rebaseline

The requested skills package was updated from [mariusfanu/xcode-skills](https://github.com/mariusfanu/xcode-skills) to plugin 1.4.0 at commit `eac75420373906011b1768b4548ec56318fa48e6` (`Update for Xcode 27 beta 6`). The ten shipped Apple skills and their references match the skills exported from the installed Beta 6 toolchain.

Exact toolchain used for Build 72:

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

- Q2 source validation, install orchestration, and native SMB preparation: **46/46 passed**
- Build 72 release lifecycle tooling: **25/25 passed**
- Local helper packaging contract: **1/1 passed**
- Combined final touched-suite rerun: **72/72 passed**
- `zsh -n` coverage for the Build 72 install and qualification entry points: passed
- `git diff --check`: passed

The complete repository suite is not represented as green: unrelated existing filesystem/ACL fixture failures remain outside this Q2 change.

### Build 72 artifact

- Package: `dist/pass07-smb-ntlm-fix/PXEStudio-local-helper-0.1.0-72-20260826T065836Z.pkg`
- Package SHA-256: `62991d3c60a1bbe317031ebe106fb0fab192b35d63993966adaa8e05b089b82d`
- App executable SHA-256: `9b58a7061f59685b192afb6f6d4b4eabc92e42c3aa321225b3c4631e434540a3`
- Helper SHA-256: `899d4570c113a01df5c24377e0871bc3c8d9c7e355282383aeb700486b187c7c`
- `PXECore` SHA-256: `5de451f6daa984918273cb554b9f313a893a9796974180395d049b080083edfc`
- `PXEServiceKit` SHA-256: `16eefe9fabd8b7bd1202d27bc11e3ba7542b0314c80802cdf360f6dd28c744a5`
- WinPE bootstrap SHA-256: `b5a29308366038b5eab318e281476554679bd01f58a37bc325f820a8a840f9a3`
- App CDHash: `e97631b841daa7f4c34f5341e9378c45755de077`
- Helper CDHash: `58b43f78f24f0c63ebe7c2eb6aac107b197b7083`
- Architectures: `arm64`, `x86_64`
- Minimum macOS: 26.0
- SDK: 27.0

The package payload was expanded and independently hashed. The attended and unattended runners pin receipt 72 plus every executable/framework/bootstrap and OVMF firmware hash before starting the transaction.

---

## 7. Remaining Live Q2 Gate

The currently installed receipt is Build 70. Build 72 installation and network qualification require root authority and therefore cannot be completed by an unprivileged test process.

Run the attended transaction first:

```sh
cd /Users/terry/Documents/PXE
sudo ./Scripts/run.sh
```

The first decisive WinPE observation is that `dir Z:\` shows ordinary files and directories, not `<SYMLINK>` entries. The attended gate then requires Setup to launch and continue through installation/reboot with retained evidence.

Only after attended succeeds, run:

```sh
cd /Users/terry/Documents/PXE
sudo ./Scripts/run-unattended.sh
```

Q2 may be marked passed only when both Build 72 evidence roots contain the required transaction manifest, network captures, application/helper logs, screenshots, and completed Windows installation outcome.

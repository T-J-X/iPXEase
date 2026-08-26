# PXE Studio — Q2 Protected Windows SMB Engineering Report

**Date:** 2026-08-26  
**Status:** Superseded Build 70 investigation record  
**Milestone:** Pass 07 / Q2 Windows Attended & Unattended Protected SMB Qualification  

---

> **Correction:** The Build 70 junction hypothesis in this historical report is disproved by the captured SMB reparse-point topology and Microsoft protocol documentation. Do not use the `fsutil`/`mklink /J` workaround. Build 73 then disproved direct UDF publication because macOS `smbd` negotiated the protected session but stalled on file-content I/O. Build 74's private APFS publication reached signed/encrypted SMB3 and ordinary Setup topology in its first live run, then failed closed when the authenticated BCD `open` returned `EPERM`; QEMU was not launched and cleanup passed. The implementation, bounded startup timing, and current live-gate status are recorded in [PXE_Q2_WINDOWS_SMB_ENGINEERING_RESOLUTION_2026-08-26.md](PXE_Q2_WINDOWS_SMB_ENGINEERING_RESOLUTION_2026-08-26.md).

---

## 1. Overview & Architecture

PXE Studio provides native network booting on macOS, delivering Linux (Pass 04 / Q1) and Windows (Pass 07 / Q2) installations without external dedicated server infrastructure.

For Windows, PXE Studio orchestrates an authenticated one-time SMB handoff:
1. **Network Boot Phase:** Client boots via UEFI PXE, receives ProxyDHCP responses on port 4011, fetches iPXE and OVMF firmware over TFTP (port 69), and streams the WinPE kernel over HTTP (port 9090).
2. **Authentication Phase:** WinPE bootstrap agent (`pxease-winpe-bootstrap.exe`) consumes an ephemeral token from the local credential broker over port 9091.
3. **SMB Handoff Phase:** The agent maps the protected SMB share over port 445 using `WNetAddConnection2W` to drive `Z:`.
4. **Media Resolution & Setup Phase:** `install.bat` resolves staged media symlinks through an NTFS Directory Junction on the WinPE RAM disk and launches `setup.exe`.

```
+-------------------------------------------------------------------------+
|                              macOS Host                                 |
|                                                                         |
|  +---------------------+   +-------------------+   +-----------------+  |
|  | PXE Studio App      |   | PXEStudioDaemon   |   | macOS smbd      |  |
|  | (UI & Catalog)      |   | (Root Helper)     |   | (Native Port 445|  |
|  +----------+----------+   +---------+---------+   +--------+--------+  |
|             |                        |                      |           |
|             | 10s App Stabilization  | Port 9091 Broker     | Share:    |
|             | 10/10 Preflight Checks | ACL Management       | paths.    |
|             | 120s Readiness Loop    | Direct Source Mount  | session   |
|             +------------------------+----------------------+ Root      |
+-------------------------------------------------------------------------+
                                    |
                            Gigabit LAN (en7)
                                    |
+-------------------------------------------------------------------------+
|                         WinPE Client (QEMU)                             |
|                                                                         |
|  +--------------------+   +--------------------+   +-----------------+  |
|  | UEFI Firmware      |   | WinPE Bootstrap    |   | install.bat     |  |
|  | (iPXE -> TFTP/HTTP)|   | (Rust Agent)       |   | (mklink /J -> Z)|  |
|  +----------+---------+   +---------+----------+   +--------+--------+  |
|             |                        |                      |           |
|             | Fetches wimboot / BCD  | Maps \\server\share  | Resolves  |
|             | Boots WinPE Kernel     | to Drive Z:          | Z:\setup  |
+-------------------------------------------------------------------------+
```

---

## 2. Key Engineering Breakthroughs

### Breakthrough 1: NTLM Authentication & Ephemeral Role Account Authority
- **Issue:** Windows WinPE clients connecting to macOS native `smbd` encountered `ERROR_LOGON_FAILURE` or hung on interactive password prompts.
- **Root Cause:** macOS `smbd` requires explicit SMB-NT hash authority for non-interactive NTLMv2 sessions.
- **Resolution:**
  - Configured `_pxesmbworker` role account with explicit NT hash authority.
  - Implemented `pxease-winpe-bootstrap.exe` in Rust (`Tools/WinPEBootstrap/src/main.rs`) to retrieve the ephemeral secret over HTTPS and invoke `WNetAddConnection2W` directly in process memory, ensuring secrets are never leaked into logs, batch scripts, or command-line arguments.

### Breakthrough 2: Safe ACL Validation (`isReadOnlyOrTraverseACL`)
- **Issue:** Service startup validation stripped all extended ACLs on user directories, removing the `allow search` permission needed by `_pxesmbworker` to traverse the host's directory structure to reach the ISO media.
- **Root Cause:** Hardened security functions called `acl_init(0)` and `chmod -N` unconditionally.
- **Resolution:**
  - Implemented `isReadOnlyOrTraverseACL` across all four security checkers:
    - `Sources/PXEServiceKit/BootPublication.swift`
    - `Sources/PXEServiceKit/DiskImageMounter.swift`
    - `Sources/PXEServiceKit/ServiceIdentity.swift`
    - `Sources/PXEServiceKit/OperationJournal.swift`
  - Replaced destructive stripping with predicate validation: harmless `allow search` / traverse ACLs are preserved, while dangerous mutation privileges (`ACL_DELETE`, `ACL_ADD_FILE`, `ACL_WRITE_ATTRIBUTES`, `ACL_CHANGE_OWNER`) are rejected.

### Breakthrough 3: Multi-Stage Orchestration & 120-Second Health Stabilization
- **Issue:** Flaky startup when QEMU launched before daemon ports bound, or when orphaned SMB share records from interrupted runs blocked registration.
- **Resolution:**
  - Implemented strict step ordering in `Scripts/run.sh`:
    1. **Process & Share Purge:** Kills previous QEMU/PXE processes and runs `sharing -r` on any lingering `PXEStudio-*` shares.
    2. **Helper Upgrade & Daemon Re-registration:** Upgrades the local helper pkg and reboots `dev.pxestudio.daemon`.
    3. **Startup Stabilization (10s):** Allows the app model and image catalog to settle.
    4. **Preflight Diagnostics:** Validates all 10 network, file, and daemon prerequisites.
    5. **Continuous Stabilization (120s):** Validates all 5 listeners (HTTP, TFTP, ProxyDHCP, SMB, Broker) every second for 120 seconds before starting QEMU.

### Breakthrough 4: Visual Diagnostic Capture in WinPE
- **Issue:** WinPE exited with generic `handoff_failed` messages without detailing filesystem state.
- **Resolution:**
  - Added structured diagnostic traps in `install.bat` (`WindowsInstallSessionManager.swift`) with automatic `dir Z:\ 2>&1` dumps.
  - Captured QEMU screenshots confirming that drive `Z:` mapped successfully and contained SMB2 symlink reparse points with macOS host targets:
    `[\Users\terry\Library\Application Support\PXEase\Library\WindowsSessions\Mounts\<UUID>\setup.exe]`

### Breakthrough 5: WinPE Client NTFS Junction Resolution
- **Issue:** WinPE lacked `findstr.exe` on its default `PATH`, causing batch parsing to fail, and could not resolve macOS host POSIX paths directly.
- **Resolution (Build 70):**
  - Updated `install.bat` to use pure CMD bracket parsing (`tokens=2 delims=[]`) over `dir Z:\`.
  - Configured `%SystemRoot%\System32\fsutil.exe behavior set SymlinkEvaluation L2L:1 R2R:1 L2R:1 R2L:1`.
  - Created an **NTFS Directory Junction** (`mklink /J`) inside the WinPE RAM disk mapping the host UUID directory directly to `Z:\`.
  - Windows kernel transparently resolves all symlink targets (`setup.exe`, `boot/bcd`, `sources/install.wim`) through the junction to `Z:\`.

---

## 3. Verified Artifacts & Build Information

- **Current Build:** Build 70
- **Installer Package:** `dist/pass07-smb-ntlm-fix/PXEStudio-local-helper-0.1.0-70-20260826T061110Z.pkg`
- **Application CDHash:** `aa06965374555aa5687fd30b439c6396fd67da42`
- **Helper CDHash:** `b369b4a5fa4bea62daa2c621f9f0833ae4fe641f`
- **Runner Entry Point:** `sudo ./Scripts/run.sh`

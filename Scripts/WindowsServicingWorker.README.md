# IPXease Windows worker source kit

This kit contains the current servicing and driver-archive extraction endpoints. It is a source handoff for a separately provisioned Windows worker. Exporting these files does not install tools, configure Windows, create a key, enroll trust, run a job, or qualify a boot image.

The PowerShell syntax and C# declarations compile on the reviewed portable PowerShell7.6.6/.NET10 compiler, and the bounded portable safety fixtures pass. **Windows runtime, NTFS/API behavior, worker provisioning, SSH, CNG/signature interoperability, real driver verification, DISM servicing, cancellation/recovery and vendor archive acceptance remain NOT_RUN.** Minimum source requirements are PowerShell7.4/.NET8 or newer on elevated x64 Windows; that minimum host has not been runtime-tested. Physical PXE/install proof is separate.

## Files to use

Open this guide in the exported `Scripts` folder. It contains the final effective files; no development patch replay is needed.

| File | Purpose |
|---|---|
| WindowsServicingWorker.ps1 | Fixed Authenticate/Service/Cancel/Completion entrypoint |
| WindowsServicingWorker.cs | Servicing, signing, tool validation and shared extraction safeguards |
| WindowsDriverSourceExtractionWorker.ps1 | Fixed Authenticate/Extract/Cancel/Completion entrypoint |
| WindowsDriverSourceExtractionWorker.cs | Bounded ZIP/CAB extraction and native INF inventory |
| worker-config.example.json | Deliberately incomplete configuration template with these source pins |
| WindowsServicingWorker.README.md | Worker setup and servicing guide |
| WindowsDriverSourceExtractionWorker.README.md | Exact archive limits and result contract |
| WindowsServicingWorker.source-manifest.json | Finite file/size/SHA256 inventory and validation scope |
| WindowsServicingWorker.Tests.ps1 | Servicing policy, wire and Windows-only ephemeral-key fixtures |
| WindowsDriverSourceExtractionWorker.Tests.ps1 | Archive policy, ZIP and Windows-only extraction fixtures |
| WindowsDriverSourceExtractionWorker.Fixtures.cs | Synthetic archive fixtures; test-only, never deployed |

Only the four production PS1/C# files and the completed `worker-config.json` belong in the fixed Windows runtime root `C:\ProgramData\IPXease\Servicing`. The tests and guides can stay with the exported source kit. External PowerShell, Windows ADK, WinPE, SignTool, SSH components, credentials, production configuration and private keys are **not included**.

## Administrator setup

1. Provision a dedicated elevated x64 Windows worker account and independently reviewed Windows/ADK/WinPE/SDK combination. Install PowerShell7.4 or newer with its corresponding .NET8+ runtime and complete shipped `ref` assemblies, Windows ADK deployment tools, matching WinPE add-on, SDK SignTool and OpenSSH/SFTP. Review actual host security updates, target compatibility, tool versions and supporting kit DLLs. This kit supplies no automatically accepted version or KB row.
2. Precreate `C:\ProgramData\IPXease\Servicing` and its `jobs`, `state`, `scratch` subdirectories on local NTFS. Protect ownership and ACLs so only SYSTEM, Administrators and the dedicated worker identity can mutate these directories, source/config/state, transfer areas, tools and review evidence. Reparse ancestors are rejected. Ordinary source/tool files must be regular single-link files. Only the explicitly reviewed fixed-System32 cabinet.dll/setupapi.dll permit protected OS hardlink topology; these are never cleanup targets.
3. Have the administrator preprovision a persisted machine RSA3072 CNG key using Microsoft Software Key Storage Provider, `ExportPolicy=None`, with a private-key ACL restricted to the approved worker/administrative identities. Export only `ExportRSAPublicKey()` PKCS#1 DER public bytes for independent IPXease enrollment. The worker never creates, imports, exports or changes a private key. Record the public-key SHA256 and independently verify the SSH host-key fingerprint before app enrollment; do not accept an unknown host automatically.
4. Copy the four production source files from the exported `Scripts` folder into the fixed runtime root, preserving their exact bytes. Keep protected ownership/ACLs. Copy `worker-config.example.json` to `worker-config.json` and replace every placeholder with reviewed actual values. Its four source-file SHA256 fields already match this kit; verify them again after transfer. A source, host, kit, DLL, patch-evidence or policy update needs refreshed pins and review.
5. Complete the exact eleven-field `stack` with observed OS build/UBR, installed ADK product GUID/DisplayVersion, WinPE WIM version/index, exact DISM file version, dism.exe/DismApi.dll/SignTool hashes and reviewed patch/compatibility evidence hashes. Supply actual protected absolute paths, WinPE WIM hash, key name/public hash, and reviewed System32 cabinet.dll/setupapi.dll pins. `maximumServiceSeconds` must be60...1800. Placeholders are intentionally invalid; the endpoint fails closed until every required fact is provisioned. Supporting DLL/patch-policy review is a real administrator prerequisite, not established by hashing a review document alone.
6. Enroll the same reviewed SSH host, public worker key and exact approved stack in IPXease's worker configuration. Enable extraction only with the two additional approved extraction-tool pins. Use the app's explicit preparation/review workflow. No copied source file or exported manifest grants authority by itself.
7. For initial worker acceptance, use disposable WIM and driver/archive fixtures, then retain failed and successful service/cleanup receipts. Independently verify canonical Swift/RSA-PSS interoperability, source preservation and derived OEM/HWIDs; exercise cancellation, lost connection, process hangs, worker restart/reboot, malformed ledger, unexpected mounts and unavailable revocation evidence. Runtime acceptance remains outstanding until these checks run on the actual reviewed worker.

The actual PS loaders reference every shipped PowerShell `ref` DLL plus the already-loaded System.Management.Automation assembly and exact shipped System.Security.Cryptography.Pkcs.dll. Explicit references retain the default set; no assembly-name fallback, third-party download, unpinned7zip, vendor EXE execution or execution-policy bypass is used.

## Servicing behavior

The native adapter submits only a fixed action and validated uppercase job UUID, nonce UUID and lowercase whole-manifest SHA256. Files are transferred under `jobs/<job UUID>`; request content never selects a shell command, executable, absolute cleanup path or key. Authenticate exclusively creates durable challenge/admission before observing the exact stack and signing `{challenge,stack,expiresAt}` (at most1h). Existing jobs are never adopted or overwritten.

Service validates the exact canonical request and retained signed context, then binds the freshly observed stack to the authenticated stack. It checks selected WIM, INF/CAT/payload byte identities and closure, architecture, hardware coverage and decorated OS constraints. Signed scope also binds reviewed hardware-evidence provenance/freshness and the app-declared original ISO SHA256/byte count/current profile revision. The worker receives and descriptor-verifies the actual WIM, not the whole original ISO; the original-image scope is the app's independently verified selection binding. Manual hardware inventory is reviewed evidence, never a physical discovery claim.

Immutable source descriptors deny write/delete sharing and parent leases prevent ancestor rename. File role controls namespace: only the request input resolves to root input.wim; every driver member resolves under drivers even if named input.wim. A derived copy is serviced; originals are not modified. Mount intent is durable before mounting. Only selected individual INFs reach Add-Driver; ForceUnsigned, recursive all-driver injection, arbitrary commands and global Cleanup-Wim are absent.

SignTool verifies the exact catalog and each selected member with kernel policy, all signatures, exact target OS and explicit catalog membership; warnings fail. Bounded CMS parsing verifies catalog signatures and supplies the actual signer certificate for current online X509 chain/revocation, root identity and expiry checks. Signature/revocation/trust failure is terminal. Typed DISM GetDrivers/GetDriverInfo proves each selected package's new OEM INF and applicable x64 hardware IDs. DISM Unknown signature on a non-boot-critical driver does not confer trust. Initially each selected package must add exactly one new OEM INF; already-present/multiple additions fail rather than guess DriverStore identity.

After commit/unmount the worker rechecks originals and actual output WIM, hashes derived.wim/dism.log/driver-verification.json and signs the receipt. The app independently validates/downloads a derived candidate which remains unqualified until its own applicable readiness gates. Completed job outputs remain available; the endpoint never deletes user source media or completed archives automatically.

## Completion and recovery

DISM/extraction work runs inside exact named no-breakaway kernel jobs with durable PID/creation time/owner/challenge/process/mount intent. Watchdogs terminate only the owned job and never release admission or attest cleanup. Cancel acknowledges a request; stdout, transport return, a missing file or elapsed time is not physical completion.

Completion separately proves the prior exact host and kernel-job descendants exited, then observes actual typed mounts. Servicing discards only an exactly owned recorded derived-image mount. Extraction never mounts a WIM and fails on an unexpected owned mount. Unknown identity, unreadable inventory, different mount, failed shutdown or uncertain cleanup retains admission. Failed DISM shutdown poisons cached delegates and keeps DLL/tool pins until host exit; fresh Completion performs recovery without calling unloaded delegates.

Servicing cleanup's watchdog is120s; allow150s for the SSH Completion request. Native cancellation must await actual transport return and authenticated physical cleanup. A crashed request whose Authenticate never started can receive signed failed/zero-work completion only after strict absent-path/lease, exact request kernel-job and global mount audit; a durable challenge tombstone prevents late Authenticate afterward. Existing missing/corrupt state or an unexpected path remains uncertain and needs exact administrator review. No blind reset, process-name/PID-only kill or global mount cleanup exists.

## Validation boundary

The source manifest records exact current bytes and separate proof layers. Portable declaration/safety checks do not validate Windows APIs, CNG enrollment, ACLs, DISM ABI, SSH, real CAT trust or actual job cleanup. Tests must run explicitly under administrator review and use owned disposable fixtures. Never invoke the production PS entrypoint, Windows fixture methods or native APIs merely to perform a Mac source check.

Primary references: [PowerShell Add-Type](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/add-type?view=powershell-7.4), [Windows job objects](https://learn.microsoft.com/en-us/windows/win32/procthread/job-objects), [CNG export policy](https://learn.microsoft.com/en-us/dotnet/api/system.security.cryptography.cngexportpolicies), [PKCS#1 public export](https://learn.microsoft.com/en-us/dotnet/api/system.security.cryptography.rsa.exportrsapublickey), [CMS signature verification](https://learn.microsoft.com/en-us/dotnet/api/system.security.cryptography.pkcs.signedcms.checksignature), [SignTool kernel/target/catalog checks](https://learn.microsoft.com/en-us/windows-hardware/drivers/devtest/signtool), [DISM driver inventory](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/dism/dismgetdrivers-function), [DISM applicable driver information](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/dism/dismgetdriverinfo-function).

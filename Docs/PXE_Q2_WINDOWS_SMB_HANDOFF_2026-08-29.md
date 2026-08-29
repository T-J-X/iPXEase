# PXE Studio Q2 Protected Windows SMB — Decisive Build 90/91 Handoff

> **Historical handoff, no longer current execution authority.** This document
> preserves the Build 90/91 failure boundary and non-negotiable transaction
> order. Q2 later closed as `PASS` on immutable Build 95 in both attended and
> unattended lanes. Use
> `Docs/PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md` and
> `Docs/PXEASE_R0_LIVE_PASS_08_HANDOVER_2026-08-29.md` for current status and
> next-work routing. Do not rerun Build 90/91 or reinterpret the historical
> open-state language below as the present project state.

**Prepared:** 2026-08-29 (Europe/London)

**Repository:** `/Users/terry/Documents/PXE`

**Implementation baseline:** `d3bb0bbc91ccdfda3f4c006ed1bba04b4beadd34`

**Branch:** `master`

**Remote:** `https://github.com/T-J-X/PXE.git`

**Installed app/package:** PXE Studio `0.1.0` Build `91`

**Q2 status at this handoff:** Open. Attended failed at Windows Setup media layout. Unattended had not been run.

## Start here

Read this document completely before changing code or running a qualification. It supersedes the live-state sections of `Docs/PXE_Q2_WINDOWS_SMB_HANDOFF_2026-08-27.md` but preserves that document's transaction-order contract.

Do not rerun Build 90 or Build 91 unchanged. Both reached a deterministic Windows Setup failure, and Build 91 now has complete retained Panther evidence proving why the UNC-only change was insufficient.

The next immutable candidate must be Build 92 or later. Diagnose and test a specific change before building it. Install the whole new package; do not overlay individual binaries or mutate the Build 91 identity.

## Mission

Close Q2 with two real protected Windows SMB installations:

1. Attended QEMU, using the middle Windows image entry, must complete image deployment and reboot from the local 100GB disk.
2. Only after attended passes, unattended QEMU must complete the same protected installation path.
3. Both runs must retain strict app/preflight/server/stabilization/QEMU ordering, protected one-time SMB admission, runtime health, Windows Setup evidence, and clean teardown.

The user has authorized local source changes, package builds and installs, app and QEMU inspection, agents/subagents, internet research, protocol research, controlled reverse engineering, and use of the already-open privileged Terminal. The agent must still keep every action scoped to Q2, preserve secrets, and fail closed.

## Non-negotiable transaction order

This order is now correctly implemented and proved by Build 90 and Build 91. Preserve it exactly.

1. Verify/install one immutable whole package and restart its helper as a prerequisite.
2. Launch exactly one signed installed PXE Studio app as the console user.
3. Wait for retained catalog readiness, then complete the app's 90-second startup stabilization.
4. While the server is still offline, run the outer phase-0 preflight.
5. Release the root-owned outer-preflight gate and require the in-app preflight to pass all 10 checks.
6. Let the app start the server through its ordinary privileged capture path. Do not manually start HTTP, dnsmasq, TFTP, SMB, the credential broker, or another app.
7. Wait for the exact `service-started phase=online` marker. Server preparation is slow because it restores retained data, creates a private 5.1GB APFS publication snapshot, activates a one-time SMB identity/share, stabilizes it internally for 90 seconds, and performs protected verification.
8. Only after that marker and all required boundaries are healthy, start a monotonic 240-second online stabilization hold.
9. At the deadline, perform final health, retain protected SMB and transaction-order evidence, and prove the pre-QEMU boundary.
10. Only then launch swtpm and exactly one QEMU client.

No image pull, QEMU launch, or downstream script may race server startup. A server-start request is not server readiness. The timer begins only after the exact online marker.

## Qualification resource bindings

```text
Interface: en7
Server address: 192.168.68.107
HTTP: TCP 9090
Credential broker: TCP 9091
SMB: TCP 445
ProxyDHCP: UDP 4011
TFTP: UDP 69
QEMU client MAC: 52:54:00:60:0A:55
QEMU firmware: UEFI/OVMF
QEMU TPM: swtpm TPM 2.0, tpm-crb
QEMU CPUs: 4
QEMU RAM: 20480 MiB (20GB)
QEMU install disk: 102400 MiB (100GB)
Windows image: B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B
Attended profile: C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C
Unattended profile: B0094EF6-69D2-4752-9A4B-FA7384A942F9
App: /Applications/PXE Studio.app
QEMU: /opt/homebrew/bin/qemu-system-x86_64
```

At the Windows image picker, the attended target is the middle entry:

```text
Windows 11 IoT Enterprise LTSC
WIM index 2
Edition ID IoTEnterpriseS
```

Do not select the first `Windows 11 Enterprise LTSC` entry. It follows a stricter compatibility path and produced a separate hardware-requirements screen in the first Build 91 attempt.

## Repository and build lineage

The work began from:

```text
d21c0645d1612108c2a3ecfceecf671ee785a7af
docs: add Q2 Windows SMB continuation handoff
```

Important later commits are:

```text
d4929e1bc89bf02cc2ebe2fa3e169fcc6c37f0bc Harden Windows Q2 setup qualification
838b28a5c9e00b8ac9c1a8960dc66b862fab5dc7 Bind Build 90 Windows qualification launchers
97239a89125c4037161e078c19f0538ad990fd6d Use UNC identity for protected Windows setup
d3bb0bbc91ccdfda3f4c006ed1bba04b4beadd34 Bind Windows SMB qualification to Build 91
```

At handoff preparation, `master` and `origin/master` both pointed to `d3bb0bb` before this document was added. The tree was clean.

## Installed Build 91 package

```text
/Users/terry/Documents/PXE/dist/pass07-smb-ntlm-fix/
  PXEStudio-local-helper-0.1.0-91-20260829T045836Z.pkg
```

Package SHA-256:

```text
5ccbfda934f34c41e77d0213eb709a918fd91602b484c2b0e40b5b306f1b4cb8
```

Installed receipt:

```text
package-id: dev.pxestudio.local-helper.component
version: 91
```

Installed identities bound by the Build 91 launcher:

```text
app:          cbd332cafcaa187b72779a993ba2314c7feef73e625cac79bf34c404d2af2079
helper:       a46dd2c73db066dc7640f460c43d85e933ccae3945b7d7a4b1bd1baf8f73fba3
HTTP server:  68cd10918360aa6ae1e8746cc2f999336869c8bff76478c8dcbe8aae6e35630c
PXECore:      305225b9f1d1120b7fd2ed86d01e5990e8ccdcbb8606b245c9b6c226b95e85f8
service kit:  a419d98625d285889ea33af25839104a00685e7bd41c97721a9925e705433a29
```

Whole-package installation evidence:

```text
/Users/terry/Documents/PXE-Evidence/2026-08-29/build91-package/
  whole-package-install.log
```

The package, payload, runtime manifest, bundled third-party licences, universal architectures, deep signature, receipt, TPM support, and OVMF prerequisites passed before the live attempt. The installer is a local unsigned development package; its app is ad-hoc signed with hardened runtime.

## Xcode and Swift baseline

Use this exact toolchain unless a deliberate migration is separately justified and tested:

```text
/Applications/Xcode-beta 2.app
/Applications/Xcode-beta 2.app/Contents/Developer
Xcode 27.0 beta 6
Build 27A5252f
Apple Swift 6.4
SDK build 26A5419a
```

Do not silently fall back to `/Applications/Xcode-beta.app`.

## What Build 90 proved

Build 90 was the first run to obey the complete app-first order and reach real protected Windows Setup.

Evidence root:

```text
/Users/terry/Documents/PXE-Evidence/2026-08-29/
  pass07-windows-attended-smb-build90-20260829T041823Z
```

Important timing:

```text
app launch request:                 04:18:25Z
catalog ready:                      04:18:33Z
90-second app stabilization done:  04:20:08Z
offline outer preflight passed:    04:20:08Z
in-app order verified:             04:23:27Z
server readiness:                  195 seconds
online hold:                       240.210 seconds, final health PASS
pre-QEMU boundary:                 PASS
QEMU start:                        04:27:31Z
cleanup:                           PASS
```

Protected SMB mapped to `Z:`, Setup files and `install.wim` were readable, the local WinPE Setup engine launched, the 100GB disk appeared, and Windows Setup reached installation. It failed at exactly 5% with `CDlpActionWimLayout::ActionMediaToLayout` and `0x8007003A`.

Build 90 used the protected mapped-drive media identity. Do not rerun it.

## What Build 91 changed

Commit `97239a8` changed the Build 91 WinPE bootstrap to keep the trusted Setup executable local while passing the protected install image through its UNC identity:

```bat
set "PXE_SOURCE_ROOT=\\server\opaque-share"
set "PXE_INSTALL_IMAGE=%PXE_SOURCE_ROOT%\sources\install.wim"
start "" /wait X:\setup.exe /installfrom %PXE_INSTALL_IMAGE% ...
```

The intent was to stop Setup from handing the WIM back through mapped drive `Z:` while preserving one-time protected authentication and read verification.

Focused tests, integration tests, full `swift test`, and `make check` passed before packaging. Those tests only asserted the generated command text. They did not prove Setup's later inferred media-layout source.

## Build 91 first attended attempt

Evidence root:

```text
/Users/terry/Documents/PXE-Evidence/2026-08-29/
  pass07-windows-attended-smb-build91-20260829T050554Z
```

The complete server-first transaction passed. Protected SMB mapped and Setup launched. The operator accidentally selected the first image, `Windows 11 Enterprise LTSC`, and Setup displayed a hardware-requirements failure. This was not the decisive Build 91 media-layout test.

The attempt was interrupted cleanly. A subsequent PXE boot correctly rejected the already-consumed one-time token with HTTP 403. The user then refreshed the attended token in the app before the decisive retry.

## Build 91 decisive attended attempt

Evidence root:

```text
/Users/terry/Documents/PXE-Evidence/2026-08-29/
  pass07-windows-attended-smb-build91-20260829T052415Z
```

This is the primary evidence set for the next investigation.

### Transaction order and server timing

```text
05:24:15Z evidence root created, server offline required
05:24:16Z helper restart completed
05:24:16Z exactly-one-app launch requested
05:24:18Z app identity ready, uid 501, count 1
05:24:24Z retained catalog revision 162 ready
05:24:24Z 90-second app stabilization began
05:26:00Z app stabilization completed
05:26:00Z outer phase-0 preflight passed with server offline
05:26:00Z in-app preflight passed, checks=10
05:26:00Z refreshed SMB token consumed
05:26:00Z app server-start began
05:28:45Z service-started phase=online
05:28:45Z server readiness completed after 162 seconds
05:28:45Z in-app order verification passed
05:28:45Z monotonic 240-second online hold began
05:32:46Z final health passed after 240.272 seconds
05:32:48Z SMB helper pre-QEMU log retained
05:32:49Z final pre-QEMU boundary passed
05:32:49Z swtpm started
05:32:49Z QEMU started
05:38:52Z bounded cleanup began
05:38:58Z cleanup passed; no verification mounts remained
```

QEMU's effective argv proved:

```text
-m 20480
-smp 4
100GB raw install disk
TPM 2.0 CRB emulator
UEFI OVMF
-boot once=n
```

### Protected SMB proof

The helper log proved:

```text
private APFS snapshot planned:    1,062 entries, 5,139,192,405 bytes
snapshot completed
one-transaction worker credential activated
session ACL:                      95 directories, 968 readable files, read/no-write
native SMB lease acquired
90-second SMB stabilization completed
SMB2/3 signing:                   required and negotiated
session encryption:              required
share encryption:                required
app-attributed Setup read proof:  passed
boot/BCD one-byte read:           passed
write rejection:                 passed
```

WinPE printed:

```text
PXEase authenticated SMB source mapped to Z:
PXEase authenticated SMB install image read access verified on Z:
PXEase local Windows Setup entry point execute access verified at X:\setup.exe
PXEase launching the local Windows Setup engine with the protected SMB install image through its UNC source identity.
```

### Selected edition is conclusively correct

Recovered `setupact.log` records:

```text
SelectImage: Selected Image Index [ 2 ]
ProductKeyEditionId=[IoTEnterpriseS]
Product Type identified as IOT enterprise LTSC
```

The failure is not the earlier wrong-edition compatibility gate.

### Decisive Windows Setup failure

Setup correctly received and opened the UNC install image:

```text
SetupHost::Initialize: InstallFilePath = [\\192.168.68.107\<opaque-share>\sources\install.wim]
SetupManager: Install file found: [\\192.168.68.107\<opaque-share>\sources\install.wim]
WIM Path: UNC path
Image Count: 3
```

Immediately before the failure, Setup recorded:

```text
Task progress: [5%]
Overall progress: [24%]
MediaLayout: Initializing Source Layout Path: [Z:]
MediaLayout: Initializing Target Layout Path: [C:\$Windows.~BT]
MediaLayout: Checking source layout path: [Z:]
MediaLayout: Calculating size of media path: [Boot]...
MediaLayout: Calculating size of media path: [Efi]...
MediaLayout: Calculating size of media path: [Sources]...
CDlpActionWimLayout::ActionMediaToLayout: Result = 0x8007003A [GLE 0x3A]
```

Setup exit code:

```text
signed decimal: -2147024838
HRESULT:        0x8007003A
extended:       0x5000F
```

The code is Win32 error 58 wrapped as an HRESULT (`ERROR_BAD_NET_RESP`: the specified server cannot perform the requested operation).

The UNC-only Build 91 change therefore did not control the later media-layout source. Setup successfully used UNC for WIM discovery and image selection, but canonicalized or inferred the complete media layout as mapped drive `Z:` and failed while enumerating/calculating `Z:\Sources`.

This is the strongest current root-cause boundary.

## Recovered Panther evidence

The failed 100GB raw disk was attached read-only after QEMU cleanup. Its NTFS partition contained `PXEaseSetupLogs`. The following files were copied to the evidence root, hashed, then the image was unmounted and detached:

```text
windows-setup-diagnostics/PXEaseSetupExitCode.txt
  49627f412712691b4cac82cee4a06bde6dddebe81f020665b0d9c4f76cf013da

windows-setup-diagnostics/X-WindowsBT-setupact.log
  da1980ddf64991d97090863ee7d3316bff21a62d27d12324754cfa2bdd6500da

windows-setup-diagnostics/X-WindowsBT-setuperr.log
  5dcba5ad24d74c4ce09dd0ef3aa7e7a47446d26635f10b1cdd0696837e2e52d2
```

`setupact.log` is 2,134 lines and 228,519 bytes. `setuperr.log` is 33 lines and 3,547 bytes. Read both completely before forming a new theory.

## Operator screenshots retained

The user's ephemeral screenshots were copied into the decisive evidence root:

```text
operator-app-smb-health-no-owned-shares.png
  a1452627faf62cc183c2dfd77fcef7948b38da16c7a468c2ec7aea7614ad3548

operator-windows-setup-failed.png
  b11ee6bfcfd4eee3549adfe61ee9fe7bb2e97d2797ee598af5a759da9b18f9ef

operator-windows-setup-panther-error.png
  4cf380912dbc994677b2a60831a66a09456811995ee28a292c1c7cb169d75b96
```

The QMP capture directory also contains 15-second VM screenshots from PXE menu through the final failure.

## Separate high-priority SMB observability defect

During the active protected SMB transaction, the app's Server screen displayed:

```text
Windows SMB
The daemon ledger reports no owned SMB shares.
```

The retained service journal confirms that the app marked `kind=smb` as `lifecycle=stopped` from server startup:

```text
activeGeneration=<generation>
kind=smb
lifecycle=stopped
healthEvidence=The daemon ledger reports no owned SMB shares.
```

This status was false or incomplete. In the same run:

- the helper acquired the native SMB service lease at 06:26:05 local time;
- the protected share passed encrypted app-attributed verification;
- WinPE mapped and read it;
- TCP 445 and broker TCP 9091 passed the runner's health checks every 10 seconds;
- the helper did not release its SMB lease until bounded cleanup at 06:38:52 local time.

Therefore, the share did not disappear before the Windows failure. The UI/service-model defect is not yet proved to cause `0x8007003A`, but it means the app's own service snapshot and `/healthz` do not represent the protected SMB transaction. The runner currently compensates only with TCP port probes. Fix the ownership/health model and add tests so Q2 cannot display Server Online while its Windows SMB card says stopped.

Relevant retained files:

```text
app-service-events-service_event.tail
service-events-service_event.tail
smb-helper-complete.log
runtime-health.log
healthz.json
```

## Lead source files

The Build 91 bootstrap is generated in:

```text
Sources/PXEServiceKit/WindowsInstallSessionManager.swift
```

At baseline `d3bb0bb`, the critical lines are around 776–810:

```swift
set "PXE_SOURCE_ROOT=\\server\share"
set "PXE_INSTALL_IMAGE=%PXE_SOURCE_ROOT%\sources\install.wim"
start "" /wait X:\setup.exe /installfrom %PXE_INSTALL_IMAGE% ...
```

Tests that currently prove only generated text are in:

```text
Tests/PXEServiceKitTests/WindowsInstallTests.swift
Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift
```

Protected publication and lifecycle code:

```text
Sources/PXEServiceKit/PrivilegedWindowsSMBPublicationSnapshot.swift
Sources/PXEServiceKit/PrivilegedWindowsSMBSessionCoordinator.swift
Sources/PXEServiceKit/WindowsSMBSessionAdmission.swift
Sources/PXEServiceKit/MacOSWindowsSMBSessionACL.swift
Sources/PXEServiceKit/WindowsSMBCredentialBroker.swift
Sources/PXEStudioApp/PrivilegedWindowsSMBSessionAdmissionProvider.swift
```

Service health/UI code:

```text
Sources/PXEServiceKit/DaemonServiceRuntime.swift
Sources/PXEServiceKit/ServiceControlFacade.swift
Sources/PXEStudioApp/StudioNetworkServicesView.swift
Sources/PXEStudioApp/StudioModels.swift
```

Transaction enforcement:

```text
Scripts/run-q0-product-transaction.sh
Scripts/run-pass07-windows-attended-smb-build91.sh
Scripts/run-pass07-windows-unattended-smb-build91.sh
Scripts/run.sh
Scripts/run-unattended.sh
```

## Investigation plan before Build 92

Do not begin with another full live install. First turn the newly proved boundary into a controlled diagnostic.

### 1. Explain why Setup chooses `Z:` for media layout

Inspect Windows Setup behavior and the generated batch. Determine whether Setup:

- maps the UNC install-file identity back to an existing drive letter;
- infers the media root from the authenticated `Z:` connection;
- uses a retained source/media registry or environment value;
- requires the complete source tree that contains `install.wim`, regardless of where `setup.exe` runs;
- or receives `Z:` through another launch-context detail.

A simple `cd /d X:\` is worth a controlled test but is not yet a sufficient theory. A child process cannot change its parent's working directory, and the batch normally starts on `X:`; Setup may be deliberately resolving the UNC to the existing mapped drive.

### 2. Reproduce the failing primitive in WinPE

Create a diagnostic candidate that performs bounded, non-secret operations after protected mapping and before Setup:

- record current drive and current directory;
- record `net use` mappings without credentials;
- enumerate `Z:\Boot`, `Z:\Efi`, and `Z:\Sources` independently;
- recursively enumerate `Z:\Sources` and retain the exact first path/API failure;
- query file attributes and sizes;
- open/read representative small files and `install.wim` at the beginning, middle, and end;
- compare mapped-drive operations with the exact UNC path;
- record Win32 error codes immediately after each operation;
- retain diagnostics on the target disk as the current bootstrap already does.

The goal is to learn whether the failing operation is directory enumeration, metadata/attribute access, path canonicalization, or content I/O. Setup fails at `Calculating size ... [Sources]`, before image deployment, so do not assume a bulk WIM read is the first failing primitive.

### 3. Test source-layout identity without weakening protection

Controlled variants may include:

- authenticate and verify `Z:`, then maintain a deviceless UNC SMB session while removing only the drive-letter mapping before Setup;
- provide the local WinPE media tree as Setup's media layout while keeping only `install.wim` on protected UNC;
- stage the comparatively small non-WIM Setup media locally and keep the 4.3GB WIM protected and remote;
- explicitly isolate whether UNC and mapped-drive enumeration behave differently against the same one-time share.

Any variant must preserve signed/encrypted SMB3, one-time credentials, read-only publication, and no credentials in scripts, argv, logs, screenshots, or evidence.

Do not silently abandon the Q2 requirement that the authenticated source maps successfully to `Z:`. A diagnostic may unmap it after proving mapping/read access if that is necessary to determine Setup behavior, but the final design and completion evidence must document the exact lifecycle and security rationale.

### 4. Isolate macOS SMB server compatibility

The HRESULT is a network-response error. Use controlled comparison and research to determine whether macOS `smbd` fails an operation used by Setup's media-layout walker:

- inspect macOS unified SMB/server logs around 06:36:13 local time in the decisive run;
- add bounded server-side logging around share publication and lease state;
- if useful, compare the same snapshot through a known-compatible Windows or Samba SMB3 server without changing the production design;
- use a WinPE diagnostic utility or ETW trace to identify the exact Win32 file API and path;
- capture network metadata if useful, while remembering SMB3 payloads are encrypted and credentials/keys must not enter evidence.

Do not broadly disable signing, encryption, read-only mode, ACL confinement, or one-time admission to make the symptom disappear.

### 5. Fix SMB service observability

Bind the protected transaction share/lease into the app's service snapshot. At minimum, the UI and health contract must distinguish:

- native SMB daemon availability;
- a PXEase-owned protected share/lease;
- credential-broker availability;
- verified signed/encrypted session readiness;
- stopped/revoked state after cleanup.

Add a regression test that would fail on the Build 91 contradiction: WinPE-ready protected SMB must not coexist with an app snapshot that says `no owned SMB shares`.

## What not to redo

- Do not rerun Build 90 or Build 91 unchanged.
- Do not return to Build 70 POSIX symlink staging; macOS server-local symlink targets become unusable Windows reparse paths.
- Do not return to the Build 73 direct UDF publication that stalled during file-content I/O.
- Do not use guest SMB.
- Do not put credentials in scripts, arguments, logs, evidence, or source control.
- Do not remove the app-first, exact-online, or 240-second gates.
- Do not start server components manually.
- Do not run unattended before attended passes.
- Do not treat a port-only health check as proof that the protected share is represented correctly in app state.
- Do not build Gemma/TJX or perform an unrelated broad LLM/refactor effort as part of this Q2 fix.
- Do not delete Build 90/91 packages or evidence until the root cause is fixed and both Q2 lanes pass.

## Privileged Terminal handoff

An idle root shell remains open in macOS Terminal for the next task. At handoff time:

```text
Terminal window id: 1321
outer Terminal tty: /dev/ttys002
sudo child pty:     /dev/ttys003
root shell:         sudo -s
```

The live transaction was interrupted through that Terminal and completed cleanup. Leave the root shell open. Re-resolve the window, tty, foreground process group, and prompt before sending commands because IDs can change if Terminal is reopened.

The user does not want to type package installation or qualification commands. When a new immutable package is ready, issue the install from the root Terminal, monitor it to completion, verify receipt/app/hash/signature, and then perform the complete transaction from the same controlled root workflow.

Do not reuse the root Terminal while a qualification script owns its foreground process group.

## Build and installation standard

For Build 92 or later:

1. Make one evidence-backed source change, plus regression coverage.
2. Run focused tests.
3. Run the full Swift test matrix and repository checks proportionate to the change.
4. Parse every changed shell script.
5. Build one immutable whole package with a new build number and timestamp.
6. Verify package payload, runtime manifest, licences, universal architectures, and signatures.
7. Stop any old app/server transaction cleanly.
8. Install the whole package from the privileged Terminal.
9. Verify the exact receipt, installed Build, hashes, and helper state.
10. Run one attended transaction in the non-negotiable order.

Old local packages may be cleaned only after Q2 closes and the decisive evidence/builds are no longer needed. Do not delete broadly by glob or remove retained evidence.

## Attended success criteria

The next attended run is not a pass merely because Setup launches. It must prove:

1. Exact transaction order and monotonic 240-second hold.
2. Protected token redeemed exactly once.
3. Signed and encrypted SMB3, read-only share, broker ready.
4. App health/UI truthfully reports the protected SMB state.
5. `Z:` mapping and required source reads pass.
6. Middle image/index 2 is selected or enforced.
7. Setup passes the former 5% `MediaLayout` boundary.
8. Windows image deployment progresses and completes.
9. VM reboots from the 100GB local disk without re-consuming PXE admission.
10. Windows reaches the expected post-install/OOBE state.
11. Evidence and cleanup pass with no transaction-owned account/share/process/mount left behind.

## Unattended success criteria

Only after attended passes, run the Build-matched unattended launcher with profile:

```text
B0094EF6-69D2-4752-9A4B-FA7384A942F9
```

It must use the same 100GB disk, 20GB RAM, TPM/UEFI configuration, protected source, transaction order, online hold, truthful SMB health, and cleanup. It must complete without operator clicks and select the intended IoT Enterprise LTSC image deterministically.

## Evidence files to read first

Read these in this order:

```text
/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-attended-smb-build91-20260829T052415Z/
  transaction-events.log
  app-order-pre-qemu.json
  transaction-order-pre-qemu.json
  capture-app.log
  smb-helper-pre-qemu.log
  smb-helper-complete.log
  runtime-health.log
  app-service-events-service_event.tail
  service-events-service_event.tail
  cleanup.txt
  post-stop-topology.txt
  qemu-effective-argv.json
  windows-setup-diagnostics/X-WindowsBT-setuperr.log
  windows-setup-diagnostics/X-WindowsBT-setupact.log
  windows-setup-diagnostics/PXEaseSetupExitCode.txt
  operator-app-smb-health-no-owned-shares.png
  operator-windows-setup-panther-error.png
```

Treat the evidence as read-only. The 100GB `install-disk.img` is sparse and retained; do not copy or convert it casually.

## Final project closure after both lanes pass

Once attended and unattended are genuinely green:

- update Q2 engineering/status documents with exact evidence roots and immutable hashes;
- update the README with a clear product overview, supported flows, security model, install/run instructions, and current limitations;
- verify all bundled third-party notices and corresponding-source obligations;
- remove obsolete generated packages and ignored clutter carefully while preserving decisive evidence;
- run final tests and repository hygiene checks;
- commit focused changes with clear messages;
- push `master` to `origin` and verify the remote commit;
- report Q2 closed only with links to the exact retained proof.

Until both live lanes satisfy these requirements, Q2 remains open.

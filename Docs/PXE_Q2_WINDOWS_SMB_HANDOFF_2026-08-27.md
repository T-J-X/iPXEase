# PXE Studio Q2 Protected Windows SMB — Continuation Handoff

**Prepared:** 2026-08-27 (Europe/London)

**Repository:** /Users/terry/Documents/PXE

**Authoritative pushed baseline:** d8e3fd4641999683de343d52721bc2a469589f22

**Branch:** master

**Remote:** https://github.com/T-J-X/PXE

**Q2 status:** Not passed

Paste this entire document into the next chat. Continue from the existing work; do not restart the investigation or revive superseded workarounds.

## Mission

Finish Q2 by making both attended and unattended Windows installations work through the protected, one-time authenticated SMB source. The authenticated share maps to Z: in WinPE. Mapping is already proven and is not the current failure.

Use all relevant installed skills, tools, MCP servers, local evidence, source inspection, protocol research, and controlled reverse engineering. Keep claims tied to retained evidence. Do not claim Q2 success until both live lanes finish and retain their required evidence.

## User's non-negotiable transaction order

The previous orchestration did not literally obey this order. Refactor it before another qualification run.

One-time package verification, installation, and helper restart may happen as prerequisites. Once the actual qualification transaction begins, the order must be:

1. Launch exactly one PXE Studio app as the active console user. Do this immediately; do not run the outer phase-0 preflight or long integrity sweeps between helper restart and app launch.
2. Wait for the app to be genuinely ready:
   - Require exactly one transaction-owned app process.
   - Require the explicit **catalog-ready** marker.
   - Then allow the configured 90-second app startup stabilization to complete.
   - Require **startup-stabilization-complete seconds=90**.
3. Run preflight while the server is still offline.
   - Run the outer evidence preflight only after app launch/readiness, not before app launch.
   - Run the in-app diagnostics.
   - Require **preflight-complete state=passed checks=10**.
4. Start the server through the app's ordinary privileged capture path.
   - The app must emit **preflight-approved server-start-begin**.
   - Do not manually launch PXEHTTPServer, dnsmasq, smbd, the broker, or a second app.
5. Let server preparation finish. This includes:
   - APFS Windows-media snapshot.
   - One-time SMB role-account activation.
   - Read-only encrypted SMB share activation.
   - The helper's internal 90-second SMB-share stabilization.
   - Authenticated loopback verification.
   - Credential-broker activation.
   - HTTP, TFTP, ProxyDHCP, SMB, and broker readiness.
6. Require the explicit **service-started phase=online** marker and verify every required boundary:
   - HTTP health and exact boot menu on TCP 9090.
   - ProxyDHCP on UDP 4011.
   - mini-TFTP on UDP 69.
   - SMB on TCP 445.
   - credential broker on TCP 9091.
   - exact profile remains present.
7. At that exact healthy point, record a monotonic start time and wait four minutes: 240 seconds.
   - No QEMU.
   - No client image request.
   - No second app or server.
   - No publication mutation or restart.
   - Only read-only liveness checks are permitted.
   - Any boundary loss fails closed and prevents QEMU.
   - Use a monotonic deadline. Do not use 240 iterations of health checks plus sleep, because that waits longer than 240 seconds by the accumulated command overhead.
8. At the 240-second deadline, perform one final health check, retain the remaining pre-QEMU evidence, and only then launch exactly one QEMU client.

The four-minute timer does not begin at app launch, preflight, **server-start-begin**, APFS-copy completion, or SMB-share activation. It begins only after **service-started** and the complete server boundary are healthy.

If server preparation fails before **service-started**, do not wait four minutes and do not launch QEMU. Capture the failure and clean up.

## Current orchestration defects that must be corrected

The source at baseline d8e3fd4 does not fully implement the operator order:

1. Scripts/run-pass07-windows-attended-smb-build74.sh performs receipt, executable hash, code-sign, runtime-manifest, and firmware checks before it delegates to the transaction runner, so the app does not open immediately.
2. Scripts/run-q0-product-transaction.sh calls:

   ~~~text
   run-phase0-evidence.sh ... preflight
   ~~~

   before the **launchctl asuser** app launch. This is the exact ordering error the user has repeatedly identified.
3. Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift currently enforces the wrong relationship:

   ~~~text
   phase0Complete < appLaunch
   ~~~

   The test must be changed to enforce app launch/readiness before phase-0 preflight, then preflight before server start.
4. The current server-online gate loops 240 times and performs commands before each one-second sleep. It is at least 240 seconds plus accumulated overhead, not an exact monotonic four-minute deadline.

Implement an explicit two-phase launch/readiness handshake if necessary so the outer preflight can run after the app is ready but before the app begins server start. Do not merely reorder comments or tests. The runtime event order must prove the contract.

## Exact unresolved technical failure

Do not rerun Build 74 unchanged. It will reach the same deterministic fail-closed boundary before **service-started**.

Retained evidence:

~~~text
/Users/terry/Documents/PXE-Evidence/2026-08-26/
  pass07-windows-attended-smb-build74-20260826T215538Z
~~~

Important evidence files:

- capture-app.log
- launcher.stderr.log
- cleanup.txt
- preflight/manifest.txt
- post-stop-topology.txt

The app sequence in that run was:

~~~text
launch-request
initial-phase=offline
catalog-ready
startup-stabilization-begin seconds=90
startup-stabilization-complete seconds=90
preflight-begin phase=offline
preflight-complete state=passed checks=10
smb-profile-token-consumed
preflight-approved server-start-begin
service-start-failed=Windows SMB preparation failed during authenticated boot/BCD read
~~~

The decisive helper events were:

~~~text
private APFS Windows SMB publication snapshot started
Windows SMB APFS snapshot planned entries=1062 bytes=5139192405
Windows SMB APFS snapshot completed entries=1062 bytes=5139192405
SMB worker credential activated for one transaction
native SMB service lease acquired startedByPXEase=false
APFS snapshot SMB share stabilization started seconds=90
APFS snapshot SMB share stabilization completed
negotiated SMB security verified smb2Or3=true signing=true encryption=true
authenticated SMB Setup topology verified
authenticated boot/BCD read failed operation=open errno=1
~~~

The exact failure is **EPERM** from opening boot/bcd through the authenticated NetFS SMB verification mount. It is not an authentication failure, not a Z: mapping failure, and not evidence that four minutes was skipped after a successful server start: the server never reached **service-started**, so the four-minute gate could not legally begin.

QEMU was never launched. Cleanup rotated the credential, removed the owned share and APFS snapshot, restored the pre-existing smbd state, created no new surviving SMB role account, and recorded:

~~~text
transaction-cleanup-result: PASS
~~~

Recover the unified helper log with:

~~~sh
/usr/bin/log show --style compact \
  --start '2026-08-26 22:57:00' \
  --end '2026-08-26 23:00:30' \
  --predicate 'subsystem == "dev.pxestudio.smb"'
~~~

## Most likely next technical fix

The failing implementation is in:

~~~text
Sources/PXEServiceKit/WindowsSMBSessionAdmission.swift
MacOSLocalWindowsSMBSessionAdmissionProvider.verifyBootBCDRead
~~~

It currently calls:

~~~swift
open(bootBCD.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
~~~

The leading hypothesis is that the macOS SMB/NetFS client rejects **O_NOFOLLOW** on this mounted regular file with EPERM. This is a hypothesis, not yet proven. The topology validator immediately before this call successfully lstat'd the same Setup tree, and the APFS source copy is locally readable.

Use a controlled A/B diagnostic before broadening ACLs or changing publication again:

1. On the same authenticated verification mount, capture lstat metadata for boot/bcd without secrets.
2. Attempt a one-byte read with O_RDONLY | O_CLOEXEC.
3. Attempt the same read with O_RDONLY | O_CLOEXEC | O_NOFOLLOW.
4. Record the exact errno for open, read, and close separately.
5. fstat the successfully opened descriptor and require a non-empty regular file.
6. Compare the small BCD read with another ordinary small file to determine whether the failure is path-specific or applies to all content.
7. Retain smbutil statshares evidence showing SMB2/3, signing, and encryption.

If only **O_NOFOLLOW** fails, preserve symlink safety by:

- lstat'ing the immutable read-only SMB path first and rejecting links/non-regular objects;
- opening without O_NOFOLLOW;
- immediately fstat'ing the descriptor and requiring a non-empty regular file;
- comparing stable metadata where the SMB filesystem supplies it;
- relying on the already sealed, root-owned, read-only APFS snapshot and read-only share to prevent path mutation during verification;
- still performing the real one-byte content read.

Do not simply remove the BCD read gate. Do not bypass the failure to force QEMU to start.

If plain O_RDONLY also returns EPERM, investigate in this order:

1. Exact generated-UUID ACL installed on the APFS session root.
2. SMB worker identity mapping and permissions observed by smbd.
3. Root, child-directory, and file modes in the APFS snapshot.
4. Share read-only/encryption options.
5. NetFS mount flags and mount ownership.
6. Whether all files fail or only boot/bcd.

Do not grant broad traversal ACLs across Terry's home or Library. Build 74 intentionally confines one ACL to the private session root.

## What has already been disproved

Do not spend another cycle on these:

- Z: mapping is not the current defect. Historical WinPE evidence showed **PXEase authenticated SMB source mapped to Z:**.
- The Build 70 POSIX-symlink staging tree is invalid. macOS smbd exposes those links as Windows reparse points containing server-local macOS paths.
- fsutil SymlinkEvaluation and mklink /J cannot translate those paths and must not return.
- Build 73 direct UDF publication negotiated protected SMB3 but stalled during file-content I/O.
- Waiting longer before QEMU cannot fix a verifier EPERM that occurs before **service-started**.
- Do not switch back to guest SMB or place credentials in scripts, arguments, logs, or evidence.

Build 74's private APFS real-file publication is still the strongest proven publication design:

- 1,062 entries.
- 5,139,192,405 logical bytes.
- install.wim size 4,332,322,774 bytes.
- no links or special files.
- files sealed 0444.
- child directories sealed 0555.
- private share root 0700.
- encrypted, guest-disabled, read-only share.

## Build and toolchain baseline

Use this exact Xcode installation:

~~~text
/Applications/Xcode-beta 2.app
/Applications/Xcode-beta 2.app/Contents/Developer
~~~

Version:

~~~text
Xcode 27.0 beta 6
Build 27A5252f
Apple Swift 6.4
SDK build 26A5419a
~~~

Do not silently fall back to /Applications/Xcode-beta.app.

The installed Xcode skills were updated from:

~~~text
https://github.com/mariusfanu/xcode-skills
commit eac75420373906011b1768b4548ec56318fa48e6
~~~

Local backup:

~~~text
/Users/terry/.codex/skill-backups/xcode-skills-before-beta6-2026-08-26
~~~

Build 74 package retained locally:

~~~text
/Users/terry/Documents/PXE/dist/pass07-smb-ntlm-fix/
  PXEStudio-local-helper-0.1.0-74-20260826T205949Z.pkg
~~~

Package SHA-256:

~~~text
e1a305894e13a5f4792d8b1849805a503acdae876c54a95bcfe3300278a5f799
~~~

The current installed receipt and app are Build 74. A real fix must be a new immutable build/package, expected to be Build 75 or later. Do not mutate and reuse the Build 74 identity or hash.

## Current repository state

Authoritative implementation commit:

~~~text
d8e3fd4641999683de343d52721bc2a469589f22
fix(smb): publish Windows media from APFS snapshots
~~~

At handoff preparation, master matched origin/master before this handoff file was added.

Primary implementation files:

- Sources/PXEServiceKit/PrivilegedWindowsSMBPublicationSnapshot.swift
- Sources/PXEServiceKit/PrivilegedWindowsSMBSessionCoordinator.swift
- Sources/PXEServiceKit/WindowsSMBSessionAdmission.swift
- Sources/PXEServiceKit/MacOSWindowsSMBSessionACL.swift
- Sources/PXEServiceKit/PrivilegedWindowsSMBSourceValidation.swift
- Sources/PXEStudioApp/StudioAppModel.swift
- Scripts/run-q0-product-transaction.sh
- Scripts/run-pass07-windows-attended-smb-build74.sh
- Scripts/run-pass07-windows-unattended-smb-build74.sh
- Scripts/run.sh
- Scripts/run-unattended.sh
- Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift
- Tests/PXEServiceKitTests/PrivilegedWindowsSMBSourceValidationTests.swift

Engineering records:

- Docs/PXE_Q2_WINDOWS_SMB_ENGINEERING_REPORT_2026-08-26.md
- Docs/PXE_Q2_WINDOWS_SMB_ENGINEERING_RESOLUTION_2026-08-26.md

Automated verification completed before the live Build 74 attempt:

- complete repository matrix: 931/931 passed;
- Build 74 release lifecycle tooling: 25/25 passed;
- exact full LTSC APFS snapshot test passed;
- Build 74 shell entry points parsed;
- package payload, code signing, architectures, hashes, and runtime manifest were independently checked.

Those tests did not reproduce the live NetFS O_NOFOLLOW/EPERM behavior and currently enforce one wrong ordering relationship. Add regression coverage; do not treat the old green matrix as proof of Q2.

## Host and transaction bindings

~~~text
Interface: en7
Server address: 192.168.68.107
HTTP: TCP 9090
Credential broker: TCP 9091
SMB: TCP 445
ProxyDHCP: UDP 4011
TFTP: UDP 69
QEMU client MAC: 52:54:00:60:0A:55
Windows image: B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B
Attended profile: C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C
Unattended profile: B0094EF6-69D2-4752-9A4B-FA7384A942F9
App: /Applications/PXE Studio.app
QEMU: /opt/homebrew/bin/qemu-system-x86_64
~~~

There may be pre-existing role-account state. Never delete an account merely because its name starts with _pxesmb. Compare the before/after baseline and remove only exact transaction-owned state.

## Live-run command after a new build is ready

The operator may be remote and able to type only one Terminal command. The intended attended entry point, when already in /Users/terry/Documents/PXE, is:

~~~sh
sudo ./Scripts/run.sh
~~~

The script must own the complete ordered transaction. Do not ask the operator to open another app, start another server, or launch QEMU separately.

Before running it:

- update run.sh and the Build-specific attended runner to the new immutable package/build/hashes;
- parse all changed shell scripts;
- verify the exact installed receipt/app;
- confirm no duplicate app, server transaction, or QEMU exists;
- confirm the runner itself now enforces the required event order and monotonic 240-second gate.

Run attended first. Do not run unattended until attended reaches Setup through ordinary files on Z:, completes installation/reboot, and retains passing cleanup/evidence.

## Expected live markers in strict order

~~~text
launch-request
catalog-ready
startup-stabilization-begin seconds=90
startup-stabilization-complete seconds=90
phase0-preflight-begin
phase0-preflight-complete
preflight-begin phase=offline
preflight-complete state=passed checks=10
preflight-approved server-start-begin
private APFS Windows SMB publication snapshot completed
APFS snapshot SMB share stabilization started seconds=90
APFS snapshot SMB share stabilization completed
negotiated SMB security verified smb2Or3=true signing=true encryption=true
authenticated SMB Setup topology verified
authenticated boot/BCD one-byte read verified
authenticated SMB read-only write rejection verified
server-start-complete phase=online
service-started phase=online
server-readiness-complete
server-online-stabilization-wait seconds=240
server-online-stabilization-complete seconds=240
Starting bounded QEMU client
~~~

The outer phase-0 markers may use different wording after the refactor, but they must occur after app readiness and before server start. Add timestamps or monotonic offsets to the retained event log so the sequence and exact 240-second boundary can be audited.

## Stop conditions

Fail closed and do not start QEMU if any of these occur:

- no authoritative catalog;
- app has not completed its 90-second startup gate;
- any preflight failure;
- more than one app or QEMU process;
- BCD cannot be opened and read through authenticated SMB;
- SMB is not signed and encrypted;
- write probe succeeds;
- service-started is absent;
- any required listener or exact menu/profile disappears during the 240-second gate;
- the app exits during the gate;
- cleanup cannot prove no new account/share/process survives.

Do not repeatedly rerun a known-failing build. Capture one decisive run, diagnose it, patch it, rebuild immutably, test, then run once.

## Definition of Q2 complete

Attended and unattended must each prove:

1. Correct app-first/preflight/server/four-minute/QEMU event order.
2. Protected one-time credential redemption.
3. Signed and encrypted SMB3.
4. Z: maps successfully.
5. Z: contains ordinary files/directories, not SYMLINK or reparse targets to macOS paths.
6. setup.exe, boot/bcd, and sources/install.wim are readable.
7. Windows Setup launches and proceeds through install/reboot.
8. Required evidence is retained.
9. Cleanup passes and restores prior system state.

Until both lanes satisfy all nine points, report Q2 as open.

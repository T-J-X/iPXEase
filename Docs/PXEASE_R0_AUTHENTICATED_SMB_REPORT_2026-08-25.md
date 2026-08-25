# PXEase R0 authenticated SMB report

**Report date:** 2026-08-25  
**Scope:** Pass 06 preparation through the current Pass 07 SMB work  
**Candidate:** Build 56, package `PXEStudio-local-helper-0.1.0-56-20260824T154604Z.pkg`  
**Current disposition:** `Q2 OPEN / HUMAN_GATE` — the authenticated-SMB rows have not yet produced a complete Q2 pass. Build 56 contains the latest role-account fix, but it still needs one fresh live transaction before it can be called proven.

## Executive summary

The first two Pass 07 Windows transactions used the local iPXE/HTTP source path and were useful installation results. The attended and unattended local Windows runs reached installation and were user-confirmed as installed. They do **not** prove authenticated SMB Q2 because they did not exercise the Windows SMB source, protected credential handoff, or authenticated source read.

The SMB work has progressed through several distinct gates:

1. The initial SMB provider gate was deliberately fail-closed because no qualified SMB2/3 credential and ACL provider was available.
2. The native macOS SMB service, temporary role account, session ACL, opaque read-only share, one-time broker, WinPE bootstrap, and transaction cleanup path were implemented and wired together.
3. Several runs then reached the real PXE path: ProxyDHCP/TFTP, iPXE, HTTP, wimboot, `boot.wim`, `install.bat`, and the WinPE bootstrap. Those runs did not retain a complete authoritative proof of the subsequent SMB read and Windows Setup transaction.
4. Operator observations exposed protected-broker, source-binding, and Windows status-86 mapping failures. The source-binding and broker paths were hardened across Builds 52–54.
5. The latest measured failure, in Build 55, was earlier and more specific: the root helper could not create or reset the product-owned SMB worker password because `sysadminctl` required a secure-token unlock. That is a macOS account-management failure, not proof that the network password was wrong.
6. Build 56 replaces that blocked `sysadminctl` password path with the native `dscl` password operation and verifies that OpenDirectory contains a `ShadowHash` authentication authority. The package is built and validated, but no Build 56 live SMB transaction has yet been run.

Therefore the honest state is:

- local Windows installation dimension: demonstrated separately;
- authenticated SMB service preparation: implemented and repeatedly exercised through multiple stages;
- authenticated SMB Windows install: **not yet proven**;
- unattended SMB row: **not yet run**;
- Q2: remains open until a fresh attended SMB row and a fresh unattended SMB row retain all required evidence and cleanup.

## The fixed identities used for the SMB attempts

| Item | Value |
|---|---|
| Windows ISO | `/Users/terry/Documents/ISOS/en-us_windows_11_iot_enterprise_ltsc_2024_x64_dvd_f6b14814.iso` |
| ISO SHA-256 | `4f59662a96fc1da48c1b415d6c369d08af55ddd64e8f1c84e0166d9e50405d7a` |
| Image UUID | `B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B` |
| SMB attended profile UUID | `C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C` |
| Firmware | `uefiX64` / UEFI |
| Network interface | `en7` |
| PXEase address | `192.168.68.107` |
| HTTP port | `9090` |
| PXE mode | ProxyDHCP only; the router remains DHCP authority |
| QEMU | `/opt/homebrew/bin/qemu-system-x86_64` |
| QEMU SHA-256 | `27ff429fffac522097bfb5cc02620f726d2aeaaac04019bc10c906fd64e5360b` |
| OVMF code SHA-256 | `b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d` |
| OVMF VARS template SHA-256 | `5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e` |
| Per-run memory | 20,480 MiB |
| Per-run disk | 61,440 MiB |
| Per-run CPU | 4 vCPUs in the recorded SMB launches |
| Per-run bound | 14,400 seconds |
| Attended presentation | QEMU Cocoa with VGA/std graphics |
| Evidence | Fresh unique root, MAC, token, capture identity, and transaction identity per run |

The same image and attended SMB profile were intentionally reused as catalog identities. The transaction MAC, one-time token, capture identity, and evidence root were changed for each run. The product profile UUID and image UUID are not themselves secrets and must remain stable for profile/image binding.

## Why SMB was required for Q2

The local iPXE/HTTP Windows runs prove that PXEase can publish the selected image's boot assets, start WinPE/Setup, and complete a local installation. They do not prove that a client can securely consume the Windows source from a network share.

The SMB rows exist to prove a different, stronger network-source dimension:

```text
PXE client
  -> DHCP lease from the router + PXEase ProxyDHCP response
  -> TFTP NBP
  -> iPXE script over HTTP
  -> wimboot + WinPE boot.wim
  -> protected one-time credential handoff
  -> authenticated SMB2/3 read-only Windows source
  -> BCD/read verification in WinPE
  -> Windows Setup
  -> install/reboot outcome
  -> lease, ACL, share, broker, account, process, and network cleanup
```

An ISO/local-source installation cannot substitute for the authenticated SMB read in that chain. SMB is useful when the Windows source should remain server-side, when the client should not receive a reusable credential, and when the operator needs auditable read-only/session-scoped access. It is not necessary for every normal local installation; it is necessary here because Q2 was defined to qualify that network-source path.

## End-to-end implementation and wiring

### 1. Profile and token admission

The profile editor stores the Windows source mode separately from Windows Setup options. An authenticated profile selects `Provider-managed authenticated SMB`; local source profiles select `SMB not required / local source`. The Windows local account (`Admin`) is independent of the SMB credential.

`Sources/PXEStudioApp/StudioWindowsSMBProfileTokenStore.swift` owns the app-session capability:

- creates a fresh random 32-byte token for authenticated Windows SMB profiles when the app session is reconciled;
- keeps the secret in memory only;
- displays only a short fingerprint;
- regenerates and invalidates the previous token on request;
- consumes a token once for a transaction;
- drops all tokens on app close/lifecycle termination;
- never writes the SMB password or token into a profile, answer file, boot asset, or log.

`Sources/PXEStudioApp/PrivilegedWindowsSMBSessionAdmissionProvider.swift` passes the exact profile/session payload to the privileged helper using the app/helper IPC boundary. The helper revalidates the profile, image, source mode, token, and path rather than trusting the UI.

### 2. Root-owned session coordinator

`Sources/PXEServiceKit/PrivilegedWindowsSMBSessionCoordinator.swift` is the root-owned transaction coordinator. It:

- allows one active SMB session at a time;
- verifies the source is under the owner data root and rejects symlink/path traversal;
- stages the source into a transaction-specific run location;
- revalidates the exact Windows image and its boot assets;
- creates a reservation and opaque temporary share name;
- asks the provider to admit the session and install the ACL;
- activates the share only after reservation and ACL checks pass;
- acquires/verifies the native macOS `smbd` lease;
- creates the protected WinPE credential handoff;
- schedules expiry and executes reverse-order cleanup.

`Sources/PXEServiceKit/WindowsSMBSessionAdmission.swift` defines the fail-closed requirements:

- SMB2/3 only;
- read-only source access;
- guest disabled;
- per-session ACL;
- one-time credential;
- signing required;
- encryption required.

### 3. Native macOS SMB service

`Sources/PXEServiceKit/MacOSSMBServiceController.swift` does not run a substitute SMB daemon. It controls Apple's native `/System/Library/LaunchDaemons/com.apple.smbd.plist` using `/bin/launchctl` and records the exact before-state.

The lease path verifies:

- guest access is disabled;
- the service is loaded only when needed;
- TCP 445 is reachable on loopback and the selected LAN address;
- the active share is the transaction-owned share;
- negotiated security satisfies the SMB requirements.

On release it restores the original loaded/disabled state. The retained cleanup records repeatedly show `smbd-state-restored: PASS`, `smbd-port-after: closed`, and no remaining owned processes for completed transactions.

### 4. Product-owned worker identity

`Sources/PXEServiceKit/MacOSWindowsSMBRoleAccount.swift` uses a stable hidden product-owned account:

- principal: `_pxesmbworker`;
- hidden/full name: `PXEase SMB Worker`;
- home: `/var/empty`;
- shell: `/usr/bin/false`;
- product group: `_pxestudio`;
- UID selected from the reserved product range 450–498;
- no interactive login purpose;
- random transaction password, never persisted in the profile or evidence.

The identity is retained so macOS account creation is not repeated on every run. The password is rotated for each transaction and rotated again on retirement; the generated value is discarded. Account deletion is not used because the helper's macOS account-management environment rejects deletion, so the safe cleanup model is to retain the locked product identity and remove its active authorization/ACL/share use.

### 5. Share and ACL

`Sources/PXEServiceKit/TemporarySMBShareManager.swift` creates a transaction-owned opaque share beneath the allowed root. It enforces read-only state, reservation/adoption/activation order, an ownership ledger, expiry, and removal.

`Sources/PXEServiceKit/MacOSWindowsSMBSessionACL.swift` uses native macOS extended ACL APIs. It grants the worker only the traversal/read-directory rights needed for the staged source, qualifies the grant by UUID, verifies the exact resulting ACL, and removes it in reverse order. Guest/no-password mode is not a qualifying path.

### 6. Protected credential broker

`Sources/PXEServiceKit/WindowsSMBCredentialBroker.swift` is the local NIO broker, normally on TCP `9091`. Its design is:

1. issue a random one-time handoff token;
2. bind the token to the transaction/session and client key;
3. accept the WinPE client's Curve25519 public key;
4. derive a session key with X25519/HKDF;
5. encrypt the principal, password, UNC, and binding data with ChaChaPoly;
6. require constant-time token comparison and valid AEAD associated data;
7. claim the token exactly once;
8. clear the in-memory password/token after a successful claim.

The protocol route is `/v1/windows-smb-handoff/<session UUID>`. The secret is not placed in the iPXE script, HTTP URL, BCD, WIM, answer file, or ordinary log output.

### 7. WinPE and PXE path

`Tools/WinPEBootstrap` is built and embedded as the product's WinPE bootstrap resource. The iPXE/wimboot route is:

- ProxyDHCP advertises the NBP while the router remains DHCP authority;
- mini-TFTP serves the selected EFI/iPXE payload;
- HTTP serves the exact profile script and image-bound assets;
- wimboot loads `boot.wim`, `boot.sdi`, `boot/bcd`, `install.bat`, and the bootstrap;
- the bootstrap obtains the protected one-time credential;
- WinPE maps the temporary authenticated SMB source read-only;
- it verifies BCD/source identity and enters Windows Setup;
- the transaction launcher supervises the services and retains serial/capture/evidence output.

The canonical paired launcher is `Scripts/run-q0-product-transaction.sh`. With `--capture-image`, it owns the paired capture app; a second capture app must not be started. The source mode for the SMB rows is `--source-mode authenticated-smb` and the profile/image identity must match the catalog.

## Work chronology

### Pass 06: preparation and deliberate block

Pass 06 installed and verified Build 15 and prepared the Windows profile/source policy and runner. The foundation attempt stopped after preflight with:

```text
preflight-complete state=passed checks=10
preflight-approved server-start-begin
service-start-failed=Windows Setup is unavailable because PXEase has no qualified SMB2/3 credential and ACL provider...
```

No QEMU, DHCP/ProxyDHCP, TFTP, HTTP, Windows menu, WinPE, SMB read, or Setup transaction followed. This was a correct Human Gate, not a failed Windows install.

### Pass 07 implementation milestones

The relevant source-history milestones were:

| Commit | Change |
|---|---|
| `b86dad1` | Added authenticated Windows SMB credential bootstrap support, broker, WinPE bootstrap, admission, coordinator, and build wiring |
| `999d5dc` | Updated project implementation/configuration around the SMB route |
| `675999d` | Hardened SMB cleanup and startup stabilization |
| `468f617` | Stabilized SMB capture and reused worker credentials |
| `5a510f1` | Hardened authenticated SMB Windows transaction verification |
| Build 52 | Source-identity/refactor work and cleanup of stale transaction state |
| Build 53 | SMB source-identity handoff fix |
| Build 54 | Runtime service supervisor/health handling |
| Build 55 | Native `sysadminctl` role-account password path; later shown to be blocked by secure token policy |
| Build 56 | Native `dscl` password path plus OpenDirectory `ShadowHash` verification |

The repository has other uncommitted Pass 07 work in the worktree. This report is evidence documentation only; it does not reset, discard, or rewrite those changes.

## Attempt ledger

The table below distinguishes an explicit failure from a run that started but did not retain enough evidence to call the install or Q2 result.

| Evidence root | Package/stage | What happened | Disposition |
|---|---|---|---|
| `2026-08-23/pass07-windows-attended-smb-20260823T221227Z` | Initial SMB route | Provider gate reported no qualified SMB2/3 credential and ACL provider. | Blocked before service/QEMU |
| `2026-08-23/pass07-windows-attended-smb-native31-20260823T235817Z` | Native admission | Token was refused because the authenticated SMB profile was absent from the current catalog snapshot. | Blocked by catalog/profile freshness |
| `2026-08-24/pass07-windows-attended-smb-native32-20260824T001731Z` | Native admission | Preflight passed 10 checks and consumed a token, then the old provider-qualified-worker gate rejected startup. | Blocked before service |
| `.../native33-20260824T004203Z` | Native admission | Same pre-provider qualification failure after the catalog/token boundary. | Blocked before service |
| `.../native34-20260824T012617Z` | Native account path | Failed during temporary role-account creation. | Blocked before source publication |
| `.../native35-20260824T014805Z` | Native loopback mount | Failed during authenticated SMB loopback mount. No Windows source was published. | Blocked before QEMU |
| `.../native36-20260824T022238Z` | Native admission | Provider qualification failure recurred. | Blocked before service |
| `.../native37-20260824T025208Z` | Native admission | Provider qualification failure recurred. | Blocked before service |
| `.../native39-20260824T032309Z` | Native admission | Provider qualification failure recurred. | Blocked before service |
| `.../native39-retry-20260824T032632Z` | Native admission | Provider qualification failure recurred on retry. | Blocked before service |
| `.../build40-20260824T035127Z` | Build 40 | Provider qualification/startup failed before a usable transaction. | Blocked before service |
| `.../build40-20260824T035257Z` | Build 40 retry | Same provider/startup gate remained. | Blocked before service |
| `.../build41-20260824T040457Z` | Build 41 | Service and QEMU started. PXE/iPXE/wimboot ran, but the serial path recorded an HTTP NBP response timeout. Cleanup passed. | Transport failure; no install/Q2 proof |
| `.../build42-20260824T044740Z` | Build 42 | Preflight failed because the required `dnsmasq` executable was absent at the runtime support path. | Blocked before service |
| `.../build43-20260824T045608Z` | Build 43 | Service/QEMU started and serial reached `ATTENDED_SMB`, HTTP assets, wimboot, `install.bat`, and the WinPE bootstrap. No authoritative final SMB-read/Setup/install result was retained. Cleanup passed. | Inconclusive; no Q2 pass |
| `.../build44-20260824T051823Z` | Build 44 | Same started PXE/wimboot stage; no complete SMB/Setup/install proof. Cleanup passed. | Inconclusive; no Q2 pass |
| `.../build45-20260824T053843Z` | Build 45 | Same started PXE/wimboot stage; no complete SMB/Setup/install proof. Cleanup passed. | Inconclusive; no Q2 pass |
| `.../build46-20260824T060419Z` | Build 46 | Same started PXE/wimboot stage; no complete SMB/Setup/install proof. Cleanup passed. | Inconclusive; no Q2 pass |
| `.../build47-20260824T065335Z` | Build 47 | Same started PXE/wimboot stage; no complete SMB/Setup/install proof. Cleanup passed. | Inconclusive; no Q2 pass |
| `.../build48-20260824T071318Z` | Build 48 | Preflight failed again because `dnsmasq` was unavailable at the recorded support path. | Blocked before service |
| `.../build49-20260824T073103Z` | Build 49 | Service/QEMU/PXE/wimboot reached the asset-delivery stage; no complete protected SMB/Setup/install proof. Cleanup passed. | Inconclusive; no Q2 pass |
| `.../build52-20260824T093456Z` | Build 52 | Service/QEMU started. Operator observed a protected handoff message that the credential payload named a different SMB source. The root did not retain a clean final cleanup record. | Source-binding/stale-state failure; no Q2 pass |
| `.../build53-20260824T102133Z` | Build 53 | Service/QEMU/PXE/wimboot reached the bootstrap stage; no complete protected SMB/Setup/install proof. Cleanup passed. | Inconclusive; no Q2 pass |
| `.../build54-20260824T142320Z` | Build 54 | Service/QEMU started; operator observed Windows network-provider status codes `[86, 86]` during authenticated mapping. Cleanup passed. | Credential/mapping failure; no Q2 pass |
| `.../build55-20260824T151843Z` | Build 55 | Failed during temporary role-account creation. | Explicit root-account failure |
| `.../build55-20260824T152917Z` | Build 55 retry | Failed at the same temporary role-account creation boundary. | Explicit root-account failure |

The abbreviated roots in the table use the full dated paths under `/Users/terry/Documents/PXE-Evidence/`. The complete root list and exact files remain on disk.

### What the started runs actually proved

For Builds 41, 43–47, 49, and 52–54, the evidence proves more than a menu screenshot but less than Q2:

- service ownership reached an online state;
- the QEMU client was created with fresh transaction identity;
- serial output reached the selected `ATTENDED_SMB` iPXE path;
- HTTP delivered the profile script and Windows boot assets;
- wimboot patched/started the Windows PE path in the retained serials;
- the runtime health monitor saw transaction services ready for the relevant interval;
- cleanup records for completed runs restored `smbd`, closed port 445, and removed transaction-owned state.

What is missing for those runs is the authoritative linked chain of protected credential claim, authenticated SMB2/3 read, BCD verification over that share, Windows Setup entry, exact install result, and final cleanup tied to that same successful installation.

## Operator-observed WinPE failures

These observations were supplied as screenshots during the runs. They supplement the evidence roots but are not treated as stronger than the serialized transaction logs.

### Protected broker unavailable

WinPE displayed:

```text
PXEase protected SMB handoff failed: the protected credential broker is unreachable
PXEase rejected or could not complete the protected one-time SMB handoff.
```

This means the WinPE bootstrap could not complete the broker boundary at that moment. It is not proof that the Windows source password was incorrect.

### Broker rejected the client handoff

Another run displayed:

```text
PXEase protected SMB handoff failed: the broker rejected this one-time client handoff
PXEase rejected or could not complete the protected one-time SMB handoff.
```

That is a token/session/client-binding or broker admission failure, and is why token use, session binding, source identity, and service readiness were tightened.

### Source identity mismatch

Another run displayed that the credential payload named a different SMB source. This was the source-binding failure addressed in the Build 53-era work. It protects against accidentally using a valid credential with the wrong transaction share.

### Windows status 86

WinPE also displayed:

```text
System error 86 has occurred.
The specified network password is not correct.
PXEase protected SMB handoff failed: authenticated SMB mapping was rejected.
```

The later form included Windows network-provider status codes `[86, 86]`. Windows status 86 is consistent with rejected credentials, but the protected handoff can also be wrong because of stale source/session identity, an account not accepting the password, or a broker/share mismatch. It must not be reduced to “the operator typed the wrong password” without a successful macOS account/share/broker trace.

## Build 55 root cause

Build 55 changed the worker password operation to:

```text
/usr/sbin/sysadminctl -resetPasswordFor <worker> -newPassword -
```

The transaction logs showed the failure at temporary role-account creation, before Windows source publication. A unified macOS log query captured the underlying cause:

```text
sysadminctl: Operation is not permitted without secure token unlock.
```

This happened in the privileged launchd/root-helper context. It is a macOS security-policy limitation of `sysadminctl`, not an SMB network reachability failure and not evidence that the Windows ISO was bad. The pre-existing product-owned worker records were also inspected; the relevant `_pxesmbworker` record lacked the `AuthenticationAuthority` state needed for a usable password-backed SMB login.

## Build 56 change

Build 56 changes only the failing local account-password mechanism and its verification boundary:

- invokes `/usr/bin/dscl` with `-passwd /Users/_pxesmbworker`;
- sends the generated password through the child process's stdin;
- zeroizes the in-memory password buffer after the operation;
- requires a successful child exit and rejects `DS Error:`/`Invalid Path` output;
- rereads the OpenDirectory record;
- requires an `AuthenticationAuthority` containing `ShadowHash` before proceeding to SMB;
- retains the same random-per-transaction password and no-password-persistence policy.

This is the appropriate macOS-native replacement for `sysadminctl` in a root helper because it avoids the secure-token unlock gate while producing the password hash authority used by the local SMB provider.

### Build 56 validation

| Check | Result |
|---|---|
| Focused `WindowsSMBNativePreparationTests` | 15 passed |
| Full `Scripts/check.sh` | 102 tests in 19 suites passed; SwiftPM, arm64/x86_64 Xcode build, Sparkle resolution passed |
| QEMU version | 11.1.0; executable hash bound above |
| OVMF code/VARS | Accepted hashes verified |
| Package | Created successfully |
| Package SHA-256 | `163a9f27f8e70a1a6165bbcb4ea3e09fa8dd3a7bd5aa1aab45db17d18a0cde99` |
| Package path | `/Users/terry/Documents/PXE/dist/pass07-smb-dscl-password/PXEStudio-local-helper-0.1.0-56-20260824T154604Z.pkg` |
| Live Build 56 attended SMB transaction | Pending operator run |
| Live Build 56 unattended SMB transaction | Pending operator run |

The package build emitted benign AppleDouble/BOM permission diagnostics while creating the archive; the build script classified them as nonfatal and completed the package. They are not the SMB runtime failure.

## Timing, stale state, and why the launcher waits

Several attempts were started while the app/helper services were still transitioning. This caused stale catalog/service observations and made it possible to consume a token or begin a transaction before all listeners were ready. The launcher now treats readiness as a state machine rather than a fixed blind sleep:

- catalog handshake/retry before using the profile/image;
- app startup stabilization in the launch log;
- preflight before service start;
- bounded server-readiness wait, recorded as `server-readiness-wait seconds=120` in the canonical launcher;
- service boundary checks including HTTP, TFTP, ProxyDHCP, SMB, and broker port 9091;
- optional continuous `--server-stabilization 90` before starting QEMU;
- runtime health checks while QEMU is active;
- stop/fail/cleanup if a transaction-owned service disappears.

The UI's “Online” indicator is necessary but not sufficient by itself. For a qualifying SMB run, the right pane and transaction evidence must show the Windows SMB service owns the expected share and the broker is reachable, not merely that ProxyDHCP/TFTP/HTTP are green.

## Cleanup and security result so far

The completed started runs generally retain cleanup evidence showing:

```text
cleanup-status: already-exited
no remaining owned processes
smbd-state-restored: PASS
smbd-port-after: closed
transaction-cleanup-result: PASS
```

The cleanup model is reverse-order and transaction-owned:

1. stop QEMU/capture;
2. stop HTTP/TFTP/ProxyDHCP/broker processes owned by the run;
3. release the SMB lease;
4. remove share activation and reservation;
5. remove the per-session ACL;
6. rotate/retire the worker password and discard it;
7. remove staged source/mount state;
8. restore original `smbd` and guest state;
9. retain hashes, logs, serial output, topology, and cleanup evidence.

No sudo password was requested or recorded in the handover/evidence. The macOS account password generated for the worker is not the user's sudo password and is not retained in the report or evidence.

## Current handoff for the next live attempt

When back at the Mac:

1. Install Build 56 from the package path above and verify the receipt/hash.
2. Open PXE Studio and allow it to finish loading.
3. Generate a fresh one-time SMB token for the selected profile; do not reuse a consumed token.
4. Select `ATTENDED_SMB`.
5. Run Preflight.
6. Start the server and wait until the right pane reports Online on `en7` / `192.168.68.107`.
7. Wait for the Windows SMB row to report a transaction-owned share and for the broker/readiness boundary to be present.
8. Use the canonical paired launcher with a fresh MAC, capture identity, and evidence root. Do not run a duplicate capture app when `--capture-image` is supplied.
9. Allow the launcher to perform its own bounded readiness/stabilization checks; do not start QEMU manually against a stale server unless the run is explicitly recorded as a non-qualifying diagnostic.
10. Preserve screenshots and serial output until Windows Setup, authenticated source read, install/reboot, account result, and cleanup are all visible.

For the unattended SMB row, use a fresh automated profile/token and headless display only after the attended SMB row establishes that the protected source path is working. The unattended route must not be completed by manual WinPE input.

## Q2 closure criteria

Q2 can close only when both current authenticated-SMB rows are complete:

- `ATTENDED_SMB`: exact client MAC, UEFI firmware, DHCP/ProxyDHCP/TFTP/HTTP ownership, wimboot/WinPE handoff, authenticated SMB2/3 read, BCD verification, visible Windows Setup, exact install/reboot outcome, local account result, and cleanup;
- `UNATTENDED_SMB`: the same evidence with no manual installer choice, password entry, or menu completion, plus proof that the automation answer/configuration was applied;
- both rows use fresh transaction roots and tokens;
- both rows retain a coherent identity chain from image/profile/source/session through cleanup;
- no contradictory service, credential, source, or stale-state evidence remains.

The local rows do not need to be rerun to prove SMB, but they remain separate accepted local-source evidence.

## Confidence assessment

My confidence is high that the Build 55 failure was correctly isolated and that Build 56 addresses that exact failure: the failure occurs before source publication, the unified log identifies `sysadminctl` secure-token rejection, the worker record was inspected, the replacement uses native `dscl`, and focused/full tests pass.

My confidence that the **next live Build 56 SMB transaction will complete** is meaningful but not yet a pass claim, because no Build 56 live run has crossed the new worker-password boundary. The remaining risk is specifically live integration: macOS account/password acceptance by `smbd`, share/ACL activation, broker claim, WinPE mapping, and Setup handoff. The correct confidence statement is therefore:

> **Implementation confidence: high. Live SMB qualification confidence: pending one fresh Build 56 attended run; Q2 closure confidence: not yet established.**

## Evidence and implementation index

### Authority and handover documents

- `/Users/terry/Documents/PXE/Docs/PXEASE_R0_LIVE_PASS_06_HANDOVER_2026-08-23.md`
- `/Users/terry/Documents/PXE/Docs/PXEASE_R0_LIVE_PASS_07_HANDOVER_2026-08-23.md`
- `/Users/terry/Documents/PXE/CODEX_LUNA_R0_RUNBOOK_V13/README_FIRST.md`
- `/Users/terry/Documents/PXE/Docs/SERVICE_IDENTITY_RUNBOOK.md`
- `/Users/terry/Documents/PXE/Docs/Security.md`

### Main implementation files

- `Sources/PXEStudioApp/StudioWindowsSMBProfileTokenStore.swift`
- `Sources/PXEStudioApp/PrivilegedWindowsSMBSessionAdmissionProvider.swift`
- `Sources/PXEServiceKit/PrivilegedWindowsSMBSessionCoordinator.swift`
- `Sources/PXEServiceKit/WindowsSMBSessionAdmission.swift`
- `Sources/PXEServiceKit/MacOSSMBServiceController.swift`
- `Sources/PXEServiceKit/MacOSWindowsSMBRoleAccount.swift`
- `Sources/PXEServiceKit/MacOSWindowsSMBSessionACL.swift`
- `Sources/PXEServiceKit/TemporarySMBShareManager.swift`
- `Sources/PXEServiceKit/WindowsSMBCredentialBroker.swift`
- `Sources/PXEServiceKit/WindowsSMBWireContract.swift`
- `Tools/WinPEBootstrap/src/main.rs`
- `Scripts/run-q0-product-transaction.sh`
- `Scripts/run-windows-existing-server-qemu.sh`

### Package under test

`/Users/terry/Documents/PXE/dist/pass07-smb-dscl-password/PXEStudio-local-helper-0.1.0-56-20260824T154604Z.pkg`

SHA-256:

```text
163a9f27f8e70a1a6165bbcb4ea3e09fa8dd3a7bd5aa1aab45db17d18a0cde99
```

### Evidence roots

All retained SMB roots are beneath:

```text
/Users/terry/Documents/PXE-Evidence/2026-08-23/
/Users/terry/Documents/PXE-Evidence/2026-08-24/
```

The specifically important roots are the Pass 06 foundation root, the initial Pass 07 provider-blocked root, native31–native39, Build 40–55 roots, and the next fresh Build 56 root. The report intentionally does not treat a root with only service startup, PXE asset delivery, or cleanup as an SMB installation pass.

### Exact SMB root index

```text
/Users/terry/Documents/PXE-Evidence/2026-08-23/pass07-windows-attended-smb-20260823T221227Z
/Users/terry/Documents/PXE-Evidence/2026-08-23/pass07-windows-attended-smb-native31-20260823T235817Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-native32-20260824T001731Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-native33-20260824T004203Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-native34-20260824T012617Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-native35-20260824T014805Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-native36-20260824T022238Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-native37-20260824T025208Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-native39-20260824T032309Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-native39-retry-20260824T032632Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build40-20260824T035127Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build40-20260824T035257Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build41-20260824T040457Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build42-20260824T044740Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build43-20260824T045608Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build44-20260824T051823Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build45-20260824T053843Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build46-20260824T060419Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build47-20260824T065335Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build48-20260824T071318Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build49-20260824T073103Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build52-20260824T093456Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build53-20260824T102133Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build54-20260824T142320Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build55-20260824T151843Z
/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build55-20260824T152917Z
```

The Pass 06 foundation root is:

```text
/Users/terry/Documents/PXE-Evidence/2026-08-23/pass06-windows-q2-live-20260823T082300Z
```

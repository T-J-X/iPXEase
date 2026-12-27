# Security model

PXE is a trusted-LAN bootstrap protocol: firmware cannot perform normal application authentication before boot. PXEase therefore reduces reach, privilege, exposed paths, and service lifetime instead of implying that PXE traffic is private.

## Implemented controls

- The configuration model supports proxyDHCP only; it does not define an address pool or router mutation.
- The privileged runner starts the pinned dnsmasq in proxy mode on the selected interface with DNS disabled, then drops dnsmasq to the operator account. A separate mini-TFTP listener serves the sealed bootstrap manifest.
- iPXE and wimboot release bytes and boot-critical files are pinned by SHA-256. Secure Boot manifest schema 2 additionally binds the exact iPXE 2.0.0 release, staged filenames, file and Authenticode digests, embedded signer/issuer metadata, and activation state to compiled audited provenance. A manifest-only promotion to qualified is rejected.
- HTTP accepts only `GET` and `HEAD`, implements bounded ranges and connection limits, and resolves content beneath one managed root. Absolute paths, traversal, NULs, and escaping symlinks are rejected.
- Imported media is treated as untrusted input. External tools receive argument arrays and fixed executable paths rather than interpolated shell commands. Disk images attach without automount. The import service requires one exact canonical image association, a read-only virtual whole device of the managed ISO's size, an owner-only 0700/no-ACL staging root, and a `statfs`-verified ISO9660 or UDF mount carrying read-only, `nodev`, `noexec`, `nosuid`, `nobrowse`, and quarantine flags. Cancellation and crash recovery attempt the exact mount-point unmount before whole-device detach/eject and retain the ledger unless disappearance is confirmed.
- Protected Windows SMB shares are helper-owned, beneath an allowed APFS snapshot root, read-only, opaque, expiring, and ledgered so only PXEase's lease is reconciled. Admission uses a one-time client-bound credential broker; qualification requires native TCP 445 lease ownership plus signed/encrypted read-only SMB3 verification. WinPE validates mapped and UNC identities without recording credentials. Setup consumes the remote UNC `install.wim` while a separate hash-bound media-layout ISO is attached read-only through Windows VirtDisk. Cleanup removes the share/lease and broker state, verification mounts, role account, local media attachment, and exact snapshot before restoring native `smbd` state.
- Service leases are owner/PID-bound and expire without heartbeats; stop tears down child processes and shares.
- XPC envelopes are versioned, command-ID-bearing, and capped at 2 MiB. Imports pass a file handle instead of an arbitrary daemon-side source path.
- The daemon derives the app requirement from its own signing team and installs it with `NSXPCListener.setConnectionCodeSigningRequirement`; the GUI applies the reciprocal helper requirement before activating its connection. A PID-to-`SecCode` check remains defense in depth after the native listener gate.
- The app and helper use `dev.pxestudio.daemon`. The runner checks the signed Developer ID team and bundle identifier or the exact private-lane CDHashes in the protected pairing manifest.
- Registering the root helper requires macOS administrator approval, and starting PXE listeners remains a separate explicit user action. Neither app launch nor reboot starts the data plane.
- Both [distribution](../Resources/App/PXEStudio.entitlements) and [private](../Resources/App/PXEStudioLocalAdHoc.entitlements) entitlement files set App Sandbox and user-selected read-only access to false and network client and server to true. Neither the Mach lookup list nor a sandbox confines this process to the intended resources. Review descriptor checks, path validation and authenticated service admission separately. The private app and daemon have separate library-validation exceptions. The private local model runner has the same narrowly scoped exception.
- dnsmasq output is line-framed, redacted, and captured in bounded memory for diagnostics; a bounded owner-only `Logs/dnsmasq.log` sink retains the same redacted stream and never uses the public system log.
- Signed archive packaging requires an explicit 10-character Apple team, signs copied Mach-O helpers and dnsmasq before sealing the app, then verifies the exact `dev.pxestudio.app` bundle, team, and designated requirement. Notarization repeats those checks before submission and after stapling.
- A signed installer creates or verifies the hidden, non-login `_pxestudio` user and group from an unused local system ID, rejects partial/colliding identities, privately snapshots the input app, pins the installer/component/app identities and payload/package build versions to the same team/build, and verifies exact product identity plus root-owned non-writable installation in postinstall.
- Manual Sparkle updates require an HTTPS feed, a 32-byte Ed25519 public key, a strictly newer numeric build, and authoritative Offline/zero-work state. The app must accept a fresh service observation before the check and still have current evidence at callback time. Automatic checks and automatic installation remain disabled.
- The Settings support summary uses validated version fields, typed service and preflight states, and counts. Detailed reports can contain device names, paths, addresses and event text. Both actions write to the system clipboard on request. Treat its contents as sensitive and [review before sharing](Using-IPXease.md#prepare-a-support-request).
- The appcast generator stages private archive copies, verifies the digest and rejects hard links. It checks the extracted product, team, signature and ticket before signing. Its XML check requires a nonempty Ed25519 signature attribute per enclosure.
- The single-release publisher requires one channel, item and enclosure. It checks the Sparkle version and build against the selected release and rejects conflicting legacy attributes. It independently checks the enclosure URL, length and signature over the ZIP against the project public key. It checks the source commit and working tree before and after the build and before publication. These checks do not qualify the installed update client or authenticate the entire feed.
- Helper registration repair/removal and an active Sparkle update session exclude new process-local privileged mutations. The confirmed Stop barrier remains mandatory before application replacement or termination.
- Management mutations are gated by a durable singleton owner with a stable local account identity and fresh Authorization Services proof for establishment, transfer, or reset. The daemon derives the caller from authenticated XPC rather than trusting GUI-supplied identity.
- Runtime notices and exact upstream license texts are embedded beside the third-party payload.

## Important limitations

The current qualification has accepted bridged-QEMU Q1 Linux and Q2
protected-SMB Windows attended and unattended routes. It still has no
representative physical-client or Secure Boot PASS, and QEMU evidence cannot
substitute for either. See the
[known limitations](KNOWN_LIMITATIONS_2026-08-29.md).

Native XPC signing requirements are the primary peer-authentication boundary. The secondary PID-to-`SecCode` validation is deliberately not treated as sufficient on its own because PIDs can be reused. The signed release still needs adversarial connection and process-lifetime testing.

Code-signing validation authenticates the PXEase executable, not the intent
or administrative authority of the person running it. PXEase therefore also
uses a durable management-owner policy and fresh Authorization Services proof;
signed multi-account acceptance still has to validate that boundary on installed
release artifacts.

Ordinary Debug and Release launches select `InProcessStudioService`. The operator process runs the control plane and supervises HTTP. The `ProductionStudioService` adapter talks to the restricted privileged runner. Test fixtures are isolated to test targets. Installed peer identity and lifecycle checks remain independent gates.

A private local package uses ad-hoc signatures and an exact app/helper pairing. A public Developer ID release needs separate signing and notarization. The local lane has a reproducible universal `arm64 x86_64` builder and a bounded, root-owned schema-v2 pairing contract: the exact application/helper identifiers and one distinct CDHash per required architecture are required for ad-hoc builds, while signed builds retain the reciprocal Team-ID requirement. Runtime requirements admit only those two recorded slices and are checked strictly across all architectures. The local builder applies a separate ad-hoc-only library-validation exception so the sealed app/helper can load its bundled frameworks; the Developer ID entitlements and release scripts do not receive that exception. The private package also validates an exact root-owned legacy LaunchDaemon plist, bootstraps it only through administrator-approved installation, quiesces that runner before bundle replacement, and opts its app component into strict-identifier atomic replacement without PackageKit's implicit newer-version skip. Developer ID/notarization remains the stronger optional public-distribution lane.

The app-hosted import path validates a read-only regular file descriptor and its source authority. The privileged runner has no general-purpose import or catalog mutation endpoint.

PXE, TFTP, and HTTP boot assets are visible to the selected LAN. The qualified
Windows route protects its install source with a read-only per-session ACL,
one-time client-bound credential, required signing and encryption, and exact
teardown. Guest SMB is not an accepted fallback, and an opaque name is not
authentication. A provider conflict, missing worker, stale token, failed mount
verification, or incomplete cleanup must fail closed and publish no source.

Secure Boot is a complete-chain and firmware-specific property, not a property of one signed file. The current official iPXE 2.0.0 first stage is signed through Microsoft Corporation UEFI CA 2011, whose certificate expired on 2026-06-27. An isolated OVMF run with `SecureBoot=01` rejected that ISO before iPXE appeared. This result is consistent with a firmware trust-database incompatibility but does not by itself prove the exact rejection reason. PXEase therefore stages the audited bytes but keeps activation Action Required. For Ubuntu 24.04.4 the distribution shim and kernel have audited signatures; `casper/initrd` is not Authenticode signed and is protected only by exact server-side ISO/extracted-asset hashes on the trusted home LAN.

## Release security gates

- Complete bounded event subscriptions, revision-conflict handling, and idempotency persistence across daemon restarts; the current request/reply transport and in-memory command cache are not the final release design.
- Validate the implemented stable-account management-owner and fresh administrator-authorization policy with two local accounts on the signed installed build.
- Validate the implemented authoritative HTTP/TFTP connection and byte telemetry under disconnection, stale evidence, counter discontinuity, and Stop/Quit lifecycle paths. Unavailable client telemetry must remain explicit and cleanup decisions conservative.
- Verify the helper's designated requirement and client rejection after install, update, downgrade attempt, app replacement, and certificate/team mismatch.
- Prove dnsmasq binds only the chosen wired interface and never allocates a lease under packet capture.
- Fuzz DHCP inputs, XPC envelopes, recipe metadata, HTTP methods/ranges, traversal encodings, symlink races, ISO filesystems, and SMB ledger recovery.
- Confirm listener and share cleanup on stop, quit, crash, force-quit, lease expiry, update, uninstall, reboot, sleep/wake, and IPv4 changes.
- Confirm the uninstall purge refuses a real/effective `_pxestudio` UID process and that no service-identity reuse occurs after crash recovery.
- Inspect entitlements on the signed app and each helper. Confirm that private library-validation and UI-test notification exceptions are absent from distribution builds. Review Hardened Runtime, the configured update feed and the Sparkle public-key pin.
- Keep Sparkle automatic checks and automatic installation disabled; validate the production HTTPS appcast, Ed25519 archive signatures, downgrade rejection, interruption recovery, and rollback artifacts.
- Publish complete corresponding source/build materials for GPL payloads with every binary distribution.
- Admit only exact qualification records held by the runtime authority that match the retained Q1/Q2 evidence. Capture success alone cannot authorize a durable menu entry. Separately pass the VM/physical Secure Boot chain and representative physical-client matrix before advertising those modes. A Secure Boot result must retain firmware trust state, every loaded payload, the intended entrypoint, network evidence, and cleanup.

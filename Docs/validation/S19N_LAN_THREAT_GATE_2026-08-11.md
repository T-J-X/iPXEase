# S19N LAN/data-plane threat gate

Date (UTC): 2026-08-11

## Authority and result

This record applies the canonical plan's Slice I LAN boundary and Section 15
row S19N. It is an evidence record, not an acceptance claim.

Current result: `IN_PROGRESS`.

The repository has substantial automated fail-closed coverage, but S19N is not
closed until the exact qualification/evidence authority exists and a real
controlled data-plane run proves the LAN/client dimensions. Unit tests and the
Q0 QEMU user-network readiness probe are explicitly not substituted for that
run.

## Automated control coverage

The beta-5 Swift Testing floor passed under the canonical project environment
(21 release-tool tests, 178 app tests, 393 service tests, and 84 core tests;
676 total). The typed `QualificationEvidenceRecord` and
`BootEvidenceManifest` contracts now exist in
`Sources/PXECore/QualificationEvidenceModels.swift`, with focused tests for
exact-dimension admission, passed-record proof requirements, expiry,
revocation, artifact safety, malformed MACs, and Codable round trips. The
owner-gated helper acceptance/revocation transaction and retained authority
are implemented and tested; retained live qualification authority records and
client outcomes remain open. The relevant controls include:

| S19N control | Existing coverage | Boundary of the result |
|---|---|---|
| ProxyDHCP-only behavior and iPXE loop prevention | `BackendLogicTests`: “dnsmasq rendering stays proxy-only and prevents iPXE loops”; `RendererTests`: “Renderer is proxy-only, firmware-aware, and breaks iPXE loops” | Rendering/policy only; no live DHCP/ProxyDHCP exchange |
| Interface and subnet binding | `BackendLogicTests`: active wired Ethernet, non-contiguous netmask, and Wi-Fi rejection; `RendererTests`: interface injection/off-subnet rejection | No wrong-interface packet test on the selected LAN |
| HTTP path, traversal, symlink, route, method, range, and bounded-resource controls | `BackendLogicTests`: safe asset resolver, symlink escape, range parser, and endpoint allowlist; `NetworkAndPathTests` and `ReadOnlyISODescriptorVerifierTests`: decode/traversal/symlink boundaries; `BootPublicationTests`: pinned generation HTTP permission enforcement | No live malformed-request/resource-exhaustion run against the actual listener |
| Publication/generation binding | `BootPublicationTests`: atomic generations, injected-failure preservation, sealed routes, pinned-manifest validation, unrecorded-file rejection, and cleanup/inode isolation | No accepted client generation manifest or PCAP binding |
| SMB ownership and teardown | `BackendLogicTests`: direct `sharing` invocation requests guest `000`, encryption, and read-only mode; owned-name cleanup, invalid/out-of-scope ledgers, and atomic orphan cleanup; `WindowsInstallTests`: guest admission fails before mount/share and incomplete-session rejection | SMB1/guest runtime absence, scoped credentials/ACL, signing/encryption runtime proof, wrong-client denial, and live teardown remain unproved; Windows SMB remains non-advertised |
| Admission, timeout, and service cleanup | XPC admission-limit tests, command-timeout child reaping, service lifecycle tests, service-event bounds, and session retention tests | No spoofed client, replayed credential, or concurrent live-client capture |
| Qualification fail-closed projection | `AutomatedInstallModelTests`, `CapabilityClaimTests`, `ReadinessTests`, `BootPublicationTests`, and `QualificationEvidenceTests` keep Ubuntu/Windows/Secure Boot locked without exact retained qualification evidence | The typed record/manifest contract and owner-gated persisted authority are tested; real qualified client evidence remains open |

The focused control evidence is retained outside Git at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S19N-swift-testing-only-beta5-env-symlink-20260811.log`

The run is marked only as automated-control coverage. It does not make a
qualification claim.

## Current-tip regression confirmation

The current branch tip was rerun under Xcode beta 5 with
`DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer` and
`ARCHS=arm64`. `Scripts/check.sh` exited `0`; the 676-test floor, production
fixture guard, Xcode Debug build, and Q2 workflow smoke all passed. The
retained log is:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/current-tip-s19n-remediation-check-20260811/check.log`

This strengthens automated regression evidence only. It does not substitute
for helper-side persisted acceptance/revocation, wrong-client/interface live
tests, malformed live packet/resource tests, or Windows SMB evidence.

The subsequent current-tip authority check at
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/current-tip-runtime-authority-check-20260811/check.log`
added the helper-side durable store
and passed 675 tests (84 core, 392 service, 178 app, 21 integration), plus the
focused native beta-5 Xcode result with all three authority tests passing. The
authority now persists accepted records, reopens them, denies changed tuples,
persists revocation, and fails closed on corrupt state. Real retained client
qualification and live S19N adversarial dimensions remain open.

## Helper transaction boundary

The helper-side authority is now reachable only through owner-authorized,
typed XPC transactions. `acceptQualificationEvidence` validates and persists
only a passed record; `revokeQualificationEvidence` requires an existing
record and a bounded reason. The runtime test proves that a different local
account is rejected, the approved management owner can accept and revoke, and
the revoked state survives a helper restart. The focused beta-5 logs are
retained at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S19-qualification-xpc-beta5-20260811/`

The corrected native beta-5 Xcode test-manager run selected the containing
`ManagementAuthorizationTests` suite rather than a zero-test leaf filter. It
ran 23 tests, including `qualification evidence acceptance and revocation
stay owner-gated and durable`, and passed. Its result bundle and log are
retained under:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S19-qualification-xpc-native-beta5-r2-20260811/`

The latest full canonical beta-5 check passed with 676 tests, the arm64 Xcode
build, fixture guard, and Q2 smoke. This closes the helper transaction and
guest-SMB remediation regression increments only; it does not manufacture a
live Q0/Q1/Q2 qualification record or close Section 19.1.

## Live and runtime gaps

- An initial approved bounded `tcpdump` run on `en7` ended cleanly but retained
  a header-only 24-byte pcap with `0 packets captured`; see the B4 capture
  contract. A later authorized root-owned vmnet bridge fixture retained a
  3,852-byte pcap with 10 DHCP packets, proving the capture runner and packet
  source but not PXEase ProxyDHCP/TFTP/HTTP or client-session qualification.
- The authorized bridge fixture reached router DHCP and iPXE, but did not run
  PXEase's real data plane and did not produce PXEase ProxyDHCP/TFTP/HTTP menu
  or client-session evidence. The read-only Q0 firmware/user-network probes
  remain separately documented.
- Wrong-interface traffic, wrong-client/MAC-spoof admission, malformed and
  duplicated PXE options, broader live HTTP method/header/body/resource and
  rate testing, and live cleanup remain open. The bounded loopback HTTP
  connection-quota and per-connection request-cap observations below are
  narrower runtime increments only.
- Actual Windows WinPE/Setup SMB behavior and the required SMB security
  matrix remain open.

## Named Human Gates

1. Administrator approval for an isolated/controlled packet source or bridge/
   vmnet topology on the exact selected interface, with BPF capture enabled.
   Expected effect: only the lab interface/owned VM networking and bounded
   evidence processes change. Rollback: stop PXEase, terminate exact VM and
   capture processes, remove only owned bridge/tap/session state, and reread
   listeners/routes.
2. Licensed Windows media/worker and any administrator approval required for
   the session-scoped SMB lane.

Until these gates and the exact evidence authority are satisfied, S19N and all
dependent Q0/Q1/Q2 publication claims remain `IN_PROGRESS` or fail closed.

## Bounded live loopback HTTP observation

On 2026-08-11 a beta-5-built `PXEHTTPServer` was run on loopback only at
`127.0.0.1:18081` against a newly created empty temporary publication root.
The exact worker PID was terminated after the run and was absent after stop.
The retained external evidence is
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S19N-live-http-loopback-20260811.md`.

The live responses observed were `200 OK` for GET and HEAD `/healthz`,
`405 Method Not Allowed` with `Allow: GET, HEAD` for POST, `400 Bad Request`
with connection close for a request body, and `404 Not Found` without file
disclosure for encoded traversal and a 4,100-byte path. This is a bounded
loopback HTTP observation only; it does not close live LAN packet,
wrong-interface/client, concurrent-resource, or Windows SMB runtime proofs.

## Bounded live loopback HTTP resource observations

Two additional loopback-only probes exercised bounded runtime controls without
publishing or touching a user image:

- With `--max-connections 2` on `127.0.0.1:18082`, eight local partial-header
  connections were attempted; six closed after quota settling and two
  remained open. The exact worker exited `0` and its listener was absent after
  stop. Evidence:
  `S19N-live-http-concurrency-20260811.md`.
- With `--max-connections 4` on `127.0.0.1:18083`, 40 sequential
  `GET /healthz` requests completed with `200` and 16-byte bodies. Request 32
  carried `Connection: close`, after which the bounded client reopened and
  completed the remaining requests. The exact worker exited `0` and its
  listener was absent after stop. Evidence:
  `S19N-live-http-request-cap-20260811.md`.

These observations support the exercised connection quota and per-connection
request cap only. They do not prove a global request-rate limit or close live
LAN packet, wrong-interface/client, broader resource-exhaustion, Windows SMB,
or Section 19.1 requirements. S19N therefore remains open.

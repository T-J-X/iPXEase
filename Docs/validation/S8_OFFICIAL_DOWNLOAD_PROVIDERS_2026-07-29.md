# S8 official download providers and provenance — 2026-07-29

## Result

S8 is `GATE_SOFTWARE_PASSED_VISUAL_PENDING`.

PXE Studio now has an exact signed provider-manifest contract, one built-in
Canonical Ubuntu provider, durable revisioned download jobs, bounded private
staging, credential-free HTTPS with redirect policy, strong-validator range
resume, mirror fallback, exact length and SHA-256 verification, restart-safe
history, optional verified import, native Settings controls, owner-gated XPC v9
mutations, and a production arm64 application build.

The remaining local evidence action is a live screenshot inspection of the
built Downloads screen. The Mac session was locked when the application was
opened through computer control, so this record does not claim the visual gate
yet. Q0/Q1 preboot entrypoint evidence remains a separate later gate.

## Provider and publisher evidence

Provider manifests are bounded declarative data. They contain a stable provider
identity and semantic version, publisher and provenance, application
compatibility, release notes, artifact variants, exact filenames and byte
counts, SHA-256 digests, ordered HTTPS sources, redirect-host policy, recipe
hints, publisher-verification metadata, and licence links.

Trust is evaluated over the exact stored canonical manifest bytes:

- the bundled provider is accepted only when its canonical digest matches the
  application-bundle context;
- external provider archives have a pinned Ed25519 verification path bound to
  publisher and key identity;
- decoding and re-encoding must reproduce the same canonical bytes;
- a provider version is immutable once installed;
- a job permanently records provider ID, version, and manifest digest, and
  resumes against that retained manifest even after another version activates;
- provider, artifact, source, redirect, size, digest, history, and encoded-wire
  bounds fail closed before persistence or network work.

The built-in artifact is Canonical Ubuntu 24.04.4 LTS Desktop AMD64:

```text
URL: https://releases.ubuntu.com/noble/ubuntu-24.04.4-desktop-amd64.iso
bytes: 6655619072
SHA-256: 3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e
publisher signing-key fingerprint: 843938DF228D22F7B3742BC0D94AA3F0EFE21092
```

An official-source HEAD check on 2026-07-29 returned `200`, exact
`Content-Length: 6655619072`, `Accept-Ranges: bytes`, strong ETag
`"18cb4b000-64a6e5a83867c"`, and the expected ISO media type. The SHA-256 and
publisher fingerprint are derived from the Canonical `SHA256SUMS` and
`SHA256SUMS.gpg` proof retained by S7:

- [Canonical SHA256SUMS](evidence/S7_UBUNTU_24.04.4_SHA256SUMS.txt)
- [Canonical SHA256SUMS signature](evidence/S7_UBUNTU_24.04.4_SHA256SUMS.gpg)
- [S7 official-media verification](S7_TRUSTED_RECIPE_PACKS_LINUX_2026-07-29.md#official-ubuntu-24044-media-evidence)

The runtime does not claim to perform OpenPGP verification on every download.
It verifies downloaded bytes against the application-pinned digest that was
obtained from the separately verified Canonical signed checksum metadata, and
records the checksum/signature URLs and full signing-key fingerprint as
provenance.

Primary specifications consulted:

- [Apple URLSession](https://developer.apple.com/documentation/foundation/urlsession)
- [Apple URLSessionTaskDelegate redirection](https://developer.apple.com/documentation/foundation/urlsessiontaskdelegate/urlsession(_:task:willperformhttpredirection:newrequest:completionhandler:))
- [RFC 9110 HTTP Semantics](https://www.rfc-editor.org/rfc/rfc9110)
- [Ubuntu 24.04.4 release directory](https://releases.ubuntu.com/noble/)
- [Canonical image verification tutorial](https://ubuntu.com/tutorials/how-to-verify-ubuntu)

## Download lifecycle and storage

Catalog schema 7 adds one download-state revision, immutable installed provider
versions, active provider selection, bounded jobs, and ordered bounded events.
Schema creation, schema-1-through-7 migration, schema-6 failure rollback,
schema-7 failure rollback, reopen, and relational integrity are regression
tested.

The manager owns `Support/Downloads`, `jobs`, and `completed` directories with
private permissions. It schedules one active transfer at a time, reserves space
for the download, optional import copy, and configured free-space floor, and
streams into a job-owned regular file. Job progress does not churn the
optimistic user-control revision.

The production transport enforces:

- credential-free HTTPS source URLs;
- a provider-declared host allowlist across redirects and a bounded redirect
  count;
- identity transfer encoding;
- `Range` plus `If-Range` only for a retained strong ETag;
- exact `200`/`206`, `Content-Range`, representation length, and maximum body
  semantics;
- no-follow, owner-only, regular-file output;
- cancellation before registration and during an active transfer.

A changed or missing validator restarts safely at byte zero. A mirror failure or
checksum disagreement discards that source's unverified bytes before another
mirror is tried. Successful bytes transition through Verifying before either
moving to the managed completed-download directory or crossing the managed
library import boundary. The importer receives the provider's safe `.iso`
filename through a read-only file handle; post-import size and digest must still
match the provider metadata. Existing canonical image bytes are reused rather
than duplicated.

Pause, resume, cancel, retry, and history removal are revision-bound. Verifying
and importing are explicit finalization states rather than falsely cancellable
work. Active work becomes Interrupted on daemon restart, and only a partial
bound to a strong validator remains resumable.

## XPC, authorization, and app behavior

XPC protocol v9 adds typed list, create, and control envelopes. List responses
are capped at four provider manifests, 32 jobs, and 16 events per job and remain
below the 2 MiB response limit. Creation and controls are command-correlated,
optimistically revisioned, stable-management-owner authorized, and audited as
`manageDownloads`. Listing is treated as an owner-gated sensitive read because
history contains source and failure provenance.

Settings now exposes Official images, Activity, and Verification policy
sections. It shows publisher, architecture, size, digest prefix, licence,
Download Only and Download & Import actions, progress, terminal verification,
failure detail, and state-appropriate pause/resume/cancel/retry/history
controls. A helper/listing failure remains inline and does not make the rest of
Settings unusable. Active jobs poll once per second; idle history polls every
five seconds.

## Practical download threat boundary

This threat model is calibrated to the product's usual deployment: one locally
administered Mac serving a trusted home LAN, with Internet access needed only to
obtain official media. It does not turn PXE traffic into a zero-trust or private
protocol.

Protected assets are the provider identity, publisher provenance, verified
image bytes, Ready eligibility boundary, catalog/history integrity, disk
capacity, management-owner authority, and existing managed library. The
material trust boundaries are Internet response to private staging, provider
manifest to network policy, staged bytes to verified bytes, verified bytes to
catalog/import, and GUI request to owner-gated daemon mutation.

Material abuse cases and controls:

| Abuse case | Control |
|---|---|
| Provider or version substitution | Exact canonical digest/signature, immutable version rows, and job-bound provider digest |
| Redirect or mirror substitution | Credential-free HTTPS, original/redirect host allowlist, bounded redirects, final URL persistence |
| Mixed bytes after a source changes | Resume only with strong ETag and `If-Range`; changed validator forces byte-zero restart |
| Truncated, oversized, or disagreement bytes | Exact response/range/length bounds plus streaming SHA-256 before admission |
| Partial-file path or link replacement | Private managed roots, no-follow creation/opening, regular owner-owned single-link checks, exact cleanup roots |
| Disk exhaustion | Preflight reservation for staging, optional import copy, and free-space reserve; bounded active concurrency |
| Cancel/restart state confusion | Durable states/events, pre-start and in-flight cancellation, Interrupted recovery, idempotent import operation IDs |
| Stale UI or command replay | Optimistic revision plus command binding and durable idempotent results |
| History/provider payload exhaustion | Manifest, provider, artifact, job, event, redirect, retry, and XPC envelope limits |
| Query-token disclosure | Credentials are rejected and persisted URLs drop query and fragment components |

Residual scope is explicit. S8 ships one official provider plus the bounded
explicit-local-trust custom-source workflow documented in the 2026-08-02
continuation below. Community-signed provider installation, revocation/expiry
distribution, periodic online metadata refresh, and a bookmarked export
destination remain future work; Download Only currently retains verified media
inside PXE Studio's managed downloads area. Publisher OpenPGP verification is
an evidence/build-time pin rather than a per-job runtime operation. Denial of
service by a hostile local administrator and confidentiality/authentication of
the later PXE transfer are outside this home-LAN phase.

## Commands and exact results

### Focused download gate

The focused package run passed 26 tests:

| Target | Passed |
|---|---:|
| `PXEStudioAppTests` | 2 |
| `PXEServiceKitTests` | 21 |
| `PXECoreTests` | 3 |
| **Total** | **26** |

Coverage includes provider canonicalization and Ed25519 rejection, immutable
provider/job persistence, schema migration, exact and resumed transport,
changed validators, truncation/oversize, TLS and redirect failure, cancellation,
restart recovery, storage admission, mirror failure/disagreement, bounded
concurrency, verified download-only retention, verified automatic import,
duplicate reuse, XPC bounds, command binding, owner authorization/audit, and
inline Settings behavior.

### Complete package gate

The full package suite passed with the Xcode 27 beta 3 toolchain and an explicit
Swift Testing maximum parallelization width of eight. The width keeps process
lifecycle/timing fixtures from being starved by the 200-test service target; it
does not serialize the suite.

| Test target | Passed |
|---|---:|
| `PXEStudioIntegrationTests` | 2 |
| `PXEStudioAppTests` | 25 |
| `PXEServiceKitTests` | 200 |
| `PXECoreTests` | 43 |
| **Total** | **270** |

### Generated application

`xcodegen generate --spec project.yml` incorporated every new source and test
file, and a second generation produced the same project digest. The exact
unsigned arm64 Debug application then rebuilt successfully:

```text
/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/bin/xcodebuild
  -project PXEStudio.xcodeproj
  -scheme "PXE Studio"
  -configuration Debug
  -derivedDataPath .build/xcode-s8-check
  build ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
```

The app, daemon, and HTTP server are all Mach-O arm64.
`Scripts/verify-production-app-content.sh` passed against the built application.

## Gate decision

The S8 software gate is closed: exact provider trust and provenance, immutable
provider/job binding, schema-7 durability and rollback, production streaming
transport, safe resume/restart/mirror behavior, pre-import verification,
revisioned/audited XPC v9, native lifecycle UI, 26 focused tests, all 270 package
tests, stable Xcode generation, exact arm64 application build, and the
production-content guard pass. The phase remains visually pending until the
locked Mac session can be inspected and the live Downloads screenshot retained.

## 2026-08-02 continuation — explicit user-configured sources

The first-class Downloads workspace now also supports owner-authorized,
explicitly user-trusted direct HTTPS ISO sources. This extends the provider
model without weakening the official-provider boundary:

- a bare URL is rejected;
- the request requires a display name, separate HTTPS provenance URL, exact
  byte count, lowercase SHA-256, architecture, OS family, safe ISO filename,
  and an explicit redirect-host allowlist that includes the origin;
- credentials, HTTP, query strings, fragments, unknown architecture, unsafe
  filenames, invalid sizes/digests, duplicate hosts, and unapproved redirects
  fail before persistence or network work;
- the management owner must explicitly confirm local trust;
- UI and durable metadata state that exact bytes are verified but publisher
  authenticity is not asserted;
- one immutable provider identity is derived from the source UUID and survives
  daemon restart;
- removal is revision-bound, owner-authorized, and rejected while any retained
  download job or history references the provider;
- a downloaded file still crosses the Image Library boundary only after its
  exact length and SHA-256 verify.

XPC protocol v11 adds typed, command-bound install and removal envelopes. The
listing remains bounded to 32 active providers, no more than four of which may
be signed/built-in providers, plus the existing 32-job history bound and wire
size validation.

The native workspace exposes Add Custom Source, source provenance and trust
state, removal, every provider-supplied current or historical artifact,
Download Only, Download & Import, progress, pause/resume/cancel/retry, and
history removal. Catalog schema 10 records this explicit local trust as
unsigned canonical metadata plus a durable SHA-256, and atomically converts the
former one-shot-signature label while preserving linked job history. The
complete Swift package gate passed 427 tests (18 integration, 99 app, 258
service, and 52 core), including malicious URL/trust
shapes, stale revisions, wrong bytes, forged publisher-looking metadata,
restart durability, owner mismatch, and history-blocked removal.

The live disconnected Downloads workspace has now been captured and manually
reviewed at half width in `.build/ui-audit-20260802/07-downloads-half-width-current.png`.
The automated visual gate remains pending because macOS Automation Mode requires
local administrator authentication before the XCUI resize/accessibility run can
execute. That operating-system setting is not treated as product-code failure or
as evidence that the complete visual gate passed.

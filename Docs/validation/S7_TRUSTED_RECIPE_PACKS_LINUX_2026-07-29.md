# S7 trusted recipe packs and Linux workflows — 2026-07-29

## Result

S7 is `GATE_PASSED_LOCAL`.

PXE Studio now has a bounded declarative recipe-pack format, exact canonical
manifest bytes, hash-bound support assets, a pinned Ed25519 publisher-key path,
an application-seal path for the bundled core pack, transactional activation
and rollback, durable image-to-pack provenance, native lifecycle controls, and
honest Linux readiness tiers. Ubuntu 24.04.4 Desktop AMD64 is the one Ready
workflow; other Linux families remain Action Required until their own retained
entrypoint evidence exists.

This is the S7 software and official-media gate. It does not claim the Q0/Q1
preboot entrypoint gates, which remain separate evidence runs.

## Declarative pack and trust evidence

Recipe packs are data, not executable plugins. The schema bounds pack and
publisher identities, semantic versions, application and recipe-API
compatibility, recipes, fixtures, support assets, extraction limits, kernel
arguments, source strategies, release notes, and archive size.

Trust is evaluated over the exact stored canonical manifest bytes:

- the bundled core pack is accepted only when its digest matches the digest
  pinned by the application-bundle context;
- external publishers use a pinned publisher/key identity and CryptoKit
  Curve25519/Ed25519 signature verification;
- every support asset is bound by relative path, byte count, and lowercase
  SHA-256;
- decoding and re-encoding must reproduce the same canonical bytes before a
  verified pack can enter the catalog;
- malformed versions, duplicate identities, path traversal, missing assets,
  altered digests/signatures, incompatible APIs, oversized archives, unsafe
  Ready claims, and fixture mismatches fail closed.

The product uses a stable deterministic JSON encoding contract for signed pack
bytes. It does not claim general RFC 8785 interoperability.

Primary specifications consulted:

- [Apple CryptoKit Curve25519 signing public keys](https://developer.apple.com/documentation/cryptokit/curve25519/signing/publickey)
- [Apple signature verification API](https://developer.apple.com/documentation/cryptokit/curve25519/signing/publickey/isvalidsignature%28_%3Afor%3A%29)
- [Semantic Versioning 2.0.0](https://semver.org/)
- [RFC 8785 JSON Canonicalization Scheme](https://www.rfc-editor.org/rfc/rfc8785.html), used as a comparison boundary rather than a compatibility claim

## Lifecycle, persistence, and invalidation

Catalog schema 6 stores immutable pack versions and one transactional
active/previous pair. Install, activate, rollback, and removal operations are
revision-bound, command-correlated, owner-gated XPC v8 mutations with bounded
wire payloads. Repeated installation of identical bytes is idempotent, while a
different manifest for an existing pack/version is rejected.

The exact `pack ID + semantic version + manifest SHA-256` used to validate an
image is persisted on its canonical catalog row. Activation demotes any Ready
image whose signed pack bytes no longer match, even when a later pack retains a
recipe with the same identifier and fields. A referenced installed pack cannot
be removed until those images are revalidated. Legacy rows may have no binding,
but must pass full integrity validation before publication can bind them to the
active pack.

The schema-6 migration is transactional and supports both databases created by
the current legacy-normalization path and pre-existing schema-5 databases. Its
failure injection, rollback, reopen, column integrity, pack lifecycle, and
image-provenance behavior are covered by regression tests.

Managed pack bytes live beneath `Support/Packs/<pack>/<version>` with staged
validation and immutable-version semantics. Catalog failures clean the staged
bytes; reopen preserves the authoritative listing and active manifest.

## Linux readiness matrix

| Linux scope | Product state | Reason |
|---|---|---|
| Ubuntu 24.04.4 Desktop/Live Server AMD64 | `Ready` | Exact release/layout fixtures, kernel/initrd requirements, generation HTTP ISO source strategy, and verified official Desktop media |
| Debian stable netinst/live AMD64 | `Action Required` | Detection/layout recipe exists; no retained entrypoint qualification yet |
| Fedora Workstation/Server x86-64 | `Action Required` | Detection/layout recipe exists; extracted Anaconda tree and entrypoint proof are not qualified |
| Arch monthly x86-64 | `Action Required` | Detection/layout recipe exists; exact qualified monthly media evidence is absent |
| Bazzite, CachyOS, Pop!_OS, Nobara | `Action Required` | Explicit derivative detection only; none inherit an upstream Ready claim |
| Windows or Secure Boot | not qualified by S7 | Remain governed by S9/S10 and Q2 evidence |

Ready validation requires an exact release, architecture, supported firmware,
required layout, complete source strategy, matching fixture, verified source
and extracted-asset integrity, and the current signed pack identity. Filenames
alone never produce Ready state.

## Official Ubuntu 24.04.4 media evidence

The existing user-owned ISO was inspected read-only and was not copied into
Git:

```text
/Users/terry/Documents/ISOS/ubuntu-24.04.4-desktop-amd64.iso
bytes: 6655619072
SHA-256: 3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e
```

That digest exactly matches Canonical's signed `SHA256SUMS`. GnuPG validated
`SHA256SUMS.gpg` with Canonical's Ubuntu CD Image signing-key fingerprint:

```text
843938DF228D22F7B3742BC0D94AA3F0EFE21092
GOODSIG D94AA3F0EFE21092 Ubuntu CD Image Automatic Signing Key (2012)
VALIDSIG 843938DF228D22F7B3742BC0D94AA3F0EFE21092 2026-02-12
```

Read-only archive inspection found:

```text
.disk/info = Ubuntu 24.04.4 LTS "Noble Numbat" - Release amd64 (20260210)
casper/vmlinuz
casper/initrd
casper/*.squashfs layers
```

Retained repository evidence:

- [Canonical SHA256SUMS](evidence/S7_UBUNTU_24.04.4_SHA256SUMS.txt)
- [Canonical SHA256SUMS signature](evidence/S7_UBUNTU_24.04.4_SHA256SUMS.gpg)

Official source and procedure:

- [Ubuntu 24.04.4 release directory](https://releases.ubuntu.com/noble/)
- [Canonical image verification tutorial](https://ubuntu.com/tutorials/how-to-verify-ubuntu)
- [Ubuntu security image-verification guidance](https://documentation.ubuntu.com/security/software-integrity/image-verification/)

## Native app evidence

Settings now has a native Recipe Packs screen that lists active, previous, and
installed versions; shows publisher/trust/digest/count metadata; imports a
bounded archive; and provides revision-bound Activate, Roll Back, and Remove
actions. A helper-unavailable listing failure stays inline so the screen remains
usable and does not trigger an unrelated global alert.

[Recipe Packs settings in the exact arm64 production build](evidence/S7_RECIPE_PACK_SETTINGS_2026-07-29.jpg)

The running screen was inspected for alignment, clipping, hierarchy, control
labels, and the helper-unavailable state. No overlap or cropping was observed.
Populated lifecycle behavior is additionally covered through app presentation,
XPC, authorization, catalog, and managed-library tests.

## Commands and exact results

### Swift package

The complete package suite passed with the Xcode 27 beta 3 Swift toolchain and
matching SDK/framework/library paths:

| Test target | Passed |
|---|---:|
| `PXEStudioIntegrationTests` | 2 |
| `PXEStudioAppTests` | 23 |
| `PXEServiceKitTests` | 176 |
| `PXECoreTests` | 40 |
| **Total** | **241** |

The focused recipe-pack/catalog run also passed 31 tests, including schema
migrations and rollback, immutable installs, restart persistence, activation,
rollback, signed-byte invalidation, reference-protected removal, managed-file
recovery, and relational catalog bounds.

### Generated application

The exact unsigned arm64 Debug application rebuilt successfully:

```text
/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/bin/xcodebuild
  -project PXEStudio.xcodeproj
  -scheme "PXE Studio"
  -configuration Debug
  -derivedDataPath .build/xcode-s7-check
  build ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
```

The executable is Mach-O arm64 and
`Scripts/verify-production-app-content.sh` passed on the resulting application.

## Practical threat boundary

The S7 review is calibrated for a locally administered home-LAN appliance.
The material risks addressed are false Ready claims, pack/key substitution,
modified support assets, unsafe paths or arguments, stale activation, removal
of referenced bytes, unapproved local mutation, and partial filesystem/catalog
state. Packs cannot execute native code; inputs are bounded; exact bytes and
assets are authenticated; mutations require the stable management owner; and
activation/rollback occur inside the authoritative transaction.

PXE traffic itself is not private or authenticated, and S7 does not attempt to
turn a trusted home segment into a zero-trust network. LAN entrypoint behavior,
denial-of-service characteristics, and real firmware compatibility remain the
Q0–Q2 evidence gates.

## Gate decision

The S7 local gate is closed: declarative trusted packs, exact signed-byte and
asset verification, immutable versioning, durable activation/rollback,
image-to-pack provenance, reference-safe removal, schema-6 recovery, XPC v8,
owner authorization, native lifecycle UI, truthful Linux tiers, verified
official Ubuntu 24.04.4 media, all 241 package tests, an exact arm64 build, the
production-content guard, and visual inspection pass. S8 may build its official
download-provider workflow on this evidence; Q0/Q1 are still required before a
real PXE entrypoint claim.

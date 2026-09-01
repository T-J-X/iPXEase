# Development guide

## Repository layout

- `Sources/PXECore`: domain types, DTOs, recipes, renderers, safe paths, and lifecycle state.
- `Sources/PXEServiceKit`: catalog, import helpers, diagnostics, XPC, service coordination, process supervision, SMB management, and HTTP implementation.
- `Sources/PXEStudioApp`: native SwiftUI product and its safe/production service adapters.
- `Sources/PXEStudioDaemon`: authenticated launch-daemon and explicit engineering entry points.
- `Sources/PXEHTTPServer`: standalone HTTP child entry point.
- `Resources/App/ThirdParty`: pinned runtime payload, manifest, notices, and exact license texts.
- `Tests`: Swift Testing suites.
- `project.yml`: XcodeGen source of truth for the application/archive project.

The current R0 execution authority is
[`PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md`](PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md).
The frozen scope and append-only checkpoint ledger are
[`R0_EXECUTION_SCOPE_2026-08-12-v4.md`](validation/R0_EXECUTION_SCOPE_2026-08-12-v4.md) (current authority; v3 is historical)
and [`R0_EXECUTION_LEDGER_2026-08-11.md`](validation/R0_EXECUTION_LEDGER_2026-08-11.md).

## Fast development loop

Use Swift Package Manager for the fastest compile/test cycle:

```sh
swift package resolve
swift build
swift test
swift run PXEStudio
```

All ordinary app launches use `ProductionStudioService`; obsolete demo/service-mode
environment variables are intentionally ignored and covered by production
composition tests. Launching the app alone does not start the data plane. Use Start
only on the controlled test network and rely on test targets—not the shipping
application—for fixture-backed states.

Run the complete repository gate before handing off a change:

```sh
make check
```

This validates property lists, parses the runtime JSON manifest, verifies all pinned runtime and license hashes, confirms the dnsmasq slices, runs the SwiftPM build/tests, generates the Xcode project, and requests an unsigned `arm64 x86_64` application. If the selected beta toolchain cannot link both slices, the gate explicitly reports and validates an `arm64` fallback instead of claiming a universal result. The Xcode product is also checked for its app icon, Sparkle framework, helpers, launch-daemon metadata, and runtime assets.

## Source-observation reconciliation development

The protocol-v19 control plane keeps source observation and referenced-image
preparation on their dedicated read-only file-handle XPC methods. Tests or
adapters must not route either payload through the
ordinary request method, and the helper must never elevate an app-supplied path
string into filesystem authority. Preserve the four-way binding between the
saved source-folder bookmark, validated relative path, per-file bookmark, and
read-only descriptor.

Keep multi-gigabyte hashing outside actor/runtime mutation lanes. Only the
revision- and fingerprint-checked source-observation transaction belongs in the serialized
library mutation section. A missing canonical digest-and-size match must remain
`verifiedUnmatched` for the default verify-only intent. The separate
`addReference` intent may create a referenced-only canonical image only when the
request is bound to the exact prior `verifiedUnmatched` fingerprint, digest, and
byte count and the helper independently revalidates the current file. That image
must remain unknown, `Action Required`, without a managed ISO path, recipe,
profile, extracted assets, integrity claims, or boot publication. If the digest
already exists, attach the verified reference to that canonical image instead of
creating another one.

Preserve command-bound receipt lookup before descriptor hashing and mutable
source preflight. The final transaction gate must revalidate descriptor authority,
check cancellation/deadline, insert the immutable receipt, and then commit with
completion winning over late cancellation. New receipts use their versioned
payload for exact response timestamps; the indexed decision time remains an
integrity/retention field. The current catalog schema is 16. Schema-12 receipts
bind request intent and admission evidence within the migration history; legacy
result-only schema-11 receipts remain readable only as explicitly supported
verify-only requests.

Useful focused filters while editing this path are:

```sh
swift test --filter SourceObservation
swift test --filter ReadOnlyISODescriptorVerifier
swift test --filter SourceRefreshTests
```

These focused commands do not replace `make check` or the explicit generated-app
build gate before handoff.

## Xcode project and archives

Generate or open the project with:

```sh
xcodegen generate --spec project.yml
open PXEStudio.xcodeproj
```

`Scripts/build-app.sh` is the canonical archive path. It attempts an unsigned
`arm64 x86_64` local build first and falls back to an explicit arm64 archive
when the selected Xcode toolchain cannot link its universal Swift
compatibility libraries. Set `SIGN_IDENTITY` and optionally `TEAM_ID` for
Developer ID signing. It retains timestamped archives and preserves the
previous app as a backup.

For the private no-team helper lane, use `Scripts/build-local-helper-installer.sh`.
It is intentionally separate from the Developer ID scripts, builds a universal
`arm64 x86_64` app/helper set with the selected supported toolchain, pins the
exact app/helper CDHash for each architecture in a root-owned schema-v2 pairing
manifest, and emits an unsigned package with installation-time ownership checks
that still requires explicit administrator installation. The private package
quiesces its exact launchd runner before replacement and uses an explicit
non-relocatable, strict-identifier, atomic component policy so audited rollback
packages are not skipped merely because their bundle version is lower. The
private lane uses the exact root-owned legacy LaunchDaemon package contract; the
Developer ID lane retains `SMAppService`.

`Scripts/notarize.sh` accepts only a valid Developer ID Application build. It retains the submitted zip so the exact notarization input can be audited.

## Reproducing boot components

`Scripts/build-dnsmasq.sh` downloads the pinned 2.93 source archive, verifies it, builds both host architectures with the reduced feature set, verifies the output hash, and installs it only after all checks pass. The expected binary pin was produced using Xcode 27 / Apple clang for a macOS 26 deployment target; a toolchain change requires deliberate manifest review.

`Scripts/fetch-boot-assets.sh` downloads the official iPXE 2.0.0 signed bundle and wimboot 2.9.0 release, verifies the release bytes, then verifies each boot-critical artifact before copying it into the runtime directory.

Do not casually update versions or hashes. Inspect upstream release notes, licensing, Secure Boot signatures, and the generated configuration first; then repeat the complete VM and hardware matrix.

## Controlled data-plane testing

Before any real PXE test:

1. Use an isolated wired layer-2 test network.
2. Confirm a separate router is the only device issuing DHCP address leases.
3. Record the selected interface, numeric IPv4 address, subnet, and current link state.
4. Run the application's diagnostics and dnsmasq configuration validation.
5. Capture UDP 67/68/69/4011 and TCP 8080 traffic with tcpdump or Wireshark.
6. Prove SeaBIOS and OVMF paths in a VM before attempting physical hardware.
7. Confirm every listener and temporary share disappears on stop and process termination.

The explicit daemon preflight accepts a JSON launch configuration:

```text
PXEStudioDaemon --preflight CONFIG.json
```

Real system/network work begins through the authenticated XPC start request and is for isolated engineering tests until the hardware matrix passes. Never use full-DHCP behavior on a normal LAN; v1 does not support it.

## Release acceptance still required

Source-level tests are not evidence that firmware will boot. Retained Q1 Linux
and Q2 Windows protected-SMB attended and unattended QEMU routes now exist.
Product acceptance still needs the remaining
firmware dimensions, OVMF/physical Secure Boot, representative real x86-64
hardware and Ethernet, macOS firewall/lifecycle/address-change/concurrency
coverage, final-candidate repeats, a 24-hour soak, and the final release audit.

Terry's personal R0 additionally requires a reproducible ad-hoc-signed
app/helper set, explicit administrator approval, a declared supported host
architecture, and retained install, replacement, rollback, interruption, and
removal evidence on that supported Mac. Developer ID signing, notarization,
stapling, public Gatekeeper acceptance, and clean macOS 26/27 testing—including
Intel macOS 26—belong to the optional future public-distribution lane.

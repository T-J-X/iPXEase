# S08P Sparkle pre-identity fixture increment — 2026-08-11

## Result

`PASS (bounded pre-identity subset)`: the pinned Sparkle 2.9.5
`sign_update` tool produced and verified an ephemeral Ed25519 archive
signature, and rejected a tampered archive and malformed signature. No
production keychain item, feed, appcast, install, or update was enabled.

## Retained source and dependency boundary

The selected Sparkle dependency and trust boundary are recorded in
[`ADR-0011-sparkle-updater-trust-boundary-2026-08-11.md`](../adr/ADR-0011-sparkle-updater-trust-boundary-2026-08-11.md):
Sparkle 2.9.5, revision `79bc9e8`, SwiftPM checksum
`34b9b2071f3de0012eca3faa3a9290bb94e62131e9a74f6dc91514a000097a6c`, no
direct app network entitlement, no public feed, and no automatic update.

The ephemeral fixture used the resolved
`.build/artifacts/sparkle/Sparkle/bin/sign_update` binary and a generated
32-byte Ed25519 seed held only in a temporary directory. The command results
were:

```text
Sparkle sign_update positive verify: PASS
Sparkle tampered archive rejection: PASS
Sparkle malformed signature rejection: PASS
```

Existing beta-5 canonical source regression also passed the controller and
release-tooling tests, including HTTPS/credential/query/fragment fail-closed
feed validation, strict monotonic build admission, no-update informational
handling, installation preparation/deferral, appcast signature completeness,
unsafe archive-path rejection, and refusal to create a production private key.

## Remaining S08P/S08A/S08B boundary

This increment does not claim the complete S08P matrix: current-identity
fixture coverage for signed delta/symlink handling, replay/downgrade,
interruption recovery, offline behavior, and rollback still requires retained
evidence. S08A final-identity integration and S08B installed signed update,
feed/key custody, clean-machine failure, and rollback remain open. No feed or
update claim is unlocked by this record.

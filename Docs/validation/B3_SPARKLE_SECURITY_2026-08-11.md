# B3 Sparkle dependency and security review

Date (UTC): 2026-08-11

## Scope

This is a narrow security-diff review of the R0 Sparkle 2.9.4 → 2.9.5
dependency refresh and its license/provenance records. It is not a claim of a
fresh repository-wide security scan.

## Evidence

* Official release: [Sparkle 2.9.5](https://github.com/sparkle-project/Sparkle/releases/tag/2.9.5).
* Resolved revision: `79bc9e872948e47877e76f194cb0c8e0412b0b90`.
* Official SPM artifact checksum:
  `34b9b2071f3de0012eca3faa3a9290bb94e62131e9a74f6dc91514a000097a6c`.
* All existing NIO, Atomics, Collections, and System pins are unchanged.
* The Sparkle license text was fetched from the 2.9.5 tag and retains the
  previously recorded SHA-256.
* SwiftPM resolution, Xcode package resolution, SwiftPM debug build, Xcode
  Debug/Release builds, and the Xcode test build passed under Xcode beta 5.
* The SwiftPM test floor passed: 672 tests (21 integration, 178 app, 389
  service, 84 core), including the qualification-evidence contract tests.

## Review result

`PASS` for the scoped dependency diff. No new PXEase source code, app network
entitlement, feed URL, public key, automatic update setting, or update
authorization path was introduced by this change. The exact pinned artifact is
reproducible from the lockfiles and its checksum was independently verified.

The residual Sparkle trust boundary is recorded in
[ADR-0011](../adr/ADR-0011-sparkle-updater-trust-boundary-2026-08-11.md): the
prebuilt/package-manager Downloader.xpc is not sandboxed. This remains an
accepted R0 integration boundary with no signed/public feed enabled yet; it is
not a finding to be hidden by the dependency refresh.

## Open gates

* S08P/S08A/S08B: final identity-specific installer/downloader wiring and
  signed-update proof remain open.
* B-T3: the 672-test SwiftPM/native non-UI floor and Xcode test build are PASS;
  the isolated UI runner bootstrap is inconclusive.
* B-T4a: direct beta-5 UI surface/inertness smoke is recorded; the formal UI
  matrix and live data-plane acceptance remain open.
* R/T: signed installed update, tamper/replay/downgrade, interruption/offline,
  and rollback evidence remain mandatory before final freeze.

# Trusted recipe-pack specification

## Goal and trust boundary

PXE Studio recipes are declarative data. A recipe pack cannot contain or invoke executable plugins, shell commands, scripts from imported media, installers, activation tools, or arbitrary system paths. It may describe detection, extraction into PXE Studio's managed support/library roots, boot arguments, and generated iPXE templates constrained by the application schema.

## Pack envelope

Each canonical manifest contains:

- schema version, pack ID, semantic version, created date, provenance, publisher ID;
- minimum/maximum PXE Studio and recipe API versions;
- content SHA-256, signature algorithm/key ID/signature, and trust policy;
- release notes and optional superseded pack/version;
- recipes and hashes for every managed support asset.

The bundled core pack is sealed by the signed application bundle and still has a computed digest. Downloaded packs require a pinned trusted signing key. Community manifests are disabled by default and cannot become trusted merely because transport used HTTPS.

## Recipe schema

A recipe declares stable ID, family/product/variant, release predicates, architecture, BIOS/UEFI modes, explicit Secure Boot policy, required/optional path predicates, metadata predicates, kernel/initrd/WIM roles, extraction rules, installation-source strategy, bounded kernel arguments, generated-script strategy, readiness tier, limitations, and fixture IDs.

Path patterns are relative, normalized, case policy is explicit, and `..`, absolute paths, alternate separators, NUL/newlines, and symlink traversal are rejected. Required assets must be regular and non-empty and receive digest records after extraction. Script rendering uses typed arguments and managed URLs; recipe text cannot inject raw iPXE statements.

## Install/update/rollback

1. Download or load to a temporary managed path.
2. Bound size/count/depth and parse strictly.
3. Verify content digest and signature against policy.
4. Validate API/application range, IDs, paths, predicates, and support assets.
5. Run static fixture compatibility tests for the candidate pack.
6. Commit pack metadata/assets atomically while retaining the previous active version.
7. Switch the active pointer transactionally.
8. Re-detect affected images; never promote without fresh readiness validation.

If activation or revalidation fails, select the previous verified compatible pack. Never fall back to an unverified pack. Pack removal is blocked while it is active or referenced by the only known recipe for a catalog image.

## Readiness tiers

- **Ready:** exact supported release/layout and complete installation-source strategy pass deterministic validation; physical boot proof is still reported separately.
- **Experimental:** deterministic layout and script evidence exists, but hardware/installer acceptance is incomplete. Experimental entries are opt-in and never described as proven.
- **Action Required:** media is detected but complete payload/staging/source requirements are absent.
- **Unsupported:** detection is insufficient, architecture/firmware is incompatible, or policy explicitly rejects the media.

Secure Boot requires verified trust policy for every child payload. A signed iPXE shim does not make an imported kernel/initrd/WIM trusted. Each qualification binds exact bootstrap and media qualification IDs, file hashes, Authenticode digests where present, signer/issuer metadata, firmware-trust limitations, and an activation state. Unsigned payloads such as Ubuntu's initrd must be labelled as server-integrity-bound rather than signed. Activation requires retained Q2 evidence for the exact firmware database, entire loaded chain, and intended entrypoint.

## Core and derivative policy

Ubuntu/Debian support is preserved and strengthened with release/layout fixtures, complete non-empty asset checks, and installation-source arguments. Core pack 1.1 adds one digest-qualified Windows 11 IoT Enterprise LTSC 2024 recipe: exact build/language/edition metadata, BCD/SDI/boot WIM assets, deterministic wimboot destinations, and a session-scoped read-only SMB installation source. No filename or generic Windows layout can match it. Fedora remains Action Required until a complete Anaconda tree and `.treeinfo`/stage2 strategy is staged. Arch remains Action Required until the complete archiso payload and release-specific HTTP arguments are staged.

Named derivatives require separate recipe IDs and representative official-layout fixtures:

| Distribution | Initial honest state | Promotion evidence |
|---|---|---|
| Bazzite | Action Required | Exact Fedora Atomic image type/release detection, kernel/initrd/rootfs layout, ostree/live source strategy, firmware and child-payload trust policy. |
| CachyOS | Action Required | Exact archiso derivative layout, microcode/initramfs ordering, complete payload source, BIOS/UEFI policy, release fixture. |
| Pop!_OS | Action Required | Exact Ubuntu-derived release and NVIDIA/Intel variant detection, casper/rootfs layout, arguments, firmware and Secure Boot policy. |
| Nobara | Action Required | Exact Fedora-derived edition/release detection, Anaconda/live payload strategy, firmware and trust policy. |

Parent-family matching is evidence for detection only and never sufficient for Ready. Current Fedora-, Arch-, and Ubuntu-derived projects use explicit recipe IDs and limitations rather than inheritance that silently widens support.

## Tests

Tests cover malformed envelopes, duplicate IDs, unsafe paths, unsupported API ranges, bad digest/signature, transactional install failure, rollback, missing/empty/symlink assets, stale digests, architecture/layout mismatch, script injection, and named-distribution fixtures. Fixtures are synthetic redistributable directory trees plus small metadata excerpts; tests do not download or redistribute ISOs.

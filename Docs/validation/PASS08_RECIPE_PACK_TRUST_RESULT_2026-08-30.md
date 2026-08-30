# Pass 08 trusted recipe-pack result — 2026-08-30

**Disposition:** `PASS` for the implemented recipe-pack trust and lifecycle
boundary at the selected source state. This is engineering and contract
evidence; it does not broaden image-family, physical-client, Secure Boot, or
release-package claims.

## Identity and scope

- Selected predecessor commit:
  `30c8eb7421c3d47d499bd18b1b2044b285e9a59e`.
- Historical Q1/Q2 authority remains immutable Build 95, package SHA-256
  `48e33a588797dcd2b7e4dfabc9d52e08570139695f516e5ad919c3bba19b8899`.
- Installed post-Q2 baseline remains Build 97, package SHA-256
  `c5639bffbc3852285bfbeb268286732db4e02d218785b5c1ca974a1cb4ae33c5`.
- Pass 08 did not replace, replay, or relabel either live authority.

The result covers canonical signed-manifest verification, support-asset
closure, compatibility and exact-recipe matching, immutable managed storage,
versioned installation, activation, rollback, removal, restart stability, and
catalog/publication failure handling.

## Accepted trust boundary

1. Publisher trust is Ed25519 verification over canonical exact manifest
   bytes. A digest, canonicalization, signature, support-asset, compatibility,
   or semantic-version mismatch fails closed.
2. A recipe is usable only with its exact recipe identifier, exact signed
   recipe-manifest digest, provider identifier, provider-manifest digest,
   architecture, release/layout match, and complete required assets.
3. Installed pack versions are immutable. Installation is idempotent for the
   same exact bytes; an identity collision or changed bytes are rejected.
4. Activation and rollback are explicit revisioned mutations. A changed active
   pack re-evaluates Ready images and demotes any image no longer admitted.
5. A catalog commit failure cleans up the uncommitted managed pack rather than
   leaving an orphan that can later impersonate installed authority.
6. Restart restores the catalog-selected exact version; it does not infer a
   newer or broader recipe from files on disk.
7. Removal is revision-bound and cannot silently remove the active or otherwise
   referenced version.
8. The Pass 08 campaign/publication work now includes the exact provider and
   recipe manifest identities in each route admission. A pack rollback or
   change admits only routes whose accepted evidence matches the resulting
   exact manifest.

## Verification

Focused recipe verification completed with 12 passing tests:

- 5 trusted recipe-pack contract and matching tests;
- 4 managed lifecycle, activation, rollback, restart, and failure-cleanup
  tests;
- 3 app presentation and authorization-path tests.

The complete repository command `swift test --no-parallel` subsequently
completed with exit code 0. The package lane retained one pre-existing declared
macOS 27 beta loopback known issue; it is unrelated to recipe trust.

## Limits carried forward

- A valid recipe never substitutes for qualification evidence, a matching
  campaign, successful publication, or a client boot.
- User-local trust does not become publisher authenticity.
- Gemma may suggest a draft recipe, but it cannot bind or activate one.
- Secure Boot remains independently `OPEN / fail-closed unsupported` until the
  exact positive chain and deferred physical frozen-candidate route pass.


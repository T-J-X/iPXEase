# Artifact integrity incident

## Signal

Use release channel, verification stage, expected public digest identity, and aggregate result. Never log signed URLs, storage credentials, licence keys, or customer download tokens.

## First safe actions

1. Disable new downloads independently from checkout and licensing.
2. Mark the affected release recalled; do not silently substitute another artifact.
3. Compare manifest, signature, object metadata, and immutable release identity from trusted systems.
4. Preserve the suspect object and evidence without making it publicly downloadable.

## Recovery and evidence

Publish only after the release owner verifies the full artifact chain and cache invalidation. Test recalled, expired, unauthorized, and authorized download paths. Record digests, release identity, UTC times, switch state, and approver.

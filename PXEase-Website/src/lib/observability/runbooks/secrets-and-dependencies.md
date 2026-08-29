# Secret or dependency incident

## Signal

Act on verified secret findings or dependencies with a reachable exploitable path. Alert evidence must contain finding class and affected component only, never the secret value.

## First safe actions

1. Revoke and rotate the credential through its owner; do not paste it into chat, tickets, logs, or commits.
2. Disable the affected capability and invalidate sessions or signed links when their trust is in doubt.
3. Preserve commit, build, and deployment identities, then remove public artifacts or source maps that contain the material.
4. For dependencies, confirm reachability and use the latest stable mutually compatible fix; never bypass peer constraints.

## Recovery and evidence

Re-scan history, current source, build output, logs, telemetry, and source maps. Prove the old credential no longer works and the fixed dependency path passes regression tests. Record redacted finding IDs, release identity, UTC times, affected capability, and owner approval.

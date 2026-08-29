# Content Security Policy incident

## Signal

Use directive, disposition, browser family, and a coarse first-party or third-party source class. Strip document URLs, query strings, DOM samples, user identifiers, and inline content before aggregation.

## First safe actions

1. Separate report-only noise from enforced violations and known browser extensions.
2. Correlate the first occurrence with a release and approved third-party inventory.
3. If exploitation is plausible, disable the affected integration and preserve sanitized samples.
4. Do not loosen the policy globally to clear the alert.

## Recovery and evidence

Reproduce with a clean browser, verify critical flows under the enforced policy, and prove no sensitive route loads disallowed analytics or replay code. Record sanitized directive/source classes, release identity, UTC times, and the narrow policy change if approved.

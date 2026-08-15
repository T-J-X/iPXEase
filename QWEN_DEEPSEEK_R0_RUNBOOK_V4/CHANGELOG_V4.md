# V4 Changelog

## Safety / reproducibility
- Added Qwen executable/version and effective execution-context capture.
- Added optional deterministic Qwen permission profile.
- Replaced Pass 12 Auto with Auto-edit.
- Added uniform JSON evidence-manifest schema and semantic contract.

## Gate correctness
- Replaced ambiguous "S00–S44" complete-map language with all 49 named rows.
- Fixed Pass 02 prerequisite to use the currently active Q0 Human Gate.
- Preserved conditional/OUT distinction.

## Final lane
- Pass 13 no longer claims S40–S44 before the soak.
- Added immutable `candidate-freeze.json`.
- Added explicit `HG-S39-BEGIN`.
- Made S39 observer resumable across Qwen sessions.
- Moved S40–S44 to post-soak Pass 15.
- Split remote fetch, push, merge/master and tag/freeze into separate gates.
- Added fresh-clone qualification of the final synchronized remote commit.
- Added post-tag Section 19.1 final adjudication.

## Budget
- Removed fixed-dollar recommendations as stable truth; official pricing must
  be rechecked before funding.

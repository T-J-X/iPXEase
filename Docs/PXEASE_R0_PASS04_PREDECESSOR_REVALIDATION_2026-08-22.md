# Pass 04 predecessor revalidation — 2026-08-22

## Disposition

The accepted Pass 03/S20 result remains an immutable historical PASS. Its
manifest and adjudication are not rewritten. Current authority verification
passes, while current full artifact verification fails because seven manifest
entries reference mutable installed, publication-generation, or source-tree
paths that changed after the accepted transaction.

PASS status, authority integrity, retained artifact integrity, and current live
identity are therefore reported separately.

## Accepted record

- Evidence root:
  `/Users/terry/Documents/PXE-Evidence/2026-08-22/q0-s20-91cbedb-20260822T183310Z-c8e7f412`
- Manifest: `evidence-manifest.json`
- Manifest SHA-256:
  `96bcb48a75dd8ce4df232a394e305921da75b104403739b8d864edefbc0855ef`
- Product transaction source:
  `91cbedbf0a0cc84f03921d499c096dd55ff6bed8`
- Published adjudicator:
  `dbd1c41cb4187fed12bbe0987f2cbe2c847dfb48`
- Historical status: `PASS_03 / S20 PASS`

## Current validation results

Authority-only command:

```sh
python3 CODEX_LUNA_R0_RUNBOOK_V10/validate_evidence_manifest.py \
  /Users/terry/Documents/PXE-Evidence/2026-08-22/q0-s20-91cbedb-20260822T183310Z-c8e7f412/evidence-manifest.json \
  --verify-authority \
  --repo-root /Users/terry/Documents/PXE
```

Result: `PASS (authority verified)`.

Full artifact + authority command currently stops at artifact 43:

```text
FAIL: $.artifacts[43].sha256:
manifest=fd01b34718d9b0e0eef8038a578024ed590c1a850ef89a9b55eb98385ce94594
actual=a95a200575ebcd2a42037a5d8b6ea6ebdac81c7b429f793dae91ff318a84e6a6
```

A complete read-only audit recomputed all 55 artifact entries: 48 match and
seven do not match the current mutable path state.

| Index | Kind | Current result | Reason |
|---:|---|---|---|
| 43 | `INSTALLED_APP_EXECUTABLE` | hash changed to `a95a200575ebcd2a42037a5d8b6ea6ebdac81c7b429f793dae91ff318a84e6a6` | a newer exact app candidate is installed |
| 44 | `INSTALLED_HELPER_EXECUTABLE` | hash changed to `74ef4ef3bb45868d255d8ece41c26391374ce46e4e1a25dbf862e5200f5c78de` | the paired newer helper is installed |
| 45 | `HTTP_SERVICE_EXECUTABLE` | hash changed to `d9b05f336e9878dcae293aae3d4687d9d148f6cb6c44f68c6937125e69188a87` | the paired newer HTTP child is installed |
| 49 | `SELECTED_IMAGE_RESOURCE` initrd | old generation path absent | live publication generation rotated |
| 50 | `SELECTED_IMAGE_RESOURCE` vmlinuz | old generation path absent | live publication generation rotated |
| 51 | `SELECTED_IMAGE_RESOURCE` source ISO | old generation path absent | live publication generation rotated; the managed source ISO remains separately hash-bound |
| 54 | `MINI_TFTP_SERVE_BOUNDARY_SOURCE` | source hash/size changed | current product source changed after S20 |

The current managed image remains:

- path:
  `/Users/terry/Library/Application Support/PXEase/Library/Images/DC150B4A-26CA-4D34-885A-35379FBE5543.iso`
- byte count: `6655619072`
- SHA-256:
  `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e`

## Adjudication rule

Do not relabel the accepted S20 result as failed, and do not report the current
artifact verification as PASS. The failure is a retained-evidence design
contradiction caused by absolute mutable artifact references. Pass 04 binds the
new installed pair, current publication, current source, and fresh UEFI
transaction independently.

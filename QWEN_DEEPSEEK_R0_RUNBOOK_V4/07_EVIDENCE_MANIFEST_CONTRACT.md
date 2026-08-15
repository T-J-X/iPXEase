# Evidence Manifest Contract — V4

Every pass and rerun must create `evidence-manifest.json` under its unique
immutable evidence root and validate it against
`07_EVIDENCE_MANIFEST_SCHEMA.json`.

## Minimum semantic rules beyond JSON validation

1. `PASS` is forbidden if required cleanup is not `PASS`.
2. `PASS` is forbidden while the redaction scan is `FAIL` or `PENDING`.
3. A gate claim must appear in `gate_ids`; do not bury gate closure in notes.
4. `OUT_OF_SCOPE` is not `PASS`.
5. A conditional row must record its frozen predicate and basis.
6. A Human Gate must record label/target/status without secret material.
7. Every command that materially supports the result records expected vs
   observed outcome and exit status.
8. Every retained artifact is SHA-256 bound.
9. Source-changing reruns reference prior evidence through `supersedes`; prior
   evidence remains immutable.
10. Candidate-lane manifests populate the `candidate` identity and must match
    the Pass 13 freeze record byte-for-byte for all frozen fields.
11. A Qwen/CLI/tooling change during Passes 13–15 must be called out explicitly.
    If it can affect behavior/evidence, invalidate and requalify the affected
    lane rather than silently continuing.
12. Never store passwords, product keys, one-time credentials, private signing
    keys, tokens, secret-bearing command lines or unrestricted sensitive PCAP
    payloads in the manifest.

## Working-tree fingerprint

A reproducible status fingerprint may be generated from a normalized
`git status --porcelain=v1 --untracked-files=all` capture and SHA-256. Record
the raw status separately only when it contains no secret-bearing path names.

## Authority fingerprints

Where practical, record SHA-256 for the authority files actually used. If a
file is intentionally not hashed, use `null` rather than inventing a value.

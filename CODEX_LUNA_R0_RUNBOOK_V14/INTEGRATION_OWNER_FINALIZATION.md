# Integration-owner finalization

Only perform this procedure after the final Pass 09 source, documentation, and
evidence set are immutable and independently inspectable. It does not authorize
a push, evidence deletion, or release claim.

## 1. Resolve, do not guess

Starting from a preserved dirty-worktree inventory:

1. Identify the last accepted **native Pass 09 source commit**. Exclude a
   website-only commit or later Pass 10 work unless current authority explicitly
   adopts it as Pass 09 closure.
2. Verify the commit exists and derive its tree with Git; do not transcribe a
   tree from prose.
3. Create one documentation-content commit that contains the final Pass 09
   result, evidence index, limitations, control ledger, V14 route, validator,
   and accepted follow-up reconciliation. This may follow the source commit.
4. Fetch normally and record the `origin/master` commit observed at this
   integration boundary. Do not force, rewrite, or claim a remote state from a
   stale tracking ref.
5. Resolve the absolute retained evidence root. Validate its manifest and
   retained artifact hashes with the current evidence contract.
6. Compute SHA-256 values from the exact four Pass 09 documents and evidence
   manifest; never copy a hash from an earlier revision.

If any artifact is missing, mutable, internally inconsistent, or attributable
to a different candidate, leave the state pending and write an exact blocker.

## 2. Complete the central identity file in a separate attestation commit

After the documentation-content commit exists, edit only
[`PASS09_FINAL_IDENTITY.env`](PASS09_FINAL_IDENTITY.env) for the V14 identity
values and commit that edit separately. This two-commit shape avoids asking an
identity file to contain its own eventual commit/tree/hash:

- set source/document commits and their derived trees;
- set the documentation-content commit as the observed integration boundary;
- set the absolute evidence root and evidence-manifest SHA-256;
- set hashes for result, evidence index, limitations, and control ledger;
- use an ISO-8601 UTC value such as `2026-08-31T12:34:56Z`;
- use a shell-safe accountable operator identifier;
- only after all fields verify, set `PASS09_FINAL_STATE` to `FINALIZED`.

The documentation and remote fields identify the immutable content boundary.
The later attestation commit must contain only the completed identity file and
retain that boundary as its immediate parent. Push both commits together or
otherwise avoid publishing a transient packet that claims finalized state
while the identity file is still pending.

## 3. Validate

From `/Users/terry/Documents/PXE` run:

```sh
bash CODEX_LUNA_R0_RUNBOOK_V14/validate_v14.sh
bash CODEX_LUNA_R0_RUNBOOK_V14/validate_v14.sh --require-final
```

Strict validation checks placeholder removal, SHA syntax, Git commit/tree
relationships, document hashes from Git blobs at the declared documentation
commit, a clean fully tracked V14 packet, an exact committed identity blob in
an immediate env-only child of the documentation commit, byte-identical
non-identity packet files at HEAD and the documentation commit,
evidence-root/manifest presence and hash, remote/attestation ancestry, prompt
coverage, links, manifest inventory, and shell syntax. A failure remains a
blocker; do not weaken the validator to make the packet green.

## 4. Produce deterministic outputs

Choose a new, explicit, existing absolute directory outside the runbook. The
finalizer refuses pre-existing output files:

```sh
bash CODEX_LUNA_R0_RUNBOOK_V14/finalize_v14.sh \
  --output-dir /absolute/existing/output-directory
```

It creates:

- `V14_PACKAGE_SHA256SUMS.txt` for every authored package file;
- `CODEX_LUNA_R0_RUNBOOK_V14.zip` with sorted paths and fixed ZIP metadata;
- `CODEX_LUNA_R0_RUNBOOK_V14.zip.sha256` as the detached archive hash.

The hash list is injected into the archive as
`CODEX_LUNA_R0_RUNBOOK_V14/V14_PACKAGE_SHA256SUMS.txt`; it is intentionally not
generated in the source directory while identity is pending.

The finalizer captures one verified `HEAD`, reads every authored payload from
that commit's Git blobs rather than mutable working-tree paths, rejects unsafe
tree modes, requires `HEAD` to remain unchanged, and reruns strict validation
before publishing the temporary outputs.

## 5. Independent review

- rerun strict validation from the exact packaged source;
- inspect ZIP member names and reject absolute paths, `..`, symlinks, or extras;
- independently verify the detached archive hash and every package hash;
- confirm no secrets, passwords, signing credentials, private media, or live
  evidence payloads entered the runbook archive;
- record the finalization command, output paths, UTC time, tool versions, and
  reviewer disposition in the integration handover.

Finalizing V14 packages instructions. It does not by itself close Build 98,
physical, soak, Pass 16, or R0.

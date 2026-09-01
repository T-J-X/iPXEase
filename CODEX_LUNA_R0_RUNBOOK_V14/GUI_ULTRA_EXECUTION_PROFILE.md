# Fresh-task Sol ultra / Fast execution profile

Use this profile for Passes 10–16 in the Codex desktop app.

## Task setup

- Model: `gpt-5.6-sol` when selectable.
- Reasoning effort: `ultra`, with Fast mode enabled when selectable; do not
  lower it merely to shorten a long-running campaign.
- Environment: the existing local saved checkout
  `/Users/terry/Documents/PXE`.
- Branch: `master` only.
- Never create a worktree, feature branch, detached checkout, or second copy for
  implementation. A fresh clone is allowed only when Pass 16 explicitly calls
  for a read-only reproducibility check in a separate exact directory.
- Network and filesystem mutations remain limited to the selected pass and its
  current Human Gates.

## Opening message contract

The task should begin by stating:

1. the selected pass and exact checkpoint;
2. the authority and skills being read;
3. the saved-checkout/`master` constraint;
4. the fact that concurrent user changes will be preserved;
5. the initial read-only inventory and fresh evidence-root plan.

The task then works autonomously within scope. It sends concise progress
updates at meaningful boundaries and does not leave a live operation silent.
Passwords, physical actions, remote pushes, and destructive cleanup remain
explicit gates where current authority requires them.

## Commit and remote discipline

- Group only coherent, verified changes.
- Before each commit, review the exact diff and prove it excludes unrelated
  concurrent work.
- Include exact tests/evidence in the stage record.
- Commit on `master`; do not rewrite, squash, amend accepted shared history, or
  force-push.
- Push only when the current remote Human Gate/user instruction authorizes it;
  fetch/reconcile first and require a normal fast-forward.
- Verify local commit/tree, fetched `origin/master`, and remote result. Do not
  use a push message alone as proof.

## Failure loop

```text
observe first failing boundary
→ retain failure evidence
→ scope the smallest repair
→ implement and run focused tests
→ allocate a new candidate if packaged bytes changed
→ create a fresh evidence root
→ restart every affected validation/live operation
→ record exact result
```

Never continue the old transaction after a semantic repair, splice artifacts
from multiple candidates, or turn a timeout/crash into an inferred PASS.

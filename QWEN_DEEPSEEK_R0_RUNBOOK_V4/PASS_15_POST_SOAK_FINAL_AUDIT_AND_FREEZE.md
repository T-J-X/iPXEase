# Pass 15 — Post-Soak Final Audit, Remote Freeze and Section 19.1

**Model:** DeepSeek V4 Pro  
**Reasoning:** Max  
**Approval:** Default; begin read-only  
**Purpose:** S40–S44 + required remote gates + immutable R0 freeze + final adjudication

```text
PXEase R0 — PASS 15: POST-SOAK FINAL AUDIT AND R0 FREEZE

Follow the V4 starter prompt, evidence-manifest contract, and 09_FINAL_FREEZE_FLOW.md.

This is skeptical evidence adjudication plus the exact authority-required final
release operations. It is not a feature-development pass.

PREREQUISITE

S39 must have an accepted PASS bound to the same Pass 13 freeze_id.
Revalidate candidate-freeze.json and all frozen fields before doing anything.

If source/package/app/helper/config/locks/toolchain/topology identity no longer
matches:
STOP. The frozen lane is invalid. Do not patch and reuse the old soak.

PHASE 1 — POST-SOAK S40/S42/S43/S44

Run the canonical final audit against the exact installed frozen candidate.

S40 FINAL INSTALLED MATRIX
- repeat every applicable R0 installed smoke and exact qualified path required
  by authority;
- no DerivedData substitute;
- exact app/helper/config/candidate identity.

S42 RELEASE/PACKAGE/UPDATE
- exact selected personal/local or public lane;
- artifact hashes, SBOM, licenses, source offer, receipts, update, rollback;
- personal lane proves its actual ad-hoc/Gatekeeper expectations;
- public Developer ID/notary/staple only when the frozen S36 predicate and
  credentials/authority permit it;
- ReleaseIdentity fields agree.

S43 DOCS/CLAIMS
- requirements, architecture, security, support matrix, limitations, release
  notes, evidence index, user/developer docs and installed product all agree;
- false-claim scan clean;
- no claim exceeds retained evidence;
- APICurrencyRecord/upstream advisory review is current as authority requires.

S44 STOP/UNINSTALL CLEANUP
- prove no PXEase listener/process/share/mount/temp user/credential/cache lock/
  stale active generation or unexpected owned state remains after canonical
  Stop/Quit/reboot/uninstall scenarios;
- do not kill the launchd-managed persistent root helper outside intended
  lifecycle merely to manufacture cleanliness.

Any source change required by S40/S42/S43/S44:
STOP, invalidate the candidate, return to the appropriate earlier pass, then
create a new Pass 13 freeze and new S39. Never patch after the soak and retain
the old S39 claim.

PHASE 2 — REMOTE SYNCHRONIZATION HUMAN GATES

Remote operations are separately authorized. Do not bundle them.

HG-R0-REMOTE-FETCH
Present exact remote/ref, current local/last-known remote state, reason,
risk/rollback and UTC evidence target. Terry must authorize the synchronization
fetch before remote synchronization is asserted. After approval perform only
the exact fetch and re-read state.

If a push is required:

HG-R0-REMOTE-PUSH
Present exact remote, branch, commits and push scope. Never force-push or
rewrite history. After approval push only that scope and verify remote state.

If master integration/merge is required:

HG-R0-INTEGRATE-MASTER
Present exact integration branch/commit, merge/fast-forward plan and rollback.
After approval perform only the authorized integration and verify final commit.

After any authorized integration:
- source commit must still represent the frozen candidate content;
- re-check ReleaseIdentity;
- if the content identity changed, invalidate the frozen lane.

PHASE 3 — S41 FRESH CLONE OF FINAL SYNCHRONIZED COMMIT

Only after authorized remote synchronization:
- clone the exact final remote commit into a fresh path;
- start from empty build state;
- install pinned/documented prerequisites only;
- deterministic generation/resolution;
- verify both lockfiles;
- run focused + canonical current tests, all intended UI, arm64
  Debug/Release/archive, production-content, SBOM/license/source-offer,
  package/signature and claim/document audits required by authority;
- prove no dependency on dirty/untracked local state.

S41 may be PASS only for the exact final synchronized commit.

Then reconcile S40/S42/S43/S44 artifacts back to that exact commit and
ReleaseIdentity. Rerun any final smoke whose identity relationship is not
authoritatively preserved.

PHASE 4 — COMPLETE 49-ROW AND SECTION 19.1 PRE-TAG ADJUDICATION

Independently enumerate all 49 exact IDs:
S00,S01,S02,S03,S04,S05,S06,S07,S08P,S08A,S08B,S09,S10,S11,S12,S13,
S14A,S14B,S15,S16,S17,S18,S19,S19N,S20,S21,S22,S23,S24,S25,S26,S27,
S28,S29,S30,S31,S32,S33,S34,S35,S36,S37,S38,S39,S40,S41,S42,S43,S44.

For each:
- authority;
- predicate/applicability;
- result classification;
- exact source/candidate/package/tool/runtime dimension;
- evidence path/hash;
- cleanup;
- supersession state.

Reject:
- stale/mismatched evidence;
- VM for physical;
- BIOS for UEFI;
- local ISO for PXE;
- source/unit tests for installed/live-provider claims;
- zero-test/interrupted results;
- non-executed conditional as PASS;
- Unsupported/OUT_OF_SCOPE as PASS.

Also walk every Section 19.1 statement individually.

If anything is still open, classify R0 STILL OPEN and stop before tagging.

PHASE 5 — IMMUTABLE TAG/FREEZE HUMAN GATE

Only when the pre-tag adjudication is fully satisfied:

HG-R0-TAG-FREEZE

Present:
- exact final synchronized commit;
- exact proposed immutable R0 tag name;
- exact package/app/helper/ReleaseIdentity hashes;
- exact evidence root;
- confirmation that no unresolved applicable gate remains;
- risk/rollback;
- explicit statement that the tag must never later be moved to another commit.

After Terry approves:
- create the exact authorized tag;
- push it only if separately included in the approved tag scope;
- verify local and remote tag resolve to the exact final commit;
- verify package/artifact/evidence identities again;
- record UTC and remote proof.

Do not publish appcast/feed/public artifacts unless their own Human Gate and
selected distribution scope authorize them.

PHASE 6 — FINAL SECTION 19.1 ADJUDICATION

Re-derive the final state from retained evidence one last time, including:
- all 49 named rows;
- all Section 19.1 statements;
- clean Git;
- intended commits pushed without history rewrite;
- immutable R0 tag/freeze;
- no user-owned source/media loss;
- no secret in retained evidence;
- final cleanup state.

Only then may the durable objective be classified:

R0 COMPLETE

Otherwise:

R0 STILL OPEN

and list the exact unsatisfied row/statement, invalid/missing evidence and next
named Human Gate.

Do not round up near-complete work.
```

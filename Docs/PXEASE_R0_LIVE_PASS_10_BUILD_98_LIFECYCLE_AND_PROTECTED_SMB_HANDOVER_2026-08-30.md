# PXEase R0 live Pass 10 handover — Build 98 lifecycle and protected SMB

Date: 2026-08-30  
Predecessor disposition: Pass 09 applicable native UX/UI scope `PASS`  
Pass 10 disposition: `PASS / CLOSED` (final Build 116 closeout 2026-09-04)

## Accepted predecessor

Read completely:

1. `Docs/validation/PASS09_RESULT_2026-08-30.md`
2. `Docs/validation/PASS09_EVIDENCE_INDEX_2026-08-30.md`
3. `Docs/validation/PASS09_LIMITATIONS_2026-08-30.md`
4. `Docs/validation/PASS09_CONTROL_LEDGER_2026-08-30.md`
5. `Docs/PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md`
6. `Docs/validation/BUILD97_POST_Q2_STARTUP_HARDENING_2026-08-29.md`
7. `CODEX_LUNA_R0_RUNBOOK_V14/README_FIRST.md`
8. `CODEX_LUNA_R0_RUNBOOK_V14/PASS09_FINAL_IDENTITY.env`
9. `CODEX_LUNA_R0_RUNBOOK_V14/FIRST_PROMPTS/PASS_10_FIRST_PROMPT.md`
10. `CODEX_LUNA_R0_RUNBOOK_V10/PASS_10_PRIVILEGED_HELPER_AND_APP_LIFECYCLE.md`

The final Pass 09 native source checkpoint is
`a99952844c2e9d1825a054200d3e35507fc82551`, tree
`6ec0b5fe14e622ead2b32f5620d04a3d95944128`. Its final documentation,
remote-boundary, and evidence hashes are centralized in
`CODEX_LUNA_R0_RUNBOOK_V14/PASS09_FINAL_IDENTITY.env`; do not substitute the
historical `f164f83d` closure or a later documentation commit for product
source identity.

## Historical authority that must not drift

Build 95 is the last immutable live protected-Windows SMB authority:

| Lane | Evidence root |
| --- | --- |
| Attended | `/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-controlled-diagnostic-smb-build95-20260829T091817Z/` |
| Unattended | `/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-unattended-smb-build95-20260829T110140Z/` |

Build 95 package SHA-256 is
`48e33a588797dcd2b7e4dfabc9d52e08570139695f516e5ad919c3bba19b8899`.
Build 97 is the installed post-Q2 startup-hardening baseline, not replacement
SMB evidence. No Build 96/97 result may be inherited by Build 98.

Preserve the proven Windows transaction order: bounded hash-bound media-layout
ISO, verified read-only/permanent VirtDisk attachment, protected one-time SMB
credential, temporary mapping and recursive/range verification, mapping
removal, deviceless authenticated UNC session, local Setup consuming the UNC
`install.wim`, and exact token/share/lease/mount/publication cleanup.

## Pass 10 mission

Create Build 98 through the complete product lifecycle, not by patching an old
bundle. Only after Build 98's exact package/install identity is closed may the
fresh protected-SMB client campaign begin.

### Stage A — freeze and build fresh Build 98

1. Require clean `master` at the pushed Pass 09 documentation tip and prove
   local `HEAD`, fetched `origin/master` and `git ls-remote origin master` are
   identical.
2. Start from the deliberately cleared repository `.build` cache. Do not copy
   an app/helper/framework from Build 95, 96 or 97.
3. Regenerate the Xcode project deterministically and run the complete release
   lifecycle for marketing version `0.1.0`, build number `98`, architectures
   `arm64 x86_64`. Use `/Applications/Xcode-beta 2.app` / Xcode 27.0
   (`27A5252f`) so the package matches the accepted Build 97 toolchain unless a
   separately reviewed toolchain change is recorded. Pass 09's final UI lane
   used `/Applications/Xcode-beta.app` (`27A5237l`); do not conflate those two
   identities in the Build 98 manifest.
4. Build the app, helper, HTTP executable, frameworks, resources, installer
   scripts and package as one coherent candidate.
5. Do not overwrite or delete prior `dist` packages. Use a new explicit Build
   98 output/evidence root. Read the final Pass 09 evidence manifest at
   `/Users/terry/Documents/PXE-Evidence/2026-09-01/pass09-control-contract-4281cbfe-20260901T053900Z/evidence-manifest.json`;
   its V10 execution-substrate result is truthfully `SUBSET`, while its indexed
   source/test/XCResult/trace evidence carries the bounded product dispositions.

### Stage B — manifest and package audit

Retain, at minimum:

- source commit/tree, branch, clean status and remote identities;
- macOS/Xcode/SDK/Swift/Rust/package-tool identities;
- generated-project and lockfile hashes;
- app/helper/HTTP/framework/resource SHA-256 values and architectures;
- app/helper identifiers, entitlements, plists, designated requirements,
  signatures and CDHashes;
- the exact root-owned app/helper pairing manifest and matching CDHashes;
- package path, size, SHA-256, version and payload/BOM inventory;
- independent package expansion with deep signature, script/source equality,
  ownership/mode and no-literal-AppleDouble checks;
- installer receipt identity and version 98;
- a machine-readable Build 98 manifest plus human-readable audit/result.

The project file itself was approximately 236 KB after Pass 09. Large
reproducible DerivedData/build caches are not product content and must not be
mistaken for repository or package size.

### Stage C — installed lifecycle and Offline proof

Qualify the exact whole package through fresh install/replacement, cold launch,
preflight, Start/Stop, Quit while Online, relaunch, owner disconnect, XPC
interruption, helper restart/failure, sleep/wake, network change, stale
transaction recovery, rollback and final cleanup dimensions required by S35.

Resolve macOS Local Network authorization truthfully. Do not automate around a
permission defect. Offline must leave no owned listener, temporary SMB role,
share, lease, broker, mount, token or transient publication. Preserve existing
user library/profile data and prove rollback rather than overwriting an
unclassified failure.

The Start Server control must retain native system toolbar glass and native
hover/press behavior in the installed candidate. Do not layer a custom painted
hover effect over the system compositor. Verify non-overlap and hit testing in
the installed app.

### Stage D — fresh Build 98 protected-SMB proof

After the exact installed candidate passes Stage C:

1. Perform the replacement Windows protected-SMB route **unattended first**
   against Build 98, with no guest keyboard, mouse, console, command, mapping,
   repair, or setup input.
2. Prove local Setup still uses the protected UNC `install.wim` while the
   verified read-only media-layout VirtDisk supplies stable layout semantics.
3. Bind request, generation, campaign, profile, image, answer bundle, recipe,
   package, helper/app pair, one-time token and cleanup identities.
4. Require signed/encrypted read-only SMB3 verification, owned share/lease
   counts, TCP 445 truth, broker truth and exact Stop cleanup.
5. Only after unattended acceptance, run an attended regression if current
   authority still requires one for the same immutable candidate.
6. Record Build 98 results as new evidence. Do not rewrite or supersede the
   immutable Build 95 evidence.

If Build 98 reveals an affected-path defect, retain the failed identity,
repair it through the full source/test/build/package lifecycle, increment the
build identity, and restart unattended first for the affected replacement
campaign. Never patch a built bundle in place or continue a tainted run.

The old unattended Windows image must remain intact until replacement evidence
is accepted. Acceptance is not deletion authority; any later removal requires
exact target resolution, a separate user instruction, recoverable handling
where practical, and separate authority before emptying Trash.

## Explicit deferrals

- Native account/sign-in/purchase recognition/activation/licensing/billing
  remains fail closed and is deferred to the reviewed pre-soak enablement
  phase.
- Representative physical laptop and Secure Boot proof remain Pass 14,
  immediately before Pass 15 soak.
- Test Boot remains disabled until a reviewed generic client-only launcher
  exists.
- Server-start latency optimization belongs to Pass 12. Capture attributable
  timing in Pass 10, but do not weaken the protected transaction or mix the
  performance refactor into lifecycle qualification.

## Completion boundary

Pass 10 closes only when one exact fresh candidate source/package/install
identity has complete manifests and package audit, the installed lifecycle and
Offline cleanup matrix is evidence-bound, and unattended protected SMB passes
against that exact candidate. Any authority-required attended regression must
also close after unattended acceptance. Close with limitations,
rollback/cleanup proof and an exact Pass 11 handover.

## Protected-SMB checkpoint — 2026-09-02

The fresh Build 116 protected-SMB replacement lane is now accepted. See
`Docs/validation/PASS10_RESULT_2026-09-02.md` for the exact package, source,
installed identities, evidence root, Windows first-logon result, authenticated
SMB proof, and complete transaction cleanup. The run passed the unattended-first
replacement requirement and preserved the Build 95 historical authority.

## Final S35 closeout — 2026-09-04

The exact installed Build 116 candidate has now passed the full applicable S35
lifecycle boundary. Direct evidence covers package/install equality, non-root
denial, root installation identity, reboot persistence, cold authenticated
readiness, two complete preflight/Start/Online/Image Library/Stop cycles, both
supported Quit paths, clean stopped-state persistence and 238 focused tests.
Destructive rows are labelled separately and inherit only from Build 103 where
the controlling lifecycle components are proven byte-for-byte unchanged.

The final result and evidence matrix are
[`validation/PASS10_S35_FINAL_2026-09-04.md`](validation/PASS10_S35_FINAL_2026-09-04.md).
Current authority does not require a duplicate attended Build 116 replay;
Build 95 remains the immutable historical attended/unattended authority.

Pass 10 is closed. Continue with
[`PXEASE_R0_LIVE_PASS_11_BUILD_116_UI_ACCESSIBILITY_HANDOVER_2026-09-04.md`](PXEASE_R0_LIVE_PASS_11_BUILD_116_UI_ACCESSIBILITY_HANDOVER_2026-09-04.md).
Pass 11 and later work must not be described as Pass 10 evidence.

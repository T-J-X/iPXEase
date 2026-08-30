# PXEase R0 live Pass 10 handover — Build 98 lifecycle and protected SMB

Date: 2026-08-30  
Predecessor disposition: Pass 09 applicable native UX/UI scope `PASS`  
Pass 10 disposition: `OPEN`

## Accepted predecessor

Read completely:

1. `Docs/validation/PASS09_RESULT_2026-08-30.md`
2. `Docs/validation/PASS09_EVIDENCE_INDEX_2026-08-30.md`
3. `Docs/validation/PASS09_LIMITATIONS_2026-08-30.md`
4. `Docs/validation/PASS09_CONTROL_LEDGER_2026-08-30.md`
5. `Docs/PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md`
6. `Docs/validation/BUILD97_POST_Q2_STARTUP_HARDENING_2026-08-29.md`
7. `CODEX_LUNA_R0_RUNBOOK_V13/PASS_04_TO_16_ROUTE.md`
8. `CODEX_LUNA_R0_RUNBOOK_V13/PASS_08_TO_16_STARTER_PROMPTS.md`
9. `CODEX_LUNA_R0_RUNBOOK_V10/PASS_10_PRIVILEGED_HELPER_AND_APP_LIFECYCLE.md`

The reviewed Pass 09 source checkpoint is
`f164f83dd0e5033f33e295ba7b234fa0b3152b32`, tree
`d5a89e5cbb9e955d3b9033e14ce0efc849d4563e`. Its final reviewed closure delta
from `3f716b98070f277819856c0efc4e621d2287b70d` is SHA-256
`809b8add6d1a9a80ebdcf4a766ba343f9392079cc87b316f2bd9df7b964db380`.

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
   98 output/evidence root.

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

1. Perform the attended Windows protected-SMB route against Build 98.
2. Prove local Setup still uses the protected UNC `install.wim` while the
   verified read-only media-layout VirtDisk supplies stable layout semantics.
3. Bind request, generation, campaign, profile, image, answer bundle, recipe,
   package, helper/app pair, one-time token and cleanup identities.
4. Require signed/encrypted read-only SMB3 verification, owned share/lease
   counts, TCP 445 truth, broker truth and exact Stop cleanup.
5. Run unattended only after attended passes. Preserve the same authority and
   prove no guest input through usable desktop, normal exit and cleanup.
6. Record Build 98 results as new evidence. Do not rewrite or supersede the
   immutable Build 95 evidence.

If Build 98 reveals an affected-path defect, classify it, repair it through the
full source/test/build/package lifecycle, increment the build identity, and
rerun attended before unattended. Never patch a built bundle in place.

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

Pass 10 closes only when one exact fresh Build 98 source/package/install
identity has complete manifests and package audit, the installed lifecycle and
Offline cleanup matrix is evidence-bound, and attended plus unattended
protected SMB pass against that exact candidate. Close with limitations,
rollback/cleanup proof and an exact Pass 11 handover.

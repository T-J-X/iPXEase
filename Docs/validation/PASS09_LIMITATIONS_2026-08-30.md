# Pass 09 limitations and deferrals — finalized 2026-09-01

This record separates accepted platform/tooling limits, deliberately disabled
product capabilities, and later R0 qualification gates. None may be converted
into a support, installed-candidate, hardware, or release claim.

## Accepted platform and evidence limitations

1. **VoiceOver spoken traversal is OPEN.** The final bounded attempt at
   `final-938de878/ui-voiceover-bounded-938de878-r1.xcresult` timed out while
   enabling VoiceOver and then lost the Xcode `testmanagerd` connection. No
   fresh PXEase crash was produced and VoiceOver was not left running. Source
   semantics, unique AX census, keyboard navigation, Full Keyboard Access,
   focus handoff, contrast, and accessibility-setting matrices passed; spoken
   traversal itself is not claimed. Earlier r33/r34 crashes remain historical
   diagnostics.
2. **AX Parent/Child is OPEN/no stable element.** Public XCTest does not expose
   a stable Parent/Child relation for the current native split-view hierarchy.
   The outer `NavigationSplitView` sufficient-element description is also
   unavailable. Exact app/window identity, unique window-scoped identifiers,
   containment, focus, and action results remain the automation authority.
3. **Native transient-menu action enumeration is inconsistent on Xcode 27.**
   `MenuButton` and `PopUpButton` can report no audited AX action after the
   exact native menu has genuinely opened and closed. The harness excludes
   only identifiers/types/signatures with separate action proof. It does not
   replace the native control or invent an AX action.
4. **One exact Xcode contrast sample is OPEN at a scroll edge.** Xcode reports
   “Contrast failed for Local test client” when `overview.testBoot` has only
   4.5 of its 16-point line crossing the bottom viewport edge. The bounded
   handler requires the exact identifier, value, issue signature, hittable
   anomaly, horizontal containment, bottom-only clipping, and visible ratio no
   greater than 0.5. Any changed fact fails closed. The campaign is therefore
   source-actionable accessibility PASS with this OPEN exclusion, not an
   unqualified contrast PASS.
5. **Animation Hitches serialization is OPEN.** Xcode 27 twice produced
   runaway growth/CPU while serializing. The retained 36-second trace is
   diagnostic and hash-bound; the bounded incomplete retry was removed only
   after retaining provenance. SwiftUI, Time Profiler, Reduce Motion, and
   Reduce Transparency captures independently passed the >250 ms hang/hang-
   risk interpretation. No Animation Hitches PASS is claimed.
6. **Exact per-route cold/warm performance attribution is OPEN.** The optimized
   `AnyView` destination host removes defensible concrete route anchors from
   Instruments' update table. The full two-cycle scenario was captured, but
   no route timings are inferred from enum order or expected sleeps.
7. **Final passing XCResults do not all contain explicit screenshot
   attachments.** Iterative frames/recordings document visual repairs; final
   bundles provide authoritative actions and assertions. Empty attachment
   exports and text limitation records are not mislabelled as publication
   screenshots. Installed-candidate publication media belongs to Pass 11.
8. **Performance traces precede the final onboarding test-authority delta.**
   They measure the same destination host, Network, hosted inspector, and
   accessibility topology. The later UUID-token-gated onboarding authority is
   default-off and grants no product capability. The traces remain causal
   local-source evidence, not an installed Build 98 baseline.
9. **The V10 evidence manifest is `SUBSET` at execution-substrate scope.** Its
   legacy canonical-PASS profile requires desktop apps, fast/ultra mode, MCP
   coordination, and parallel review to be disabled. Those were used and are
   recorded truthfully. Schema, semantics, authority, artifact, and canonical
   directory-tree verification pass; the independently adjudicated product
   evidence is not downgraded or inflated by falsifying execution metadata.

## Deliberately disabled capabilities

### Account, entitlement, licensing, and billing

Native Google, Apple, and email sign-in; website-purchase recognition;
activation; entitlement refresh; plan change; subscription management; and
cancellation remain unavailable. Settings shows local Bundle version/build
truth, “Not connected / Account services unavailable,” and “Not verified,”
with useful disabled reasons. No entitlement is an ordinary empty state and is
never inferred as Trial.

No endpoint, origin, OAuth client/redirect, issuer/audience, signing key,
Paddle/Keygen URL, browser-return inference, raw licence key, preview token, or
fabricated entitlement was added. A restrictive future billing state must win,
provisioning health remains separate from entitlement, and future mutations
require explicit server capabilities. This integration is Pass 14 immediately
before soak.

### Test Boot

Test Boot remains disabled because PXEase has no reviewed generic client-only
launcher. Qualification capture and historical fallback launchers are not
restored or treated as product capability. The final onboarding UI-test gate
does not change that authority.

## Later qualification gates

- Build 95 remains the immutable historical attended/unattended protected-SMB
  authority. Build 97 is the post-Q2 engineering baseline and was never a
  replacement client qualification.
- Pass 10 must create the complete fresh Build 98 app/helper/package/manifests,
  prove the installed lifecycle and Offline cleanup, run preflight immediately
  before Start, and execute the replacement protected-SMB run unattended
  first. Any required attended regression follows only after unattended
  acceptance.
- The old unattended Windows image remains retained. Replacement acceptance
  does not itself authorize deletion or emptying Trash.
- Pass 11 confirms the accepted UI in the exact installed candidate; it is not
  a second architecture/refactor pass.
- Representative physical laptop and exact Secure Boot predicates remain Pass
  14 immediately before the Pass 15 soak. QEMU, source tests, UI tests, the LG
  display, and rejection controls cannot substitute for physical positive
  proof.
- Developer ID/notarization, account services, physical-client breadth, 24-hour
  soak, fresh clone, and final release claims remain independent.

## Historical diagnostics

Permission/notification-contaminated, ambiguous-window, stale-query,
interrupted, replacement-process, and pre-fix results remain diagnostic.
Successful early custom-inspector candidates that encountered external
`com.apple.UserNotificationCenter` UI are causal evidence, not clean
publication evidence. No historical result is upgraded merely because its
source repair later passed elsewhere.

The six route-cycle bundles named in the Pass 09 handover and the old
negative-coordinate-display failures remain OPEN diagnostics. The user later
confirmed the powered-off LG/display arrangement; exact-app/window binding and
fresh main-display campaigns—not a display assumption—provide final authority.

The off-tree `/tmp/pxease-pass09-r84-swift` run is also diagnostic: compilation
succeeded, but Xcode 27 did not resolve Sparkle when loading two app test
bundles from that scratch path. The supported repository check and Xcode lanes
remain the accepted verification paths.

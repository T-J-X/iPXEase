# Pass 09 limitations and deferrals — 2026-08-30

This record separates accepted platform/tooling limits, deliberately disabled
product capabilities and later R0 qualification gates. None may be converted
into a support or release claim.

## Accepted platform and evidence limitations

1. **VoiceOver runtime automation is OPEN.** Two bounded attempts, r33 and r34,
   ended in a macOS/Xcode `testmanagerd` SIGSEGV while querying VoiceOver. The
   app's source semantics, unique AX census, keyboard route, Full Keyboard
   Access, focus handoff, contrast and accessibility-setting matrices passed;
   spoken VoiceOver traversal itself is not claimed.
2. **AX Parent/Child is OPEN/no element.** The public XCTest surface does not
   expose a stable Parent/Child relation for the current native split-view
   hierarchy. The outer `NavigationSplitView` sufficient-element description
   is also unavailable. Window-scoped unique identifiers and containment are
   the accepted automation authority.
3. **Native transient-menu action enumeration is inconsistent on Xcode 27.** A
   `MenuButton` or `PopUpButton` can report no audited AX action after the real
   native menu has opened. Separate exact-process action tests prove the
   Network picker and compact image popovers. No fabricated AX action or
   AppKit replacement was added merely to satisfy the audit.
4. **Final passing XCResults contain no explicit screenshot attachments.** The
   retained iterative attachments and recordings document visual repairs;
   final r71–r77 provide authoritative actions and assertions. Empty export
   manifests remain visible. Publication-quality screenshots are withheld
   until an exact installed Build 98 checkpoint exists.
5. **Instruments traces precede the last accessibility-only copy/semantics
   refinements.** They measure the same hosted-inspector, navigation and
   Network topology and show no reported bounded hitches/hangs; they are not an
   exact installed-Build-98 performance baseline.

## Deliberately disabled capabilities

### Account, entitlement and licensing

Native Google, Apple and email sign-in; website-purchase recognition;
activation; entitlement refresh; plan change; subscription management; and
cancellation remain unavailable. The Settings shell shows local Bundle
version/build truth, “Not connected / Account services unavailable,” and “Not
verified,” with useful disabled reasons.

No endpoint, origin, OAuth client/redirect, signing key, Paddle/Keygen URL,
browser-return inference, raw licence key or fabricated entitlement was added.
This work is explicitly deferred to the reviewed pre-soak enablement phase.

### Test Boot

Test Boot remains disabled because PXEase has no reviewed generic client-only
launcher. Qualification capture and historical fallback launchers are not
restored or treated as product capability.

## Later qualification gates

- Build 95 remains the immutable attended/unattended protected-SMB authority.
  Build 97 was never a replacement live SMB qualification.
- Pass 09 does not prove protected SMB on the refactored source. Fresh Build 98
  package/install identities and attended/unattended protected-SMB replay move
  to Pass 10.
- Representative physical laptop and full Secure Boot proof remain Pass 14,
  immediately before Pass 15 soak. QEMU, source tests, UI tests and the
  connected LG display cannot satisfy them.
- The installed app/helper lifecycle, macOS Local Network authorization,
  receipt/rollback and Offline cleanup matrix remains Pass 10.
- Pass 09 does not make a public distribution, deployed website, licence,
  physical-client, Secure Boot or soak claim.

## Historical diagnostics

Permission/notification-contaminated, ambiguous-window, interrupted and
replacement-process runs are diagnostic only. In particular, successful
custom-inspector candidates that encountered external
`com.apple.UserNotificationCenter` UI are causal evidence, not clean
publication evidence. No result is upgraded because its source fix later
passed elsewhere.

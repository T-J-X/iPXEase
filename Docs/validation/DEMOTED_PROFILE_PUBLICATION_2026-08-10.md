# Demoted profile publication recovery — 2026-08-10

An enabled profile can remain in durable metadata after a later recipe,
integrity, or source reconciliation demotes its image. New enabled non-Ready
profile mutations remain rejected by the catalog policy gate. During a retry of
an existing publication, the publisher now omits the demoted profile and
atomically publishes the reduced or empty generation, revoking the stale route.

Focused evidence:

- `PXEServiceKitTests/BootPublicationTests/clientQualificationFiltersProfiles`
  passed 1/1 with the pinned Xcode 27 Swift runner:
  `.build/validation/demoted-profile-swift-focused-20260810-pass2.log`.
- The regression covers zero-capacity replacement, an Action Required image
  left behind a previously published profile, empty manifest/profile IDs, and
  rejection of the old HTTP profile route.

This is local publication/recovery evidence only. It does not qualify Ubuntu,
Windows, Secure Boot, unattended installation, physical PXE, or signed helper
distribution.

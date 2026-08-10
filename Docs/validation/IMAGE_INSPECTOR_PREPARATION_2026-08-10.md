# Referenced-image preparation entry point — 2026-08-10

The Image Library inspector now exposes `Review locations & Prepare…` for a
referenced, non-Ready ISO. The action opens the existing authoritative location
sheet, where PXEase verifies the exact source observation and offers managed
preparation. It does not copy, mount, serve, or publish the ISO by itself.

The inspector explains that user-owned bytes remain in their original folder
and that firmware-specific profile choices remain unavailable until preparation
and readiness validation complete. Managed or already-Ready images do not show
this action, avoiding a duplicate path or a misleading readiness affordance.

Focused direct Xcode 27 arm64 evidence:

- `PXEStudioAppTests/ImageLibraryPresentationTests` passed 8/8 in
  `.build/validation/image-preparation-inspector-tests.xcresult`.
- The build-for-testing product was produced under
  `.build/xcode-preparation-inspector`.

This is a workflow/UI improvement only. It does not qualify Ubuntu, Windows,
Arch derivatives, Secure Boot, driver injection, unattended installation, or
physical PXE operation.

The follow-on canonical arm64 gate passed with Swift test summaries of
20 + 171 + 374 + 79 (644 tests total), the arm64 Debug build, production
fixture guard, and Q2 workflow smoke. The retained log is
`.build/validation/check-arm64-image-preparation-20260810.log`.

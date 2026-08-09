# PXEase live Debug UI audit — 2026-08-09

This is supplemental operator evidence from the current arm64 Debug product. It
does not replace the declared frame-size, appearance, accessibility, or
physical-network acceptance matrix.

## Environment

- Product: `.build/xcode-stage1-debug/Build/Products/Debug/PXE Studio.app`
- Architecture: arm64
- Host: macOS 27.0 / Xcode 27 beta 3
- Capture window: 1235 × 768 host desktop frame
- Service state: no installed privileged helper or signing identity on the host

## Observed behavior

- First launch correctly presented the nine-step setup flow at the missing
  helper step. `Claim Management Owner` and `Continue` were disabled, while
  `Set Up Later` remained available.
- After postponing setup, Overview, Image Library, Downloads, Boot Profiles,
  Devices & Sessions, and Network & Services all rendered without a crash.
- Disconnected/helper-unavailable state remained explicit throughout: the Start
  PXE server action was disabled, Network checks were unavailable, and the
  Overview, Downloads, Boot Profiles, and Devices views did not invent ready,
  catalog, profile, or session data.
- Network & Services presented the ordered ProxyDHCP → TFTP → iPXE script →
  HTTP → Windows SMB → Client chain. The right rail was visible, and the main
  `toolbar.inspector` control independently hid it and restored it.
- Settings opened as
  `com_apple_SwiftUI_Settings_window` with exactly one
  `settings.toolbar.sidebar` button. Its live accessibility state changed from
  `Hide Sidebar / Expanded` to `Show Sidebar / Collapsed` and back, with the
  Settings navigation list disappearing and returning accordingly.
- Selecting Settings → Downloads left the same single sidebar control and
  showed the provider, direct-source, and verification-policy copy. The main
  PXEase window remained independently addressable after Settings closed.

## Boundary

This audit remains manual Computer Use evidence. A later current-tree native
toolbar regression did complete on the beta runner and is recorded separately
in `SETTINGS_SIDEBAR_TOGGLE_2026-08-09.md`; it does not retroactively turn this
operator walk-through into automation evidence. Exact 900 × 620 and 1420 × 880
captures, the full appearance/accessibility matrix, helper-backed service
operation, and physical PXE evidence remain open.

# B-T4a current-host inert UI record

Date (UTC): 2026-08-11

## Candidate and scope

Candidate: `/Users/terry/Documents/PXE/.build/xcode-check/Build/Products/Debug/PXE Studio.app`  
Toolchain: Xcode 27.0 beta 5 `27A5237l`, task-local `DEVELOPER_DIR`  
Scope: My Mac launch, visible onboarding/menu truth, no privileged lifecycle, and quit cleanup.

## Observed result

The candidate launched and displayed the PXEase onboarding sheet at “Step 2 of
9: Helper.” It presented the truthful helper description, “Claim Management
Owner,” and “Set Up Later.” The description explicitly said registration never
starts PXE services. The application menu exposed About PXEase, Settings, and
Quit PXEase; the updater menu item was disabled with the feed/key still empty.

Read-only process/socket checks found no candidate-owned TCP or UDP socket.
The only existing daemon process was the previously installed authoritative
pair (`/Applications/PXE Studio.app`, PID 832), not the candidate. The
candidate was terminated by its exact PID after the menu quit action did not
exit it, and the PID was then absent.

## Result and limits

* Launch and visible onboarding/menu truth: `PASS`.
* Candidate inertness/no candidate listener: `PASS`.
* Exact candidate quit cleanup: `PASS` after an exact-PID termination fallback;
  the normal menu quit did not remove the process in this beta session.
* Full B-T4a: `IN_PROGRESS`. Helper approval, Settings/folder transaction,
  viewport/AX/keyboard/localization matrices, and Xcode test-manager execution
  are not claimed by this record.

No Claim Management Owner, service Start, network mutation, or installed-pair
replacement was performed.

## Beta-5 direct Computer Use expansion

Candidate: `/Users/terry/Documents/PXE/.build/xcode-beta5-r0-tests/Build/Products/Debug/PXE Studio.app`
Run: 2026-08-11 11:45–11:49 UTC, Xcode 27.0 beta 5 `27A5237l`, arm64.

The candidate was driven through the accessibility-visible UI directly. The
Helper step showed “Step 2 of 9,” the enabled helper state, the unestablished
management-owner state, a disabled Continue control, and the explicit Claim
Management Owner / Set Up Later choices. No ownership claim was made. The
Set Up Later path surfaced the truthful beta-5 helper error: the peer
executable failed strict static-code validation; the alert was acknowledged.

After that, the main window exposed and accepted navigation to Overview, Image
Library, Downloads, Boot Profiles, Devices & Sessions, Network & Services,
Activity, and Diagnostics. The observed states included disabled lifecycle
controls while disconnected, empty/unavailable client/session state, the
ProxyDHCP-only dependency rail, the selected wired interface `en7`, and the
read-only diagnostics result. Settings was opened and inspected across General,
Storage, Network, Security, Updates, and About & Licences. The menus exposed
About PXEase, Settings, disabled Check for Updates, and Quit PXEase.

The normal menu quit path reported that it could not confirm privileged-service
stop because the beta-5 helper identity failed strict static-code validation.
The warning was acknowledged and only the exact unprivileged candidate PID was
terminated. Post-checks found no candidate process or candidate listener; the
installed root daemon at `/Applications/PXE Studio.app` (PID 832) remained
running and no PXEase listener was present.

Result: direct beta-5 UI surface/inertness smoke `PASS`; the formal B-T4a
acceptance floor remains open for the helper approval, complete interaction
matrix, and live data-plane evidence. This run performed no owner claim,
service start/stop, network mutation, library mutation, or installed-pair
replacement.

## Installed local-pair follow-up

Run: 2026-08-11 12:00–12:15 UTC, `/Applications/PXE Studio.app`.

The installed local pair was inspected after the approved authorization flow.
Settings reported `Privileged helper — Enabled`, `Managed by local installer`,
`Signed privileged helper`, and `Management owner — Established`. The
authoritative Image Locations sheet loaded the Ubuntu managed copy and showed
one available primary managed location, with no referenced-file locations.
The managed library location remained helper-owned at
`/Library/Application Support/PXE Studio/Library`.

The installed UI still projected `Offline`, seven catalog images, and zero
`Ready` images. An attempted read-only ISO-source scan was correctly refused
while helper evidence was refreshing, then the app returned to the main
window; no library source, image, or network mutation was performed. This
confirms helper authorization/ownership and truthful fail-closed UI state, but
does not close the formal B-T4a viewport/AX/keyboard/localization matrix or
any client qualification gate.
The installed service lifecycle was also repeated after the owner was
established: explicit Start showed `Online` on `en7`, the published
`/boot/menu.ipxe` was a 200 response containing only the truthful no-enabled-
profile menu, and explicit Stop returned the UI to `Offline` with TCP 8080
closed and only the root daemon remaining. This is local lifecycle evidence,
not a Ready-image or client-boot claim.

## Current-tip beta-5 candidate follow-up

Run: 2026-08-11 11:53 UTC, candidate produced by the current beta-5
`Scripts/check.sh` build at `/Users/terry/Documents/PXE/.build/xcode-check/Build/Products/Debug/PXE Studio.app`.

The candidate completed the remembered Helper onboarding deferral and exposed
the main navigation, empty Image Library, disabled disconnected lifecycle
control, and truthful zero-image state. Settings opened and exposed the
General and Storage panes; Storage reported that the helper identity could not
be established because the candidate peer failed strict static-code validation.
The candidate was terminated by its exact PID after the settings-window close
path timed out. The installed root daemon PID 832 was rechecked and preserved.

Result: candidate UI surface/inertness `PASS`; current candidate helper
authorization and full interaction/viewport/AX/keyboard/localization matrix
remain `IN_PROGRESS`. No owner claim, service start, network mutation,
library mutation, or installed-pair replacement was performed.

## Current candidate Settings accessibility sweep

Run: 2026-08-11 13:37–13:39 UTC, current beta-5 arm64 Debug candidate at
`/Users/terry/Documents/PXE/.build/xcode-check/Build/Products/Debug/PXE Studio.app`.

The accessibility tree exposed the Settings destinations and these bounded
read-only pane values:

- Storage: managed library `/Library/Application Support/PXE Studio/Library`;
  the candidate helper identity was unavailable and the source listing stayed
  read-only/empty.
- Appearance: current appearance `Dark`; the pane reported the remaining
  appearance/accessibility switches as off/delegated.
- Network: USB 10/100/1G/2.5G LAN `en7`, IPv4 `192.168.68.107`, HTTP port
  `9090`, and `Router only (ProxyDHCP)`.
- Downloads: the pane exposed the installed-provider and verification-policy
  sections without enabling any download or admission action.
- Recipe Packs: the sealed catalog exposed Ubuntu and Windows `ready` recipe
  entries while Bazzite, CachyOS, Nobara, Pop!_OS, Arch, Debian, and Fedora
  remained detection-only/action-required; no recipe was activated.
- Security: the pane exposed the enabled/signed local helper, explicit
  Start/Stop separation, owner-claim action, and network-safety section; no
  owner or service mutation was made.
- Updates: `Not configured`, stable `0.1.0 (1)`, and disabled update check.
- Advanced: helper-managed default logging and signed privileged-helper mode;
  diagnostic copy and setup-resume actions were not invoked.
- About & Licences: PXEase `0.1.0 (1)` and bundled dnsmasq, iPXE, wimboot,
  SwiftNIO, and Sparkle notices.

This sweep is additional AX-visible surface evidence only. It does not prove
keyboard-only, VoiceOver, localization/pseudolocalization, viewport,
Instruments, or formal lifecycle acceptance. The formal B-T4a/S37 result
therefore remains `IN_PROGRESS`.

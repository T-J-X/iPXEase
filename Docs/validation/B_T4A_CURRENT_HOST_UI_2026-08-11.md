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

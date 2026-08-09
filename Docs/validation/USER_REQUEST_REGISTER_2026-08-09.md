# PXEase user-request register — 2026-08-09

This is the consolidated list from the live review. “Implemented” means source
and retained local evidence exist; “open” is deliberately not presented as
working or qualified.

## Working now

1. Settings has one native `settings.toolbar.sidebar` control, outside the
   traffic lights, with native slide motion and no global responder-chain
   action. It survives tab changes and Settings reopen and does not change the
   main sidebar or inspector. Evidence: the retained arm64 focused UI run in
   `.build/validation/settings-native-batch-focused-pass-20260809.xcresult`.
2. A current Debug launcher exists at
   `/Users/terry/Documents/PXE/Scripts/launch-latest-debug.command`; the Desktop
   shortcut `PXEase Latest Debug.command` points to it. An installed-app
   shortcut is also present for helper validation. The Debug launcher refuses
   to silently mix with an installer-managed helper and offers the installed
   app instead.
3. ISO source folders can be added in one picker operation. A successful scan
   hides files no longer present, preserves bounded audit identity, and can
   rediscover a file later. The folder sheet saves immediately, has an OK
   dismissal, and warns before closing during an active operation.
4. Multiple individual ISO files can be selected and imported in one panel.
   Imports are de-duplicated, revision-ordered, cancellable, and retain
   successful results when one file fails.
5. Discovery is separate from admission: scanned files are not copied, served,
   or advertised until exact bytes are verified and the image is prepared.
6. Manual versus automated profile mode is explicit in the profile editor.
   Automated adapters are fail-closed and visibly explain that they are not
   qualified; manual profiles remain the only production publication path.
7. Ubuntu and Windows are blocked by the pure Studio menu projection and the
   helper publisher policy. A backend-Ready or fixture snapshot cannot put an
   unqualified family on the client menu.
8. Immutable boot generations now carry schema-v3 menu metadata: exact entries,
   profile/image bindings, firmware policy, default, timeout, and route parity.
   Retained schema-v2 generations remain readable without reconstructing a menu
   from mutable state. The publication suite and arm64 gate passed for this
   slice.
9. Mounted ISO inspection now trusts Windows build metadata rather than the
   filename, so a Windows 10-named file with build 26100 is classified as
   Windows 11. CachyOS/Arch detection accepts the common Cachy kernel and
   initramfs names and keeps BIOS/UEFI metadata visible.
10. Batch imports show a determinate app-level progress bar and current
    filename while the helper performs each durable revision-bound import.
    The existing multi-file importer remains cancellable and retains successful
    files when a later file fails.
11. Boot Profiles now show the immutable Active client menu separately from
    the mutable “Next eligible plan”. Custom iPXE is an explicit disabled draft
    option; the production publisher still rejects custom scripts fail-closed.
12. A direct Ubuntu 24.04.4 ISO QEMU smoke reached the GRUB “Try or Install
   Ubuntu” menu and was stopped cleanly after the bounded serial window. The
   earlier isolated NoCloud run fetched its seed files but produced no install
   marker or reboot. Both are transport/firmware evidence only.

## Still open by design

1. GPT/MBR and UEFI facts need richer inspected-media presentation and must not
   be user-editable claims that bypass readiness checks.
2. Windows VMD/storage-driver injection (hash-bound, architecture-aware,
   non-mutating offline image servicing) is not implemented as a qualified
   production path.
3. The unattended toggle is present as a guarded draft choice, but Ubuntu
   autoinstall, Windows unattend, seed/secret/recovery handling, guest marker,
   reboot, and cleanup evidence are not complete. The VM result does not unlock
   it.
4. Secure Boot remains separately gated; static ISO metadata is not acceptance.
5. The Active-menu DTO and Studio separation are now implemented for schema-v3
   generations. Retained schema-v2 generations intentionally report unavailable
   menu metadata rather than inferring a live menu from mutable profiles.
6. A local helper package can be installed and the management owner can be
   established with administrator approval. This is private ad-hoc preflight,
   not Developer ID signing, notarization, SMAppService acceptance, or
   replacement/rollback proof.
7. dnsmasq still requires a valid installed runtime directory and the pinned
   helper. The screenshot showed a `/etc/dnsmasq.leases` failure; current source
   uses the managed `Runtime` path and keeps preflight/start fail-closed. A
   fresh post-package live start is still separate evidence.
8. No Q0/Q1/Q2 PXEase data-plane boot, physical ASUS boot, Windows WinPE/Setup
   acceptance, or signed distribution is claimed.
9. A generative model is not bundled into the trust path. The referenced
   Whisper model is speech recognition, not ISO metadata extraction; the
   referenced Gemma variants are roughly 1–4B-parameter MLX models with
   multi-gigabyte weights. Deterministic mounted-media inspection remains the
   authoritative classifier. An optional, offline “metadata assistant” may be
   added later only as a review suggestion whose output cannot change family,
   firmware, readiness, or publication policy.

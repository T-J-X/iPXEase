# PXEase known limitations — 2026-08-09

PXEase is an implementation foundation and local validation checkpoint, not a
release-qualified PXE appliance. The following limitations are intentional and
must remain visible until the corresponding evidence is retained.

- Bridged QEMU vmnet provisioning is blocked in the current host session by a
  privilege error. User-network firmware/ISO smoke is simulation evidence only.
- Packet capture on the wired interface was denied by the host's BPF
  permission. No physical ASUS-client PXE boot is claimed.
- The Q2 workflow currently validates its manifests and required paths
  structurally; Windows WinPE/Setup and Secure Boot tracks have not completed
  end to end.
- The final native-toolbar Settings sidebar UI regression passed on macOS
  27/arm64: all ten tabs, repeated hide/show, close/reopen, traffic-light
  clearance, singleton state, and main-panel isolation completed in the actual
  Debug product. That focused pass
  does not close the exact 900 × 620 and 1420 × 880 Stage 2 frame-size matrix;
  those exact desktop frames were not captured and accepted in the live pass
  (the retained control-room capture is 1235 × 768).
- The new compact Network layout regression compiles, but its current beta UI
  runner exited before bootstrapping; no Network UI-test pass is claimed.
- The wide Image Library search/dock non-intersection regression is compiled
  and covered in the production UI-test source, but no new live UI-runner pass
  is claimed for that assertion; the accepted Settings pass remains the live
  titlebar evidence.
- Stages 2–5 remain open and partial. The complete UI matrix, correctness and
  security audit, ISO-library/download workflows, and client boot/automation
  contracts have not completed their handoff gates.
- Production client publication now blocks Ubuntu until Q0/Q1 and Windows until
  Q2, and can atomically replace a blocked-only menu with an empty generation.
  No retained evidence record can advance either family yet, so Stage 5
  qualification remains open and neither family is advertised.
- Boot Profiles now shows two deliberately separate views: the immutable,
  generation-bound Active client menu (including empty-generation and
  legacy/unavailable states) and the mutable next eligible publication plan.
  The Active view never reconstructs entries from desired profiles. A
  successful replacement revokes old routes. Profile, removal, and order
  metadata mutations now leave a durable retryable `publishCatalog` receipt
  and are retried during startup/snapshot reconciliation; the old immutable
  Active generation is never presented as the desired state. Recipe-pack
  activation/rollback and an infrastructure failure outside those mutation
  receipts still need a broader publication transaction/recovery contract.
- The personal local installer/helper lane has an explicit arm64 builder,
  exact per-build app/helper CDHash manifest, installation-encoded ownership,
  strict postinstall checks, and uninstall refusal checks. The current
  non-privileged observation records receipt
  `dev.pxestudio.local-helper.component` version 1; its root-owned pair
  manifest matches the installed `/Applications/PXE Studio.app` pair
  (`dev.pxestudio.app`, CDHash
  `5acdf1728510e8b1990cc62f4769557c893081f5`; `dev.pxestudio.daemon`, CDHash
  `e2c222b090f5067631fa27da59edf33912c8ca1f`) and
  `launchctl print system/dev.pxestudio.daemon` reports the expected
  LaunchDaemon as running. This is a fresh current-state observation, not a
  claim that the package receipt or helper lifecycle is fully qualified. The
  sandbox-safe interactive management-owner path was live-tested and reports
  Established. This proves the administrator-approved local lane on this
  machine only. It does not prove SMAppService approval, notarized distribution,
  XPC listener isolation, replacement/rollback beyond the observed pair,
  installed-artifact rejection, full uninstall acceptance, or signed helper
  distribution. The local lane uses a deliberately separate ad-hoc
  library-validation exception; Developer ID, notarization, Gatekeeper, and
  App Store distribution remain deferred. See
  `Docs/validation/LOCAL_HELPER_INTERACTIVE_AUTHORIZATION_2026-08-09.md` and
  the current R0 execution ledger.
- A package-18 preflight remains historical evidence and was not the installed
  lane. The current installed receipt is version 1 as recorded above; no
  package-16 or package-18 label is used as current installed truth. See
  `Docs/validation/LOCAL_HELPER_PACKAGE18_PREFLIGHT_2026-08-09.md`.
- The earlier package-7 `NSXPCConnection.resume()` launch trap and the first
  package-10 external-form authorization attempt are retained historical
  failures. The source fixes pass the focused XPC/management tests and the
  retained live owner-claim check. The main app remains Offline when the
  pinned dnsmasq component is absent; no server listener or PXE boot claim is
  implied.
- The managed dnsmasq supervisor now provisions a private lease-file parent
  before launch; its focused PXEServiceKit regression and the complete service
  target pass 369/369 on arm64. This fixes local fresh-runtime startup only and
  does not close the external PXE, guest, physical-client, or signed-helper
  gates. See `Docs/validation/DNSMASQ_LEASE_PARENT_2026-08-09.md`.
- Automated boot profiles remain disabled until a complete secure delivery
  contract and retained VM/physical qualification exist.

- ISO source folders can now be selected in multiples and scanned safely, but
  discovery is intentionally not automatic library admission: each file still
  needs exact identity verification and explicit import/reference admission
  before preparation or a boot profile can use it. The Image Library now shows
  a bounded GPT/MBR/Hybrid/Not detected header fact after preparation, but
  layout mutation, Windows VMD/storage-driver injection, unattended-install
  seeds, and end-to-end client qualification remain open Stage 4/5 work. The
  immutable client menu is generation-bound; durable recovery after a failed
  post-metadata recipe-pack publication is still open. See
  `Docs/validation/ISO_IMPORT_BOOT_CONFIGURATION_SCOPE_2026-08-09.md`.

- Mounted Windows build metadata is decoded from common UTF-16 encodings as
  well as UTF-8, fixing the filename fallback that could label renamed Windows
  11 media as Windows 10. This remains presentation/classification metadata;
  it does not qualify the media for publication.

- CachyOS is shown as an Arch-based derivative for operator clarity, but it
  remains a Custom/Action Required detection-only image. Its displayed BIOS or
  UEFI values are draft intent or inspected metadata, not a publication claim.

- Action Required and otherwise unpublished images now have an Image Library
  inspector action that opens an editable, disabled boot-profile draft. The
  draft can select validated firmware modes, or record draft-only BIOS/UEFI
  intent when the image has no validated modes, plus kernel arguments and a
  custom iPXE draft. It cannot enable, publish, or change the image's digest,
  identity, readiness, or client-qualification result. GPT/MBR edits, VMD or
  other storage-driver injection, unattended seeds, and arbitrary signed
  recipe authoring remain separate open slices.

- The retained source-tip `ARCHS=arm64 ./Scripts/check.sh` evidence passed the
  complete arm64 `Scripts/check.sh` gate with
  21/178/389/79 test products (667 total), the Xcode Debug build, production fixture guard, and
  Q2 structural smoke. The exact command and retained output are in
  `.build/validation/check-devices-stale-fix.log`. This remains local
  build/workflow evidence rather than PXE client qualification.
- ISO import now retries one optimistic catalog revision conflict against the
  authoritative catalog, preserving concurrent images. Repeated conflicts,
  duplicate content, and capacity failures remain fail-closed. Profile/order
  publication retries are durably recorded; recipe-pack publication recovery
  remains open.
  The bounded Windows-readiness target passed 11/11 in
  `.build/validation/windows-metadata-focused-20260809.xcresult`, including
  UTF-16 Windows build metadata. This does not close the separately listed VM,
  physical, signed-distribution, or full UI-matrix limitations.
- The explicit arm64-only Release rebuild at retained package checkpoint
  `d66bda4` passed the production-content verifier; the app, embedded daemon,
  and embedded HTTP server are all arm64. The exact command and log are
  recorded in `Docs/validation/ARM64_RELEASE_BUILD_2026-08-09.md`. The current
  receipt/pair observation is the installed local helper lane described above;
  this still does not
  prove signed distribution, helper replacement/rollback beyond this package,
  or physical PXE qualification.
- The default `Scripts/build-app.sh` archive path now retries arm64 after the
  known Xcode 27 beta universal compatibility-library failure. The retained
  successful fallback is local arm64 packaging evidence; universal output,
  Developer-ID signing, notarization, and helper replacement remain open.
- A no-hardlink fresh clone at exact `89831b6c41a6a3d5e56f8cc8b80fc7d8d3497977`
  reran the same arm64 gate successfully (21/178/389/79, 667 tests, Debug
  build, fixture guard, and Q2 workflow smoke). The retained result is
  `Docs/validation/FRESH_CLONE_ARM64_GATE_2026-08-09.md`; this confirms
  checkout reproducibility only and is not guest, physical-PXE, or
  signed-distribution evidence.
- The attempted all-method production UI rerun on this host was interrupted
  by external desktop windows and the Xcode test transport; it is retained as
  diagnostic output only in `.build/validation/production-ui-current-suite.log`.
  The current run built and launched, then stalled in the interruption scan on
  an external `UserNotificationCenter` dialog before its first assertion. The
  accepted focused Settings regression remains the current UI evidence, and no
  new PXEase crash was observed.

- Settings now exposes every bundled recipe, including detection-only
  derivatives such as CachyOS, with firmware, strategy, readiness, and
  publication-gate details. This is a truthful browser; unsigned in-app
  recipe authoring remains blocked, with signed recipe-pack installation as
  the safe authoring boundary.

These limitations are product truth, not reasons to loosen readiness badges,
listener authorization, or cleanup safeguards.

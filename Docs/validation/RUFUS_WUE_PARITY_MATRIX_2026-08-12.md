# Rufus Windows User Experience parity matrix — 2026-08-12

Status: Stage 6 research record and PXEase parity boundary. This is not a
claim that PXEase has implemented or qualified any Windows Setup behavior.
The authoritative Rufus sources were checked on 2026-08-12:

- Repository: https://github.com/pbatard/rufus (current master; GPLv3; the
  repository describes WUE/OOBE customization as a feature).
- FAQ: https://github.com/pbatard/rufus/wiki/FAQ (edited 2026-07-17).
- Current changelog: https://github.com/pbatard/rufus/blob/master/ChangeLog.txt.
- Microsoft Setup/WinPE/DISM references are recorded in the canonical driver
  matrix and are used as the implementation authority for Windows servicing.

Rufus parity means Windows installation-experience choices only. Rufus USB
formatting, destructive disk operations, Windows ISO download, and unrelated
media creation features are explicitly out of scope.

| Rufus WUE option/behavior | Applicable image/build boundary | PXE implementation mechanism | Security/privacy impact | Test/evidence | R0 status |
|---|---|---|---|---|---|
| Create a local account with a chosen username | Windows 11 22H2+; Rufus FAQ says the bypass restores the local-account path when Setup cannot reach the network; 21H2 already has that path | Typed Windows customization profile + ephemeral, reviewed unattend/OOBE mechanism; no password in profile/logs; force change or no-password policy must be explicit | Avoids online account but changes identity/OOBE behavior; network isolation still matters | Exact image build/edition/arch; OOBE result; answer-file cleanup; no secret leakage | MUST, qualification open |
| Remove online Microsoft-account requirement | Windows 11 22H2+; S Mode and later Setup changes can make it unsupported | Explicit opt-in profile flag; documented Setup/unattend mechanism; fail closed when image or S Mode disallows it | Reduces online identity requirement; user must see the offline/local-account consequence | 22H2+ image matrix, S Mode negative, online/offline network behavior | MUST, qualification open |
| Remove 4 GB RAM, Secure Boot, and TPM 2.0 requirements | Rufus exposes hardware bypasses in WUE; exact Windows image/build must be qualified, not inferred from a label | Typed opt-in bypass policy rendered through verified Setup/unattend/registry mechanisms; never patch Microsoft binaries | Weakens installation guardrails; show exact bypasses before Start and record them | Supported/unsupported build fixtures; no-bypass path; pre-disk-mutation fail-closed negative | MUST, qualification open |
| Disable data collection / skip privacy questions | Image/Setup-version dependent | Typed privacy/OOBE choice in derived answer file; retain a no-customization path | Changes privacy/OOBE defaults; must be visible and reversible where supported | OOBE result plus answer-file diff and cleanup | MUST, qualification open |
| Set regional options to current-user values | Windows image and host locale dependent | Copy only non-secret locale/time-zone facts into derived answer file after review | Low risk, but host-derived data must be shown and not silently copied | Locale/keyboard/time-zone fixture and exact generated fields | MUST, qualification open |
| Disable BitLocker automatic device encryption | Current Rufus WUE string is “Disable BitLocker automatic device encryption” | Documented Windows Setup/OOBE/offline policy mechanism; no binary patching | Reduces at-rest protection; prominent warning and explicit opt-in required | Exact build/edition/TPM/Secure-Boot matrix; verify encryption state and no-customization path | MUST, qualification open |
| QoL: disable forced Copilot/OneDrive/Outlook/Fast Startup and related defaults | Rufus FAQ describes this as a reversible, documented-method QoL group; current changelog expands the option | PXEase parity is deferred until each setting has an exact supported mechanism and rollback; do not silently apply a bundle | Material privacy/productivity/power trade-offs; each sub-option must be independently visible | Per-setting diff, supported-image matrix, rollback and post-install verification | Deferred pending per-setting qualification |
| Windows CA 2023 signed bootloaders | Rufus 4.10+ and Windows 11 25H2 according to current FAQ/changelog; 24H2 is explicitly not treated as compatible by the FAQ | PXE must deliver only a verified compatible boot artifact; no claim from an ISO alone; retain Secure-Boot certificate/revocation evidence | Affects Secure Boot trust chain and PCA 2011 revocation compatibility | Exact 25H2 image and target DB/DBX state, signature verification, boot result | MUST for applicable Secure-Boot claim; qualification open |
| Silent installation | Rufus 4.14 changelog adds it, but it is deliberately not a PXEase default | No silent/destructive disk selection in R0; unattended profiles require explicit target inventory and review before Start | High destructive risk; conflicts with PXEase fail-closed target selection | Not applicable to R0 default path | Not applicable to PXE default; explicit future scope only |
| Windows ISO download / USB formatting / destructive disk operations | Rufus features, not Windows installation-experience parity | No PXEase implementation | Outside PXE source/reference and would broaden authority | No R0 test | Out of scope |

## Binding rules for PXEase

1. Every option is an explicit typed draft/override. Draft values never unlock
   image readiness, client qualification, driver trust, or publication.
2. A no-customization path remains available and must be tested for every
   image/build/edition/architecture row.
3. Passwords, one-time credentials, and answer-file secrets never enter git,
   ordinary logs, command lines, evidence, or unrestricted packet captures.
4. Referenced ISO/WIM and driver sources remain read-only. Any boot.wim,
   install.wim, answer file, or share is a named PXEase-derived artifact with
   provenance, backup, hash, and cleanup/rollback.
5. Rufus behavior is a compatibility reference, not a trust authority. Exact
   Windows build, edition, architecture, Secure Boot state, and worker result
   control whether a PXEase option is available.

The current implementation slice adds the typed package contract and exact
selection rules. Windows Authenticode/catalog/revocation verification,
SMB2/3 session delivery, ADK/DISM/WinPE worker execution, attended Setup, and
unattended guest qualification remain open gates.

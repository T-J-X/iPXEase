# PXEase R0 live Pass 08 handover — 2026-08-29

**Disposition:** Pass 07 / Q1 and Q2 are `PASS`; Pass 08 is `OPEN` and is the
next executable program boundary. R0 remains `OPEN`.

## Accepted predecessor

Q1 Linux attended and unattended, plus Q2 Windows protected-SMB attended and
unattended, are closed only at their exact retained identities. The current
status authority is
`Docs/PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md`.

Q2 live authority remains immutable Build 95:

| Lane | Evidence root |
| --- | --- |
| Attended | `/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-controlled-diagnostic-smb-build95-20260829T091817Z/` |
| Unattended | `/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-unattended-smb-build95-20260829T110140Z/` |

Build 95 package SHA-256:
`48e33a588797dcd2b7e4dfabc9d52e08570139695f516e5ad919c3bba19b8899`.

The attended install passed the former 5% failure, completed OOBE, reached the
Administrator desktop, rebooted from its 100 GiB local disk, and cleaned up.
The unattended answer-file lane completed without guest input, reached the
usable Administrator desktop, exited QEMU normally after the completed result
was observed, and cleaned up. Do not rerun either unchanged merely to recreate
proof.

## Decisive protected Windows design

Build 91 proved that Setup opened the protected UNC `install.wim` and selected
WIM index 2 / `IoTEnterpriseS`, then independently chose `Z:` as its media-layout
source and failed in `CDlpActionWimLayout::ActionMediaToLayout` with
`0x8007003A`.

Build 95 solved that split identity deliberately:

1. iPXE/wimboot injects a bounded, hash-bound media-layout ISO with no
   deployable WIM.
2. The Rust WinPE helper verifies and attaches it read-only/permanent through
   Windows VirtDisk for Setup's lifetime.
3. The protected SMB source maps temporarily and passes mapped/UNC recursive
   identity and representative WIM-range checks.
4. `Z:` is detached; the authenticated deviceless UNC session remains.
5. Local Setup consumes the UNC `install.wim`; the local VirtDisk ISO supplies
   stable media-layout semantics.

This product binding is now regression-covered and part of the frozen Q2
transaction. Do not remove the protected UNC WIM, local read-only media layout,
temporary mapping proof, one-time credential, signing/encryption, read-only
publication, or exact cleanup.

## Installed starting baseline

The current installed post-Q2 baseline is Build 97:

| Dimension | Value |
| --- | --- |
| Source code anchor | `ea59617430ae392c22ecef9e7f3f249de5b08a5c` |
| Package | `/Users/terry/Documents/PXE/dist/post-q2-startup-hardening-build97/PXEStudio-local-helper-0.1.0-97-20260829T150437Z.pkg` |
| Package SHA-256 | `c5639bffbc3852285bfbeb268286732db4e02d218785b5c1ca974a1cb4ae33c5` |
| Receipt | `dev.pxestudio.local-helper.component`, version 97 |
| App CDHash | `085b2be948c30e73cccebf9884e0610231f74294` |
| Helper CDHash | `b842b4dff4437fab1a335c09dba32e553c0f89f5` |

Build 97 completed the post-Q2 Swift/Xcode/Rust cleanup, fixes current-layout
data-root startup and runner-only snapshot composition, and passed exact Swift
6.4 tests, package audit, whole-package installation, and an offline multi-
heartbeat smoke. It does not replace Build 95's live Q2 authority. Details:
`Docs/validation/BUILD97_POST_Q2_STARTUP_HARDENING_2026-08-29.md`.

At handoff, the Build 97 GUI is open Offline with 2 images and 7 profiles. The
runner-only helper is loaded. No server, QEMU, protected SMB listener, or
qualification transaction is active. The root shell in Terminal window 1321
was re-resolved as outer `/dev/ttys002`, UID 0 shell `/dev/ttys003`, and left
open. Re-resolve it again before use and never reuse it while a qualification
owns the foreground.

Two tracked Rust target outputs are user-owned pre-existing changes and must be
preserved:

- `Tools/WinPEBootstrap/target/debug/.fingerprint/pxease-winpe-bootstrap-6aa2ffd92fd066b5/dep-test-bin-pxease-winpe-bootstrap`
- `Tools/WinPEBootstrap/target/debug/deps/pxease_winpe_bootstrap-6aa2ffd92fd066b5`

The refreshed V13.1 execution overlay is archived at
`/Users/terry/Documents/PXE/CODEX_LUNA_R0_RUNBOOK_V13_1_FINAL_20260829T152814Z.zip`,
SHA-256
`ee49357c8544601f608806a2f32ca057af70b1cac804e20d9aa48f1818dd7e2f`.
`unzip -t` passed for all 19 files. Its detached manifest is the sibling
`CODEX_LUNA_R0_RUNBOOK_V13_1_FINAL_20260829T152814Z.zip.sha256`; the internal
18-file checksum manifest includes the Pass 08 starter prompts and validates.
Final documentation/runbook validation is retained at
`/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-q2-closeout-build97-docs-20260829T153248Z/`.

## Pass 08 mission

Pass 08 owns four independently adjudicated dimensions:

1. durable qualification-campaign/publication admission;
2. signed/versioned recipe-pack trust and rollback;
3. complete Secure Boot chain qualification;
4. Gemma advisory-only trust.

The immediate architectural gap is admission. Capture evidence is deliberately
not helper acceptance, and a capture menu is not normal durable publication.
Current authority must support multiple qualified families and distinct
Manual/Automated profile routes without weakening generation/campaign, image,
answer bundle, recipe, topology, firmware, Secure Boot, driver, package,
toolchain, expiry, or revoke binding.

Do not solve this by fabricating a shared generation, deleting generation
checks, flattening every profile to one install mode, or auto-accepting a
successful capture. The helper remains the authority for accept/revoke. Wrong,
expired, revoked, mixed-family, or dimension-mismatched records fail closed and
must not appear in the active client menu.

Recipe, Secure Boot, and Gemma are separate trust decisions. Gemma may suggest
classification or prefill a draft but may not make media Ready, accept evidence,
activate a recipe, or publish a route.

## Operating boundaries

- Preserve credentials, tokens, opaque share names, and retained evidence.
- Preserve the proven protected Windows transaction order.
- Do not start the server or a client until the selected Pass 08 sub-gate has a
  reviewed operation, immutable identity, fresh root, and exact cleanup plan.
- If a new candidate changes an affected Windows live path, attended must pass
  before unattended. Build 97's source advancement alone does not require an
  unchanged Q2 replay.
- QEMU is not physical-client or Secure Boot proof.
- The separately requested branded graphical iPXE menu is being developed in
  another task. A concept image or wrong logo is not accepted product evidence.
- Server-start latency remains explicit Pass 12 work. Do not weaken Q2's fixed
  safety gates in Pass 08 to chase the ten-second target.

## Required reading order

1. `Docs/PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md`
2. `Docs/validation/BUILD97_POST_Q2_STARTUP_HARDENING_2026-08-29.md`
3. `Docs/validation/R0_EXECUTION_SCOPE_2026-08-29-v5.md`
4. `Docs/validation/R0-GATE-AUDIT-CURRENT-2026-08-29.md`
5. `Docs/SUPPORTED_IMAGE_MATRIX_2026-08-29.md`
6. `Docs/KNOWN_LIMITATIONS_2026-08-29.md`
7. `CODEX_LUNA_R0_RUNBOOK_V13/README_FIRST.md`
8. `CODEX_LUNA_R0_RUNBOOK_V13/PASS_04_TO_16_ROUTE.md`
9. `CODEX_LUNA_R0_RUNBOOK_V13/PASS_08_TO_16_STARTER_PROMPTS.md`
10. the relevant V10 Pass 08 recipe/Secure Boot/Gemma authorities named there.

## Exact next operation

Begin Pass 08 with read-only source/schema/data-flow inspection. Produce a
bounded qualification-campaign design and adversarial test matrix before any
schema mutation or live publication. Bind the selected source HEAD and current
installed Build 97 separately. Preserve Build 95 as historical live authority.

Paste-ready task prompt:

```text
PXEase R0 / Codex Luna Runbook V13.1 — PASS 08

Start in /Users/terry/Documents/PXE. Read completely the Q1/Q2 completion
record, Build 97 post-Q2 hardening record, current execution scope and gate
audit, supported-image matrix, known limitations, live Pass 08 handover, V13.1
route/starter prompt, and named V10 Pass 08 authorities.

Accept Q1 and Q2 only at their exact retained Build 95 dimensions. Treat
installed Build 97 as the post-Q2 source/tooling baseline, not replacement live
evidence. First resolve durable qualification-campaign/publication admission
for multiple families and exact Manual/Automated profiles without weakening
generation/campaign, image, answer, recipe, topology, firmware, Secure Boot,
driver, package, toolchain, expiry, revoke, or helper accept/revoke authority.
Add schema migration and adversarial fail-closed coverage before live work.

Then adjudicate recipe-pack signature/rollback, complete Secure Boot chain, and
Gemma advisory trust independently. Do not change the proven Windows
SMB/VirtDisk transaction, expose credentials, or rerun Q2 merely to recreate
proof. Write the exact Pass 09 handover only after every Pass 08 dimension and
cleanup are evidence-bound.
```

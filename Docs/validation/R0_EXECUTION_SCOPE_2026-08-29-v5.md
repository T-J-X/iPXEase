# PXEase R0 ExecutionScopeRecord — v5 current authority

**Record:** `R0-ESR-2026-08-29-v5`
**Supersedes:** `R0-ESR-2026-08-12-v4` for current status and next-work routing
**Repository:** `/Users/terry/Documents/PXE`
**Current evidence date root:** `/Users/terry/Documents/PXE-Evidence/2026-08-29/`

The v1-v4 records and dated handovers remain immutable history. They are no
longer the entry point for active work. This v5 record exists because Q1 and
Pass 07/Q2 have closed with complete attended and unattended protected-SMB
installs, and the dependency route must now point to Pass 08 onward instead of
old Stage 4/Pass 06 preparation.

## Current gate state

| Gate | State | Current authority |
| --- | --- | --- |
| Q0 predecessor | Accepted predecessor only | Retained route authority and the Pass 04 handover chain |
| Q1 Linux attended | `PASS` | `/Users/terry/Documents/PXE-Evidence/2026-08-22/pass04-s21-s22-attended-uefi-cocoa-httpfix-5c5084e-20260822T214326Z/` |
| Q1 Linux unattended | `PASS` | `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-linux-ubuntu-zero-touch-20260823T041741Z/` plus repair root |
| Q2 Windows protected SMB attended | `PASS` | `/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-controlled-diagnostic-smb-build95-20260829T091817Z/` |
| Q2 Windows protected SMB unattended | `PASS` | `/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-unattended-smb-build95-20260829T110140Z/` |
| R0 release | `OPEN` | Passes 08-16 and Section 19.1 remain independent |

The exact result and root-cause record is
`Docs/PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md`.
The installed post-closeout source/package record is
`Docs/validation/BUILD97_POST_Q2_STARTUP_HARDENING_2026-08-29.md`.

## Current product scope

R0 remains a personal, vendor-neutral IPv4 PXE/network-boot product for a Mac
serving representative x86_64 PCs on a wired layer-2 LAN. PXEase is
ProxyDHCP-only; the router remains DHCP address authority. The product owns
bounded proxyDHCP/TFTP/HTTP publication, iPXE, image/profile selection, client
visibility, temporary protected Windows SMB, and exact Stop/cleanup.

User-owned source folders and ISOs are read-only. PXEase may retain minimum
bookmark/identity/metadata and create verified managed or session-derived
artifacts. It must never modify the original source. Moved, replaced, stale,
permission-revoked, symlink-substituted, or identity-mismatched sources fail
closed.

Windows Q2 uses a per-session protected SMB source with one-time client-bound
credentials, native TCP 445 lease, credential broker, signed/encrypted
read-only SMB3 verification, and exact cleanup. The qualified Setup binding
keeps `install.wim` on authenticated UNC while an injected, hash-bound local
ISO supplies Windows Setup's media layout through read-only VirtDisk APIs.

## Dependency order from this record

1. Retain Build 95's closed Q1/Q2 authority and all historical failed evidence;
   do not rerun either Build 95 lane merely to recreate the same proof.
2. Use installed Build 97 (`ea59617430ae392c22ecef9e7f3f249de5b08a5c`;
   package SHA-256
   `c5639bffbc3852285bfbeb268286732db4e02d218785b5c1ca974a1cb4ae33c5`)
   as the post-Q2 source/tooling baseline. Its package/install/offline smoke does
   not replace Build 95 live evidence, and source advancement alone does not
   reopen a closed gate.
3. Pass 08 — exact qualification-campaign/publication admission, recipe-pack,
   Secure Boot, and Gemma trust boundary. There is no additional pass between
   the current Pass 07/Q2 closeout and Pass 08.
4. Pass 09 — representative physical wired-IPv4 client.
5. Pass 10 — helper/app lifecycle and S35 (`PASS / CLOSED` for Build 116 on
   2026-09-04; see `PASS10_S35_FINAL_2026-09-04.md`).
6. Pass 11 — installed UI, Image Library, and accessibility.
7. Pass 12 — runtime/performance, including server-start latency.
8. Pass 13 — clean current-tip qualification.
9. Pass 14 — frozen-candidate qualification.
10. Pass 15 — uninterrupted 24-hour S39 soak.
11. Pass 16 — S40-S44, fresh-clone/release checks, Section 19.1, final claims,
    cleanup, and freeze.

No dependent pass may reuse a previous pass's screenshots, candidate identity,
or confidence as its own proof.

## Current qualification invariants

- A PASS is bound to source, package/app/helper, configuration, image, profile,
  recipe/answer bundle, host/toolchain, firmware, QEMU/client, network topology,
  exact operation, cleanup, and a unique evidence root.
- Attended must pass before unattended for a new candidate. A diagnostic is not
  repeated unchanged and does not become a product PASS by reaching Setup.
- The protected Windows transaction order is fail-closed and non-negotiable:
  preflight; fresh one-time token; whole package identity; server/service and
  SMB readiness; signed/encrypted read-only verification; publication; bounded
  stabilization; QEMU; guest result; Stop and exact cleanup.
- Never record a sudo password, one-time token, SMB password, or opaque share
  credential. Fingerprints and lifecycle state are sufficient evidence.
- Compilation, static review, a unit test, a validator, or a screenshot alone
  does not close a live product gate.
- A QEMU runtime-bound timeout can prove cleanup but not terminal guest success;
  an install qualification requires observed guest/QEMU exit before its bound.
- QEMU evidence does not imply physical-client or Secure Boot compatibility.
- Historical failures remain retained and classified. They are not deleted or
  relabeled when a later candidate succeeds.
- Every new execution uses a fresh root. Existing evidence is read-only.

## Named gate catalogue and stopping rule

The S00-S44 catalogue still contains 49 named rows, including distinct
`S08P/S08A/S08B`, `S14A/S14B`, and `S19N`. The two previously declared R0
out-of-scope rows remain Windows BIOS and public Developer ID distribution.
That does not remove the need to close every remaining MUST/applicable row and
Section 19.1 against the final frozen candidate.

R0 may be called complete only after Pass 16 reconciles the complete catalogue,
retained 24-hour soak, fresh clone, package/install identities, current
documentation, claims, rollback, and cleanup. Q1/Q2 completion is a major route
closure, not the final release declaration.

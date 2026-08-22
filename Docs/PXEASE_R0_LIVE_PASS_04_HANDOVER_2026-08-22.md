# PXEase R0 live Pass 04 handover — 2026-08-22

Use the V10/V11/V12/V13 authority stack and the live Pass 04 handover.

This file supersedes the Pass 03/S20 and next-action status in
`PXEASE_R0_LIVE_HANDOVER_AND_NEXT_GOAL_2026-08-13.md`. It does not rewrite that
historical record. Pass 03 is complete; Pass 04 is the next pass and has not yet
been executed.

## Starting prompt for the next foreground Codex task

```text
PXEase R0 / Codex Luna Runbook V13 — PASS 04

Use the V10/V11/V12/V13 authority stack and the live Pass 04 handover:
/Users/terry/Documents/PXE/Docs/PXEASE_R0_LIVE_PASS_04_HANDOVER_2026-08-22.md

The accepted Q0 predecessor is Pass 03/S20 transaction source 91cbedb, sealed by
published adjudicator dbd1c41. First validate the retained manifest, artifacts,
authority, installed pair, clean master, and current offline network state. Then
perform Pass 04 UEFI/Q1 Linux adjudication in the dependency order required by
V10. Keep historical UEFI/manual-install evidence historical, distinguish S21
from S22, and replay only for a concrete missing/current-candidate predicate.
Stop at the next Human Gate. Never request or record a sudo password.
```

## 1. Authority and read order

Read these in full before deciding whether Pass 04 needs a replay:

1. This live Pass 04 handover.
2. `CODEX_LUNA_R0_RUNBOOK_V13/README_FIRST.md`, Pass 04 card.
3. `CODEX_LUNA_R0_RUNBOOK_V13/V13_AUTHORITY_INDEX.md` and
   `CODEX_LUNA_R0_RUNBOOK_V13/PASS_04_TO_16_ROUTE.md`.
4. `CODEX_LUNA_R0_RUNBOOK_V12/V12_AUTHORITY_INDEX.md`.
5. `CODEX_LUNA_R0_RUNBOOK_V11/PASS_04_TO_16_ROUTE.md`.
6. `CODEX_LUNA_R0_RUNBOOK_V10/PASS_04_Q0_UEFI_AND_Q1_LINUX_MANUAL.md`.
7. V10 `11_QEMU_PXE_EVIDENCE_PROVENANCE.md`,
   `16_TRANSIENT_PXE_INSTALL_BOOT_POLICY.md`, and
   `14_UBUNTU_UEFI_PXE_KNOWN_GOOD_LANE.md`.
8. Historical Pass 04 evidence and
   `15_PASS_04_DISCOVERY_LEDGER_2026-08-16.md` only as ordered by the V10 pass.

The mandatory 49 IDs remain separate. Pass 04 addresses S21 and S22; it must not
aggregate them or infer either from the accepted S20 result.

Execution profile: official ChatGPT macOS desktop app, one foreground Codex
conversation, `gpt-5.6-luna`, XHIGH/xhigh, approval `on-request`, declared
workspace writes only, web search disabled, zero enabled MCP servers, and no
subagents/delegation, plugins, dynamic tool suggestions, `--yolo`, or dangerous
bypass. Any research lane is separate and cannot close the pass.

## 2. Accepted Pass 03 predecessor

| Item | Accepted value |
|---|---|
| Pass/gate | `PASS_03`, `S20` |
| Product transaction source | `91cbedbf0a0cc84f03921d499c096dd55ff6bed8` |
| Published post-transaction adjudicator | `dbd1c41cb4187fed12bbe0987f2cbe2c847dfb48` |
| Branch/remote | pre-document snapshot: clean `master`; local HEAD and `origin/master` both `dbd1c41`; the commit containing this handover is an expected documentation-only successor |
| Evidence root | `/Users/terry/Documents/PXE-Evidence/2026-08-22/q0-s20-91cbedb-20260822T183310Z-c8e7f412` |
| Manifest | `evidence-manifest.json` |
| Manifest SHA-256 | `96bcb48a75dd8ce4df232a394e305921da75b104403739b8d864edefbc0855ef` |
| Validator | `PASS (artifacts, authority verified)` |
| Transaction ID | `q0-seabios-20260822T183641Z-77645` |
| Behavioral result | `SEABIOS_TO_LINUX_INITRAMFS_OBSERVED` |
| Terminal outcome | `LINUX_INITRAMFS_NETWORK_INITIALIZATION` |
| iPXE origin | `NIC_OPTION_ROM` under the authority-permitted S20 branch |
| First PXEase object | `http://192.168.68.107:9090/boot/menu.ipxe` (`PRODUCT_BOOT_OBJECT`, HTTP) |
| Cleanup | `PASS`; transaction QEMU/app/data-plane processes and listeners absent |

Exact integrity command and result:

```sh
python3 CODEX_LUNA_R0_RUNBOOK_V10/validate_evidence_manifest.py \
  /Users/terry/Documents/PXE-Evidence/2026-08-22/q0-s20-91cbedb-20260822T183310Z-c8e7f412/evidence-manifest.json \
  --verify-artifacts \
  --verify-authority \
  --repo-root /Users/terry/Documents/PXE
# PASS (artifacts, authority verified)
```

The raw capture was not rewritten during sealing. `sealing-provenance.json`
binds transaction commit `91cbedb`, adjudicator `dbd1c41`, the manifest-writer
hash, and the three compatibility fixes. Its SHA-256 is
`c40c8fe456c9ecc96b08d0a067ce2931e5d280a5e3d06195df2d371e315c1a76`.
`adjudication.json` has SHA-256
`1cdabd1ef94db808466ef16ebe14139b6bdad41ff0cce0b007dcaf42d908f55d`.

## 3. Exact installed candidate and inputs

The repository tip is newer only because the evidence sealer/tests were fixed.
`dbd1c41` does not replace or relabel the installed product candidate exercised
by the transaction.

| Identity | Value |
|---|---|
| Candidate record | `/Users/terry/Documents/PXE-Evidence/2026-08-22/pass03-conclusive-candidate-91cbedb-20260822T182417Z/candidate-build-record.json` |
| Package | `/Users/terry/Documents/PXE-Evidence/2026-08-22/pass03-conclusive-candidate-91cbedb-20260822T182417Z/PXEStudio-local-helper-0.1.0-1-20260822T182433Z.pkg` |
| Package SHA-256 | `989276785da3106132bc66caba29a9f3b0ce4fead34c2eeeb390313118f61957` |
| App | `dev.pxestudio.app`, CDHash `9d4bde728a92345178ed1d50daf91ae994d23ad9` |
| Helper | `dev.pxestudio.daemon`, CDHash `7b50e8c50adf2807d87bee6e2daa058b91f99003` |
| Image UUID | `DC150B4A-26CA-4D34-885A-35379FBE5543` |
| Image bytes/SHA-256 | `6655619072`; `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e` |
| Profile UUID | `964DFC34-D43A-4BF3-8347-663F17E2979C` |
| Client MAC | `52:54:00:12:34:60` |
| Client lease | `192.168.68.120/24`, router `192.168.68.1` |
| Server/interface | `192.168.68.107`, `en7`, ProxyDHCP-only |
| QEMU | 11.1.0; SHA-256 `27ff429fffac522097bfb5cc02620f726d2aeaaac04019bc10c906fd64e5360b` |
| SeaBIOS | `bios-256k.bin`; SHA-256 `ae6f6aa973aaccc143f57aa960fb035fd9de4daee4ad0cd713322f8c259e7650` |
| E1000 ROM | `pxe-e1000.rom`; SHA-256 `981a728f95b7a01645645e9b753cfb764c9eb59266fa888ac58d7008fbb48c10` |
| Skill fingerprint | `/Users/terry/Documents/PXE-Evidence/2026-08-22/v13-skills-20260822T142144Z-21324/skill-fingerprint.json` |

## 4. Five completed Pass 03 checkpoints

1. **Identity/preflight:** the installed pair/package/source were bound;
   privileged-helper readiness completed; offline app Diagnostics passed 10/10.
2. **Current data plane:** only after preflight, HTTP PID 77864 (UID 501),
   ProxyDHCP/dnsmasq PID 77959 (UID 501, spawned by helper), and first-party
   MiniTFTP PID 76829 (root helper, UDP 69) were captured live.
3. **Firmware/client launch:** exact QEMU argv and live QMP proved SeaBIOS,
   E1000 `8086:100e`, bridged `en7`, approved MAC, 54-byte short QMP socket,
   no direct kernel, attached media, user-mode networking, or host shortcut.
4. **Network/product outcome:** SeaBIOS executed the NIC ROM; router DHCP,
   PXE/ProxyDHCP selection, product menu, exact profile, kernel, and initrd all
   completed. The retained frame `screenshots/qemu-20260822T183711Z.png` shows
   Linux E1000 link-up and initramfs `dhcpcd-10.0.6 starting` with DUID/IAID.
5. **Stop/seal:** QEMU exit status 0; owned QEMU/app/listeners removed; QMP
   socket and private runtime directory removed; post-stop topology PASS;
   manifest, redaction scan, artifacts, and authority all verified.

The earlier `q0-product-seabios-66e8062-20260822T180416Z-370dcc10` root remains
an immutable failed attempt classified `HARNESS_QMP_PATH_TOO_LONG`. It is not
part of the accepted predecessor and must never be relabeled PASS.

## 5. Live state at handover

- Git before this document commit: clean `master`; local and `origin/master` at
  `dbd1c41`. The commit containing this handover is the expected
  documentation-only successor; remeasure both refs in Pass 04.
- PXE data plane: offline; no listener on TCP 9090, UDP 4011, or UDP 69.
- Transaction processes: no QEMU, PXEHTTPServer, or dnsmasq process.
- Persistent lifecycle supervisor: launchd helper PID 76829, root,
  `PXEStudioDaemon --runner-only`; this is expected and must not be killed as
  cleanup.
- Network: `en7` active at `192.168.68.107/24`; default router
  `192.168.68.1` via `en7`.
- Installed app/helper CDHashes still match the exact candidate above.

These PIDs and network facts are ephemeral. Pass 04 must remeasure them before
any live operation and must not infer current state from this snapshot.

## 6. Pass 04 disposition and next decision

**Complete:** Pass 03/S20 predecessor is accepted and fully integrity-verified.
Do not replay SeaBIOS merely to make newer evidence.

**Currently running:** none.

**Open for Pass 04:** independently adjudicate historical S21 UEFI PXE and S22
manual Linux install/local-disk boot evidence, including exact old source,
app/helper/config, OVMF CODE/VARS, media/profile, disk, QEMU argv/QMP, network
ownership, terminal endpoint, install completion, and manual firmware-selected
local boot. Preserve `MANUAL_FIRMWARE_LOCAL_BOOT` and historical PXE priority
`UNKNOWN` unless retained argv proves otherwise.

Because the current in-app HTTP/ProxyDHCP/first-party MiniTFTP ownership differs
from the historical UEFI lane, V10 may require the minimum fresh current-product
S21 transaction. Decide that from exact evidence before launching. A fresh S21
acquisition replay does not automatically authorize or require reinstalling
Ubuntu for S22.

For canonical S21, use a behaviorally PXE-capable, hash-bound OVMF fixture and
prove `NETWORK_NBP_REQUIRED` / `NETWORK_NBP`; do not substitute the S20 NIC-ROM
iPXE origin. For installation lifecycle replay, use transient/one-shot PXE
priority with no simultaneous NIC bootindex and prove the post-install boot
source separately.

## 7. Next Human Gate contract

Before any package install, privileged service mutation, bridged UEFI QEMU
transaction, or attended install, stop and present:

- operation;
- exact source/app/helper/package/firmware/media/profile/disk/client identity;
- exposure (interface, subnet, DHCP/ProxyDHCP/TFTP/HTTP and other clients);
- risk;
- rollback;
- transaction-only cleanup;
- one new absolute evidence destination;
- required operator decision.

The operator enters local authentication only in macOS Installer or Terminal.
Never request, receive, echo, or record a password. Do not enter Pass 05 in the
Pass 04 task.

# PXEase R0 live Pass 07 handover — 2026-08-23

## Disposition

Pass 06 is **`PREPARATION_COMPLETE` / `HUMAN_GATE` / `BLOCKED`** for live
Windows Q2. Build 15 is installed and verified, the Windows profile/source
policy and four-hour runner are prepared, and the current foundation attempt
was measured. No Windows installation was executed in Pass 06.

Pass 07 owns the four Windows transactions below, in order:

1. attended, Rufus-style local ISO source with profile payload over iPXE/HTTP, Cocoa/VGA;
2. unattended, Rufus-style local ISO source with profile payload over iPXE/HTTP, headless;
3. attended, authenticated SMB source, Cocoa/VGA;
4. unattended, authenticated SMB source, headless.

The first two can establish only local installation results. Q2 remains open
until current authenticated-SMB rows also prove the client, firmware,
DHCP/ProxyDHCP/TFTP/HTTP/service ownership, SMB2/3 read, protected WinPE
handoff, Setup entry, exact install outcome, and cleanup.

## Accepted predecessor and current Pass 06 evidence

Pass 05 remains accepted as `PASS` from:

`/Users/terry/Documents/PXE/Docs/PXEASE_R0_LIVE_PASS_06_HANDOVER_2026-08-23.md`

Accepted Pass 05 roots:

- `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-linux-ubuntu-zero-touch-20260823T041741Z/`
- `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-postvalidation-repair-20260823T065100Z/`

Those roots are Linux evidence and repair evidence, not Windows proof.

The current Windows foundation attempt is retained at:

`/Users/terry/Documents/PXE-Evidence/2026-08-23/pass06-windows-q2-live-20260823T082300Z/`

Its only transaction log is `capture-console.log`, SHA-256
`ca68314a6bce3b632ec71e16a51d38b9288121b17ae74319dc44048abb7b5fb8`.
The exact measured sequence was:

```text
request ... duration=14400
initial-phase=offline
preflight-begin
preflight-complete state=passed checks=10
preflight-approved server-start-begin
service-start-failed=Windows Setup is unavailable because PXEase has no qualified SMB2/3 credential and ACL provider...
```

No QEMU, DHCP/ProxyDHCP, TFTP, HTTP, Windows menu, WinPE, SMB read, or Setup
transaction followed. This is a current blocked outcome, not a failed install
and not a Q2 pass.

## Candidate identity

| Dimension | Current value |
|---|---|
| Source commit baseline | `8296dda0aa2c94ccd2d35f9d5e03514a78659786`; worktree has the declared Pass 06 changes uncommitted |
| Build package | `/Users/terry/Documents/PXE/dist/pass06-helper/PXEStudio-local-helper-0.1.0-15-20260823T073722Z.pkg` |
| Package SHA-256 | `26f7557fbcd26bed9c283a8fc3f8a81489a3a449d8948602dfb80b0aa83aafa0` |
| Receipt | `dev.pxestudio.local-helper.component`, version `15` |
| Installed app | `/Applications/PXE Studio.app/Contents/MacOS/PXE Studio`; SHA-256 `98809f12904c5990272c5bac01d8f17228680a7eb69a86faa9f0ea0f3c0fa44d` |
| Installed helper | `/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon`; SHA-256 `f23c9c738b272eaa381c396846e4d26f93c4bad3675d247aded7162be96357d4` |
| Installed PXECore | `a40c9f50fdc2ac17961d05c55fca35b8908156844954e97f3f23804becf0ffe5` |
| App CDHash | `1669e6d47dfbb53662dbd1e29fcb6d3b1a9df5a3` |
| Helper CDHash | `c292a8eea1a07bb47f399862ebdcc00c11eb40f5` |
| Persistent owner | launchd `system/dev.pxestudio.daemon`, PID `65171`, root, `--runner-only` |
| Local Pass 07 runner | `Scripts/run-windows-local-qemu-install.sh`; SHA-256 `ff044d28fa49345e7e41307576f5c5968fc3ddb9a7cb3c1a0c5d604408650fab` |
| QEMU | `11.1.0`; executable SHA-256 `27ff429fffac522097bfb5cc02620f726d2aeaaac04019bc10c906fd64e5360b` |
| Sparkle | `2.9.5` |

The Build 15 package was installed and its receipt, executable hashes, CDHashes,
and root helper ownership were rechecked. Two superseded Build 15 packages were
moved to Trash; the newest package above is the only retained package in
`dist/pass06-helper/`. The older packages remain recoverable in Trash.

## Implemented Pass 06 preparation

- Windows profiles now have a separate Source access tab with
  `Provider-managed authenticated SMB`, `SMB not required / local source`, and
  an explicitly non-qualifying Guest/no-password lab mode.
- The same Rufus/iVentoy-style setup controls are available for attended and
  unattended Windows profiles: local account, blank-password option, EULA,
  local/online account, wireless, auto-logon, TPM, Secure Boot, minimum RAM,
  storage, CPU, and encryption switches.
- The built-in default local account is `Admin`, blank password, member of
  `Administrators`. That account setting is not an SMB credential.
- The authenticated SMB provider is fail-closed: SMB2/3, read-only, guest
  disabled, per-session ACL, one-time credential, signing, encryption, BCD
  read verification, write-probe rejection, and unmount cleanup are required.
- The local runner delegates to the product's bridged iPXE transaction:
  UEFI/NIC boots iPXE first, wimboot loads WinPE and the exact profile payload
  over HTTP, and the ISO is attached read-only as the local Setup source. It
  uses explicit `-vga std`, Cocoa for attended mode, headless display for
  unattended mode, 20,480 MiB, a retained raw install disk, and a maximum
  14,400-second runtime. It never attaches a USB/FAT seed and never uses SMB.

The provider implementation and UI are product preparation, not live Q2 proof.
No credential was requested, recorded, or persisted in this handover.

## Media and fixture identity

| Dimension | Measured value |
|---|---|
| Windows ISO | `/Users/terry/Documents/ISOS/en-us_windows_11_iot_enterprise_ltsc_2024_x64_dvd_f6b14814.iso` |
| ISO SHA-256 | `4f59662a96fc1da48c1b415d6c369d08af55ddd64e8f1c84e0166d9e50405d7a` |
| Image UUID | `B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B` |
| `boot/bcd` | `8fe93d6764c2c7ea87b782bd5b47af77c40d93e67e539f28acc6a3b21896537d` |
| `boot/boot.sdi` | `cd2c00ce027687ce4a8bdc967f26a8ab82f651c9becd703658ba282ec49702bd` |
| `sources/boot.wim` | `3d6794c7b18f2ba5b3d42e3e3eab5227180edde390e3937861f81f9e69d7a3c3` |
| wimboot | pinned `2.9.0`; SHA-256 `5f067ccdc4d084d5bf77b6c853bd0f8402dfc2b4cd1b103d358993ae97fae8e3` |
| iPXE | pinned `2.0.0`; `snponly.efi` SHA-256 `f61c2ce34e05d7d857633df2e512d547df75b6aa18b2da152a7c9af222cfe28f` |
| Interface | `en7`; host `192.168.68.107`; gateway `192.168.68.1`; HTTP `9090` |
| OVMF code | accepted Pass 05 SHA-256 `b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d` |
| OVMF VARS template | accepted Pass 05 SHA-256 `5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e` |

The OVMF paths are intentionally unresolved here because no current file path
was found during Pass 06. Pass 07 must resolve the exact files and hash-check
them before any row starts; do not substitute an unqualified firmware pair.

## Validation and authority status

- Focused Windows/recipe validation: 28 tests in 2 suites passed.
- Full `./Scripts/check.sh`: 96 tests in 18 suites passed; SwiftPM checks,
  Xcode arm64/x86_64 build, and Sparkle resolution passed.
- The Q2 workflow smoke result is scaffold-only and explicitly does not qualify
  live PXE, WinPE, Setup, SMB, or installation behavior.
- `zsh -n Scripts/run-windows-local-qemu-install.sh` and its `--help` path pass.
- Source/runtime authority was validated separately from product/live status.

## Five checkpoints

### 1. Predecessor and preflight — PASS

Pass 05 was accepted from the live handover. The V10/V11/V12/V13 authority
stack, required Windows/QEMU skills, exact Pass 05 roots, 20,480 MiB value, and
14,400-second bound were read. Current preflight completed ten checks before
the service-start gate.

### 2. Publication and ownership — PREPARED / OPEN

Build 15 is installed and owns the updated profile editor, local runner, and
runtime policy. The current provider gate still reports no qualified SMB2/3
credential and ACL provider. No DHCP/ProxyDHCP/TFTP/HTTP Windows transaction
owner was established in Pass 06, and no Windows menu entry was published as
live evidence.

### 3. Client, firmware, and media — NOT RUN

The ISO/media hashes are bound, but no Windows client MAC, lease, firmware PXE
attempt, NBP, wimboot, WinPE, SMB read, or Setup entry was observed. Linux Pass
05 client evidence remains separate.

### 4. Exact outcome and contradictions — HUMAN GATE

Exact outcome: `Q2 OPEN; service-start-failed because the qualified SMB2/3
credential and ACL provider is unavailable`. This preserves the earlier blocked
transaction and the current Build 15 foundation state. No Windows menu, WinPE
client, SMB read, or Setup outcome exists.

### 5. Cleanup and next gate — PASS / STOP

The blocked foundation request created no QEMU, listener, share, mount, client,
or credential. The persistent Build 15 helper remains intentionally installed.
No sudo password was requested or recorded. Pass 07 must create a fresh root
per row and retain transaction-owned cleanup evidence.

## Pass 07 four-case execution matrix

| Case | Profile/source | Display | Invocation | Minimum result to record |
|---|---|---|---|---|
| `ATTENDED_LOCAL_RUFUS` | Manual; local ISO source; exact profile payload over iPXE/HTTP | Cocoa + VGA | `Scripts/run-windows-local-qemu-install.sh --mode attended --memory 20480 --timeout 14400 ...` | visible Windows Setup, operator path, install/reboot, local account result |
| `UNATTENDED_LOCAL_RUFUS` | Automated; local ISO source; exact profile payload over iPXE/HTTP | Headless + VGA device | same runner with `--mode unattended` | answer-file application, install/reboot, local account result |
| `ATTENDED_SMB` | Manual; provider-managed authenticated SMB | Cocoa + VGA | `Scripts/run-q0-product-transaction.sh --firmware uefi --display cocoa --capture-image $IMAGE --profile $PROFILE ...` | menu/NBP/WinPE, authenticated SMB/BCD read, Setup, visible install, cleanup |
| `UNATTENDED_SMB` | Automated; provider-managed authenticated SMB | Headless + VGA device | same product launcher with `--display none` | menu/NBP/WinPE, authenticated SMB/BCD read, Setup, unattended install, cleanup |

Use the exact commands in the Pass 07 section of
`/Users/terry/Documents/PXE/CODEX_LUNA_R0_RUNBOOK_V13/README_FIRST.md`. The
local commands require the exact profile-bound payload to be published by
iPXE/HTTP; the SMB commands require the provider-managed session and use unique MAC/capture/root
identities. The product launcher owns the paired capture when
`--capture-image` is supplied; do not start a duplicate capture app.

## Exposure, risk, rollback, cleanup

| Field | Current Pass 06 closeout |
|---|---|
| Operation | Build 15 Windows Q2 foundation measurement on bridged `en7`; no install executed |
| Identity | Package, app/helper/PXECore hashes, CDHashes, ISO/assets, QEMU, wimboot/iPXE, and OVMF hashes above |
| Exposure | Host remains on bridged LAN with gateway `192.168.68.1`; no Windows transaction listener/client active at stop |
| Risk | A future SMB row can expose Windows source and PXE to the LAN unless provider ACL, signing/encryption, read-only, WinPE handoff, WAN blocking, and cleanup all pass |
| Rollback | Use normal product stop/cleanup; remove only row-owned QEMU, QMP, listeners, share, mount, lease, and evidence temporaries; do not force-enable catalog/profile state |
| Cleanup | Pass 06 had no transaction cleanup; two old packages moved recoverably to Trash; newest Build 15 package and helper retained |
| Evidence | Current blocked root above; Pass 05 roots above; each Pass 07 row gets a fresh unique root |
| Human Gate | Resolve/qualify the authenticated SMB provider and protected WinPE handoff, then run the four rows in order |

## Paste-ready next prompt

```text
PXEase R0 / Codex Luna Runbook V13 — PASS 07

Use this handover and README:
/Users/terry/Documents/PXE/Docs/PXEASE_R0_LIVE_PASS_07_HANDOVER_2026-08-23.md
/Users/terry/Documents/PXE/CODEX_LUNA_R0_RUNBOOK_V13/README_FIRST.md

Pass 06 is PREPARATION_COMPLETE / HUMAN_GATE / BLOCKED for live Windows Q2.
Do not run an install in Pass 06. In Pass 07 run exactly four fresh Windows
transactions in order: attended local Rufus-style with Cocoa/VGA, unattended
local Rufus-style headless, attended authenticated SMB with Cocoa/VGA, then
unattended authenticated SMB headless. Use 20,480 MiB and a hard 14,400-second
bound for each. Bind the exact ISO, profile UUID/payload, local iPXE source or SMB provider,
OVMF, QEMU, interface, client MAC, exact image UUID, any product transaction
identity, and evidence root. The local runner is
Scripts/run-windows-local-qemu-install.sh and boots the NIC through iPXE; the
ISO is a read-only Setup source, not a boot device. The SMB route is
Scripts/run-q0-product-transaction.sh with --capture-image,
--profile, --firmware uefi, and the appropriate display. Do not use guest SMB,
reusable credentials, or the bundled non-qualifying lab XML. Record all five
checkpoints, exact outcome, exposure, cleanup, contradictions, and hashes. If
any provider/ownership/WinPE/Setup/credential/display/cleanup checkpoint fails,
stop at Human Gate and preserve the blocked result. Never request or record a
sudo password.
```

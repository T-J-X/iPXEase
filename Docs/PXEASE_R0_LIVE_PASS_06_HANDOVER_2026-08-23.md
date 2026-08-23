# PXEase R0 live Pass 06 handover — 2026-08-23

## Disposition

Pass 05 is **`PASS`** for the requested Ubuntu unattended zero-touch product
route and is closed at the next Human Gate. The route booted the exact PXEase
published automated profile, installed Ubuntu without installer input, rebooted
from the one-shot PXE path to the local disk, reached the Ubuntu first-boot
login screen, produced both guest markers, and cleaned up the transaction.

One post-run harness check emitted a Python syntax error and did not write
`qmp-validation.json` into the root-owned transaction directory. This is a
launcher validation failure, not an install failure. The unchanged validator
was rerun against the retained QMP and effective-argv artifacts in the separate
repair root. Both outcomes remain visible and separately classified below.

## Paste-ready starter prompt for the next foreground task

```text
PXEase R0 / Codex Luna Runbook V13 — PASS 06

ROLE
Use the V10/V11/V12/V13 authority stack and this live Pass 06 handover:
/Users/terry/Documents/PXE/Docs/PXEASE_R0_LIVE_PASS_06_HANDOVER_2026-08-23.md

EXECUTION
- executor: official ChatGPT macOS desktop app, Codex surface, one foreground canonical conversation
- model: gpt-5.6-luna
- effort class: XHIGH; GUI effort xhigh
- approval policy: on-request
- sandbox: workspace-write for declared pass work
- web search: disabled
- MCP servers: zero enabled
- no subagents/delegation, plugins, dynamic tool suggestions, --yolo, or dangerous bypass

MISSION
Establish and measure the current Windows Q2 network foundation using the declared route.
Bind interface, DHCP/ProxyDHCP/TFTP/HTTP/service ownership, client/firmware/media identity,
recipe/configuration identity, and exact outcome. Keep Windows dimensions separate from the
accepted Linux Pass 05 result and from retained Pass 07 achievement.

DEPENDENCY AND STOP
Pass 05 is accepted as PASS from this handover. Read the last-24-hour evidence pointers in
/Users/terry/Documents/PXE/CODEX_LUNA_R0_RUNBOOK_V13/README_FIRST.md before acting. Preserve
contradictions and failed outcomes, validate authority separately from product status, use all
five checkpoints, and stop at the next Human Gate with operation, identity, exposure, risk,
rollback, cleanup, evidence destination, and a Pass 07 handover if the route closes. Never
request or record a sudo password.
```

## Authority and pass-to-pass continuity

- Authority: V10/V11/V12/V13, the accepted Pass 04 predecessor, the fresh Pass
  05 evidence below, and this live handover. The V13 README is the operator
  overlay; it does not rewrite historical authority.
- The next pass must read and accept this handover before operating. At the
  close of Pass 06, write or update the Pass 07 handover with disposition,
  exact identities/hashes, contradictions, exposure, risk, rollback, cleanup,
  evidence destination, and a paste-ready next prompt. Repeat this chain for
  every later pass when a next pass is authorized.
- Historical handovers and evidence roots remain immutable. A later Windows,
  physical, UI, recipe, or Gemma result must not relabel Pass 05 or Pass 07.
- Never request or record a sudo password. The operator alone types local
  authentication at an explicit Human Gate.

## Accepted predecessor: Pass 04

Pass 04 is accepted as the predecessor from its completed UEFI attended
transaction and cleanup records:

| Dimension | Accepted value |
|---|---|
| Evidence root | `/Users/terry/Documents/PXE-Evidence/2026-08-22/pass04-s21-s22-attended-uefi-cocoa-httpfix-5c5084e-20260822T214326Z/` |
| Result | `COMPLETE`; S21 UEFI PXE/data-plane and S22 attended install/local-disk reboot |
| Image | `DC150B4A-26CA-4D34-885A-35379FBE5543`; Ubuntu 24.04.4 desktop amd64; SHA-256 `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e` |
| Pass 04 profile | `DEE9674D-F04C-4465-8825-567268CC0DCC`; attended UEFI; `install_mode=manual` |
| Client/server | MAC `52:54:00:12:34:78`; lease `192.168.68.122`; server `192.168.68.107`; interface `en7` |
| Firmware | Accepted Pass 04 OVMF code SHA-256 `b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d`; VARS template SHA-256 `5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e` |

## Exact Pass 05 identity

| Dimension | Measured value |
|---|---|
| Transaction root | `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-linux-ubuntu-zero-touch-20260823T041741Z/` |
| Source at launch | `a5475724bfda9ac990d3c58c9b6383ea164509f2` |
| Build evidence | `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-build-20260823T051300Z-v8/` |
| Installer package | `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-build-20260823T051300Z-v8/PXEStudio-local-helper-0.1.0-13-20260823T041248Z.pkg` |
| Package receipt | `dev.pxestudio.local-helper.component`, version `13`, volume `/` |
| Installed app | `dev.pxestudio.app`; CDHash `3ad960075c1a2e0545d6605a7ffa8dfad6039bd6`; executable SHA-256 `6fbc45a7ecf9d854808b8e38f7faa4690c6dc4f35be3b6fcfcd940857acc0f40` |
| Installed helper | `dev.pxestudio.daemon`; CDHash `bb929d6ea4b5ebee66d2afd8a029ca59a2730a69`; executable SHA-256 `f298195b9bbb1c752dcb0b4df25f37302fc73f87f802095d74a55f9c2ec4a7b8` |
| Image | `DC150B4A-26CA-4D34-885A-35379FBE5543`; Ubuntu 24.04.4 Desktop amd64; 6,655,619,072 bytes; SHA-256 `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e` |
| Automated profile | `964DFC34-D43A-4BF3-8347-663F17E2979C`; revision `12`; `ubuntuAutoinstall`; enabled |
| Recipe pack | `org.pxestudio.core` `1.2.0`; manifest SHA-256 `a3f8480fce80f0a8121ee1f54c8cd06b98b5cad4adf684254dfd3e6096714c89` |
| NoCloud user-data | `/unattended/964DFC34-D43A-4BF3-8347-663F17E2979C/user-data`; 802 bytes; SHA-256 `d53f74e08551a4cf99a371784be791790a382da55ae13b291956a1ec2990430c` |
| NoCloud meta-data | `/unattended/964DFC34-D43A-4BF3-8347-663F17E2979C/meta-data`; 92 bytes; SHA-256 `e123311466ee6690d8117da79cdafa5580dc79dfe5f1819fe9d28ca9ba7585c8` |
| Publication | generation `F3602F99-814A-4357-A0BC-68E38C7C23C8`; operation `EC730AC9-9204-4D44-8E15-820DD497B676`; catalog revision `53`; catalog SHA-256 `b42b11dc89d04c3c1fe3102701f77c57f527380b122591d9e5b22b4890495885` |
| Server/client | `en7`; server `192.168.68.107:9090`; MAC `52:54:00:12:34:63`; lease `192.168.68.112/24`; gateway observed `192.168.68.1` |
| QEMU | 11.1.0; executable SHA-256 `27ff429fffac522097bfb5cc02620f726d2aeaaac04019bc10c906fd64e5360b`; `q35,accel=tcg`; 20,480 MiB RAM; 4 vCPUs |
| Firmware | OVMF code SHA-256 `b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d`; runtime VARS after SHA-256 `cc046caeb5bc874b1b6fafa344ff963b6a188b277b024e6546e25f7a2284bdf8`; NIC ROM SHA-256 `26be36901db7f8181c306cc62bd74891d8646528965a78e40cceadba5dd7c8e7` |
| Guest disk | Retained sparse raw 60 GiB disposable disk at `install-disk.img`; QEMU reports 9.44 GiB allocated after install |
| Boot/capture | `-boot once=n`; Cocoa display; no host ISO/CD shortcut; capture bound to the exact profile/image |

## Five Pass 05 checkpoints

### 1. Predecessor and preflight — PASS

Pass 04 was accepted. The Build 13 app/helper, exact image/profile/recipe
binding, UEFI pair, QEMU, network interface, and capture service were bound.
The same-run preflight passed all 10 checks and the live service started before
QEMU. The root retains `manifest.txt`, `publication-live/`, topology, health,
and preflight snapshots.

### 2. PXE publication and client — PASS

The UEFI client received `192.168.68.112`, server `192.168.68.107`, NBP
`snponly-unsigned.efi`, the iPXE menu, the exact automated profile, and the
bound Ubuntu kernel/initrd. The retained `serial.log` shows the profile and
asset routes; `profile.ipxe` contains the authoritative `autoinstall`, exact
NoCloud URL, and the `---` casper delimiter.

### 3. Seed and installer operation — PASS

`publication-live/manifest.json` binds the exact kernel, initrd, ISO,
`user-data`, and `meta-data` bytes. The Cocoa screenshots show Subiquity,
curtin extraction, package configuration, and `Installation finished` without
manual installer selection. The active profile was product-published through
`/unattended/<profile-UUID>/`, not a historical session UUID.

### 4. Disk install and automatic reboot — PASS

The read-only marker record confirms `PXE_INSTALL_SUCCESS`. After the install
shutdown, serial output records UEFI `Boot0007 "Ubuntu"` from the GPT local
disk, not a second PXE selection. The TianoCore/Ubuntu reboot capture is
`screenshots/qemu-20260823T053714Z.png`, SHA-256
`406ff99b8a6d3ca96ce876088fdacb492581555cf19051370b1c452f0449307e`.

### 5. First boot, policy, and cleanup — PASS

The guest reached the Ubuntu graphical login screen without input. The
first-boot capture is `screenshots/qemu-20260823T053914Z.png`, SHA-256
`8eacffd65510dd97f6e1c5639605a78ebff75ec7def19c6522de1c709641c1b0`.
The EFI partition read-only check confirms `PXE_FIRST_BOOT_SUCCESS` and
`PXE_INSTALL_SUCCESS`; both marker values and hashes are in the repair root.
The bound user-data creates local `ubuntu` with a locked password (`!`),
disables SSH installation/password login, disables root, and writes the
first-boot marker. No sudo password was requested or recorded.

`cleanup.txt` reports `transaction-cleanup-result: PASS`, no remaining
transaction processes/listeners, QMP socket/runtime removal, and persistent
helper retention. `post-stop-topology.txt` reports no transaction listeners;
the persistent helper is the expected retained service.

## Nonzero and environment/tooling classification

- `launcher.stderr.log` records a Python syntax error in the post-run QMP
  validation block and the original root therefore has no
  `qmp-validation.json`. This is a harness post-check failure after the guest
  route completed, not an installer, firmware, PXE, or product-route failure.
- The unchanged validation block was rerun against the retained artifacts in
  `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-postvalidation-repair-20260823T065100Z/`;
  repair `qmp-validation.json` SHA-256 is
  `19c247e3f680b6b2811278b0220e5f3a8d39fa868481ac6d10217928799acec9` and it
  exited 0. The repair marker record SHA-256 is
  `9f53004e5040b85eff022077cfad950bf9452a6e7bd35108e77cb1c590f2962d`.
- Earlier Build 12 diagnostic evidence remains a non-PASS root:
  `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-linux-ubuntu-zero-touch-20260823T035200Z/`.
  It reached the live ISO but did not prove seed fetch, install, reboot, or
  first boot. It is not overwritten or promoted.
- The separate Sparkle test-loader failure (`@rpath/Sparkle.framework`) is
  an environment/test-loader result and remains separate from this product
  PASS.

## Exposure, risk, rollback, cleanup, and next gate

| Field | Pass 05 closeout |
|---|---|
| Operation | Product-published Ubuntu unattended install on a fresh UEFI QEMU client; guest then closed after first-boot observation |
| Exposure | Bridged `en7`, `192.168.68.107:9090`, LAN DHCP/ProxyDHCP/TFTP/HTTP; the active run had Internet-backed apt traffic, which is a recorded risk and must not be repeated in future unattended routes |
| Risk | Disposable guest disk was written; other LAN PXE clients could see the menu during the bounded capture; online package updates made the run slow and broadened exposure |
| Rollback | Stop the product service through the normal product path, remove only transaction-owned processes/listeners/QMP state, and retain evidence. Do not delete historical roots or direct-edit catalog state |
| Cleanup | QEMU/window, QMP runtime, transaction publication/listeners, and capture processes cleaned; persistent helper retained; disk image retained as evidence pending a separately authorized cleanup decision |
| Evidence | Primary root above; repair root above; V13 README and this handover updated |
| Decision | Pass 05 accepted. Proceed to Pass 06 Windows Q2 network foundation at its next Human Gate |

## Future unattended carry-forward

- Use 20,480 MiB RAM.
- Use Cocoa capture for screenshots but no manual guest input.
- Use a four-hour bound: `--timeout 14400 --capture-duration 14400`.
  The source launcher now defaults to 14,400 seconds, but that source change
  is not part of installed Build 13 until a new build/package is rebound.
- Deliver PXE, ISO, and exact NoCloud seed locally, then block/remove the
  guest's default WAN route. Do not allow online apt refreshes or broad
  Internet package downloads in unattended qualification.
- Keep Gemma as an import/editor recommendation layer only. Exact signed,
  hash-bound recipe/configuration, image, pack, and qualified adapter checks
  remain the final Automated unlock.
- Each next pass must write its own handover for the following pass when
  authorized, preserving all nonzero outcomes and Human Gates.

## Evidence hashes

| Artifact | SHA-256 |
|---|---|
| `manifest.txt` | `b28b52c2cf428103d84d839c47dbb37b66c4d83f1f052157408a7083910ab3b4` |
| `qemu-effective-argv.json` | `05c988cf80b3b4925e29f60506366820b3f097c2fae136d39d3a31a11aea9661` |
| `qemu-runtime-qmp.json` | `57873751bc6da7b4e415097fd4328f9f22b9244b5a84fd96e7d70bf43b804a89` |
| `serial.log` | `51afa050b24deccef834147556ac7e86c84cbbd3fca55cd8c394c873807fcad9` |
| `cleanup.txt` | `4233769b1ce3c9d76f88834d985e125c4b64359764aa906dfd46cef750540229` |
| `post-stop-topology.txt` | `d9eba9973b598991a67ec1c73e04eba77dec81c60e76f3373c30d35ecf27438b` |
| `installed-identities.txt` | `f10100577b8062c95a2629ac524fdc4f5a48ddb3bf0c72c891a9af95ce783281` |
| `publication-live/verification.json` | `d440e23dc3932c788d1b84c406e13956ba2a9f6ea40c37bdeb26740b17356d61` |

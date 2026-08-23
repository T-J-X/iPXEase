# PXEase R0 live Pass 07 handover — 2026-08-23

## Disposition

Pass 06 is **`HUMAN_GATE` / `BLOCKED`** for Windows Q2. The current Windows
foundation was measured, the profile editor was extended, and a Build 14
attended-capture launch was attempted, but the root helper process could not be
restarted without the operator's macOS authorization. Q2 remains **OPEN**.
There is no current Windows menu-entry, WinPE, SMB-read, or Windows Setup
outcome to promote.

The installed Build 14 app now contains the fail-closed unavailable-provider
repair and the Attended/Unattended lab profile surfaces. The running system
helper is still the previous Build 13 process image and rejected the V13
14,400-second bound at service start. The authority still requires
authenticated SMB2/3, guest disabled, read-only access, per-session ACL,
one-time credential, signing, encryption, and a protected WinPE handoff. This
contradiction and the failed live attempt are retained.

## Accepted predecessor and Pass 06 evidence

Pass 05 remains accepted as `PASS` from:

`/Users/terry/Documents/PXE/Docs/PXEASE_R0_LIVE_PASS_06_HANDOVER_2026-08-23.md`

Its primary and repair roots remain immutable:

- `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-linux-ubuntu-zero-touch-20260823T041741Z/`
- `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-postvalidation-repair-20260823T065100Z/`

Pass 05 acceptance was rechecked in `pass05-acceptance.txt`. The original
launcher post-run Python syntax error and the unchanged-validator repair remain
separate. The repair artifacts are `qmp-validation.json` SHA-256
`19c247e3f680b6b2811278b0220e5f3a8d39fa868481ac6d10217928799acec9` and
`guest-marker-verification.txt` SHA-256
`9f53004e5040b85eff022077cfad950bf9452a6e7bd35108e77cb1c590f2962d`.

Fresh Pass 06 root:

`/Users/terry/Documents/PXE-Evidence/2026-08-23/pass06-windows-q2-foundation-20260823T060654Z/`

The scaffold validator reports `complete`, explicitly
`scaffold-only`; it does not qualify a live PXE client, WinPE/Setup, SMB, or
installation outcome. Evidence-root `evidence-hashes-final.txt` SHA-256 is
`66ecba09dd21fb96f79d9e65826b9aeba3a4f383cdf8c7c9942bff2b97691ea5`.

The authorized live-attempt root is:

`/Users/terry/Documents/PXE-Evidence/2026-08-23/pass06-windows-q2-live-20260823T071500Z/`

Its `attempt-summary.txt` records both launch forms, the no-listener result,
cleanup, and the parser defect. `source-repair.txt` records the uninstalled
source repair and exact post-repair file hashes. No live Q2 claim follows from
either file.

The current Build 14 live-attempt root is:

`/Users/terry/Documents/PXE-Evidence/2026-08-23/pass06-windows-q2-live-20260823T075000Z/`

Its `attempt-summary.txt` SHA-256 is
`58ac4a2b01484023d06b5f41afba603193efaf7c8ebe2a4b16a8141f8a6f66e5`. The
new app accepted the four-hour request and passed nine preflight checks; the
running old helper rejected the duration before starting the transaction.
The accompanying `source-repair.txt` SHA-256 is
`12d3cae2f15f33e0be94716e7b9194eaa6df0c68b823e9e942f823c60fb831d3`.

## Exact measured identity

| Dimension | Measured value |
|---|---|
| Source | Installed candidate measured at `5f9ba64` lineage; current worktree has uncommitted source repair and is not installed |
| Installed app | `/Applications/PXE Studio.app`; Build `14`; executable SHA-256 `6966fd023af26df49eb4f6c4bbaa2847b7247f5a4c2815d702f010e3bf196753`; prior app retained at `/Applications/PXE Studio.app.pass05-backup-20260823T065000Z/` |
| Installed helper payload | `dev.pxestudio.daemon`; Build 14 executable SHA-256 `3a9b924220bf5ec40b2d6cb4df0c03b87119f8f3008fd385a91d9acbf821a9a2` |
| Running helper process | PID `99068`; prior Build 13 executable image SHA-256 `f298195b9bbb1c752dcb0b4df25f37302fc73f87f802095d74a55f9c2ec4a7b8` |
| HTTP child | SHA-256 `18778a90163d3e083d0d84508658e09ee8abaf7944628faa2b7335632f1f5ed3` |
| Package | `dev.pxestudio.local-helper.component`, prior receipt version `13`; Build 14 archive is unsigned local output and is not a package receipt |
| Interface | `en7`; host `192.168.68.107/24`; gateway `192.168.68.1`; physical link active |
| Persistent owner | launchd system job `dev.pxestudio.daemon`, root PID `99068` |
| Transaction listeners | None observed on TCP `9090` or UDP `67/69`; both authorized launch forms produced no QEMU, PXEHTTPServer, dnsmasq, or transaction client |
| Qualified media | Windows 11 IoT Enterprise LTSC 2024, x86_64, build `26100.1742`, image `B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B`, 5,144,817,664 bytes, SHA-256 `4f59662a96fc1da48c1b415d6c369d08af55ddd64e8f1c84e0166d9e50405d7a` |
| Recipe | `org.pxestudio.windows11.ltsc2024`; installed catalog remains core pack `org.pxestudio.core` `1.2.0` with prior manifest SHA-256 `a3f8480fce80f0a8121ee1f54c8cd06b98b5cad4adf684254dfd3e6096714c89`; source now includes a non-qualifying hash-bound Windows lab answer-file asset |
| Windows assets | `boot/bcd` SHA-256 `8fe93d6764c2c7ea87b782bd5b47af77c40d93e67e539f28acc6a3b21896537d`; `boot/boot.sdi` SHA-256 `cd2c00ce027687ce4a8bdc967f26a8ab82f651c9becd703658ba282ec49702bd`; `sources/boot.wim` SHA-256 `3d6794c7b18f2ba5b3d42e3e3eab5227180edde390e3937861f81f9e69d7a3c3` |
| wimboot | Pinned version `2.9.0`; installed resource SHA-256 `5f067ccdc4d084d5bf77b6c853bd0f8402dfc2b4cd1b103d358993ae97fae8e3` |
| iPXE | Pinned version `2.0.0`; installed x86_64 `snponly.efi` SHA-256 `f61c2ce34e05d7d857633df2e512d547df75b6aa18b2da152a7c9af222cfe28f` |
| QEMU fixture | QEMU `11.1.0`; executable SHA-256 `27ff429fffac522097bfb5cc02620f726d2aeaaac04019bc10c906fd64e5360b`; no Q2 process spawned |
| OVMF fixture | Accepted Pass 05 code SHA-256 `b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d`; no Q2 VARS/client created |
| Planned client | UEFI x86_64, `e1000e`; no MAC allocated, no firmware attempt observed |

The installed catalog shows the Windows image `ready` and the Windows manual
profile enabled/default, but `compatibility_evidence` contains **0 rows**.
The retained active generation contains Ubuntu only; no Windows menu entry is
published. The relevant captures are:

- `q2-windows/candidate-identity.txt` SHA-256 `46807748c7000a7d5f5afd4826aee82fbbbf84eed9ca396bade4f848f4f97bee`
- `q2-windows/media-and-assets.txt` SHA-256 `12ee9f684a770fbedc57ca2ae56d71e84dcd560a1e847244ba239f83e5d8ab01`
- `q2-windows/publication-and-catalog.txt` SHA-256 `d803841a2f7235f40d8d19e4b54bf7fd32c0a4aed6ecaa7025afd3d63267e37d`
- `q2-windows/host-state.txt` SHA-256 `01078dc1601f6e6f68b43edc98c112d2696b2da68e03d3bd0907abf8e8c2fe3f`
- `authority-integrity.txt` SHA-256 `4fd449e02e21ebef77acf945f23ec39cc2754f5bc5f627c152d247d3bad0f024`

## Five checkpoints

### 1. Predecessor and preflight — PASS

Pass 05 was accepted from the live handover. V10/V11/V12/V13 route,
hashing/provenance contracts, selected Windows/QEMU skills, and exact Pass 05
primary/repair roots were read. The Q2 workflow scaffold and current host
preflight completed without live-service mutation.

### 2. Publication and ownership — BLOCKED / OPEN

The exact Windows media and bootstrap assets are present and hash-bound. The
Build 14 app contains creatable Attended and disabled Unattended lab profiles,
the compatibility toggles, and a separate SMB credential-policy tab. The
installed catalog/profile state was not migrated or promoted by this source
build. Publication is fail-closed: zero compatibility evidence and no Windows
entry in the active generation. The persistent root helper is the only PXEase
owner observed; no current ProxyDHCP/TFTP/HTTP transaction owner or listener
exists. DHCP/router ownership was not reconfigured or claimed.

### 3. Client, firmware, and media — NOT RUN

The Build 14 attended-capture launch reached app preflight, but the running
Build 13 helper rejected the 14,400-second bound before starting the service.
Therefore there is still no current MAC, lease, firmware PXE attempt, NBP
acquisition, wimboot execution, WinPE network state, or Setup entrypoint. Pass
05's Ubuntu UEFI client identity is not Windows evidence.

### 4. Exact outcome and contradictions — HUMAN GATE

Measured outcome: `Q2 OPEN; HUMAN_GATE after the Build 14 app / Build 13 helper
authority mismatch`.

No Windows menu entry, WinPE client, SMB read, or Setup outcome exists. The new
app accepted the declared 14,400-second capture and passed nine preflight
checks; the running helper still rejected that bound before service start. The
source parser is repaired to the V13 bound, the source runtime now uses the
explicit unavailable provider, and the app now exposes the Windows profiles and
SMB tab. A qualified authenticated provider and protected WinPE credential
handoff are still absent. Historical S9 guest-readable notes and retained Pass
07 achievement are not current Q2 proof and are not promoted.

### 5. Cleanup and next gate — PASS / STOP

No transaction was started, so no guest disk, QEMU runtime, HTTP/PXE listener,
SMB share, mount, credential, or WAN route was created. The admission and SMB
ledgers are empty. The Build 14 app is installed; the persistent helper remains
the previous retained process until the operator restarts it at the Human Gate.
No sudo password was requested or recorded.

## Exposure, risk, rollback, and Human Gate

| Field | Pass 06 closeout |
|---|---|
| Operation | Build 14 app launch for the attended Windows Q2 foundation transaction on controlled bridged `en7`, using the exact LTSC media and UEFI/e1000e route; app preflight passed, prior helper rejected the four-hour bound |
| Identity | Build 14 app SHA-256 `6966fd023af26df49eb4f6c4bbaa2847b7247f5a4c2815d702f010e3bf196753`; running helper SHA-256 `f298195b9bbb1c752dcb0b4df25f37302fc73f87f802095d74a55f9c2ec4a7b8`; Windows image `B6F0…B49B`; wimboot/iPXE/OVMF/QEMU hashes above; attended Q2 uses Cocoa/VGA, later Pass 07 uses the 20,480 MiB and four-hour bound |
| Exposure | Host is on bridged LAN `en7` with default gateway `192.168.68.1`; no Q2 listener or client was active at stop |
| Risk | A future live attempt could expose PXE to other LAN clients and the Windows source unless authenticated SMB2/3, ACL, read-only, credential expiry, protected WinPE handoff, and cleanup are qualified. The lab guest/no-password profile mode is explicitly not acceptable proof. |
| Rollback | Do not force-enable the profile or direct-edit catalog/publication. If authorized later, stop through the normal product path, remove only transaction-owned listeners/share/mount/QMP state, and retain evidence. |
| Cleanup | Pass 06 required no transaction cleanup; empty `windows-admissions.json` and `smb-shares.json` retained. Persistent helper intentionally remains. |
| Evidence destination | Foundation root above, prior no-op root above, and current Build 14 root `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass06-windows-q2-live-20260823T075000Z/`; all fresh artifacts and hashes retained there. |
| Required human decision | Technical Human Gate: provide or qualify the Windows worker/provider and protected WinPE credential handoff, then install and identity-bind the repaired candidate before any Q2 retry. The operator authorization is recorded; no credential is requested or recorded here. |

## Paste-ready starter prompt for the next foreground task

```text
PXEase R0 / Codex Luna Runbook V13 — PASS 07

ROLE
Use the V10/V11/V12/V13 authority stack and this live Pass 07 handover:
/Users/terry/Documents/PXE/Docs/PXEASE_R0_LIVE_PASS_07_HANDOVER_2026-08-23.md

EXECUTION
- executor: official ChatGPT macOS desktop app, Codex surface, one foreground canonical conversation
- model: gpt-5.6-luna
- effort class: CRITICAL; GUI effort xhigh
- approval policy: on-request
- sandbox: workspace-write for declared pass work
- web search: disabled
- MCP servers: zero enabled
- no subagents/delegation, plugins, dynamic tool suggestions, --yolo, or dangerous bypass

MISSION
First requalify current Windows Q2 with an attended Windows install using the
already-qualified ISO and a visible QEMU VGA/Cocoa display. Do not start the
unattended Pass 07 Windows installation until that attended Q2 route is PASS.
Then run Pass 07 as a separate headless, watched unattended transaction.
Reconcile the Windows Pass 07 state without relabelling history. Preserve:
achievement_status=ACHIEVED_RETAINED,
reproducibility_status=OPEN_FAILED_REPLAY,
release_qualification=REQUALIFICATION_REQUIRED.
Keep the Pass 05 Ubuntu result, this Pass 06 Windows Q2 Human Gate, any retained
Windows achievement, and any new replay as separate platform/transaction facts.

AWARENESS
Pass 06 measured the current Windows foundation, added the Build 14 profile and
SMB-policy surfaces, and recorded two no-op/blocked launch roots:
/Users/terry/Documents/PXE-Evidence/2026-08-23/pass06-windows-q2-foundation-20260823T060654Z/
/Users/terry/Documents/PXE-Evidence/2026-08-23/pass06-windows-q2-live-20260823T071500Z/
/Users/terry/Documents/PXE-Evidence/2026-08-23/pass06-windows-q2-live-20260823T075000Z/
The Build 14 app is installed, but the running system helper is the prior
process image and rejected the 14,400-second bound. The installed catalog has
zero Windows compatibility-evidence rows and no Windows active-generation menu
entry. The source runtime uses the explicit unavailable provider, and the app
now offers Attended, Unattended lab, and a separate SMB credential-policy tab.
A qualified authenticated provider and protected WinPE credential handoff are
still required. Do not force-enable or relabel it.
Locate the attributable retained achievement and failed replay roots separately
before any requalification decision.

DEPENDENCY AND STOP
Use all five checkpoints. Preserve every contradiction and nonzero outcome. Stop
at the applicable Human Gate with operation, identity, exposure, risk, rollback,
cleanup, evidence destination, and the required decision. Never request or record
a sudo password.
```

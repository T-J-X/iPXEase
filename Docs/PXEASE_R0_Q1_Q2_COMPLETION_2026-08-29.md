# PXEase R0 Q1/Q2 completion record — 2026-08-29

This is the current, evidence-bound Q1/Q2 status record and the closeout record
for **Pass 07**. It supersedes only the
live-status statements in earlier Windows and Linux handovers. The dated
handoffs, failed candidates, screenshots, packages, and evidence roots remain
historical records and must not be rewritten or deleted.

## Current disposition

| Gate | Disposition | Authoritative evidence |
| --- | --- | --- |
| Q1 Linux attended | `PASS` | `/Users/terry/Documents/PXE-Evidence/2026-08-22/pass04-s21-s22-attended-uefi-cocoa-httpfix-5c5084e-20260822T214326Z/` |
| Q1 Linux unattended | `PASS` | `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-linux-ubuntu-zero-touch-20260823T041741Z/` plus `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-postvalidation-repair-20260823T065100Z/` |
| Q2 Windows protected SMB attended | `PASS` | `/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-controlled-diagnostic-smb-build95-20260829T091817Z/` |
| Q2 Windows protected SMB unattended | `PASS` | `/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-unattended-smb-build95-20260829T110140Z/` |

Q1 and Pass 07/Q2 are closed. The Windows unattended transaction installed,
rebooted from the local disk without a second PXE boot, completed its answer-file
route to the Administrator desktop, exited QEMU with status 0, and retained
complete cleanup proof.

## Q1 accepted result

Pass 04 proved the Ubuntu 24.04.4 Desktop amd64 UEFI PXE data plane and an
attended install/local-disk reboot. Pass 05 then proved the exact product-owned
unattended profile, published NoCloud seed, automatic installation, local-disk
first boot, `PXE_INSTALL_SUCCESS`, `PXE_FIRST_BOOT_SUCCESS`, and transaction
cleanup. The qualifying image is
`DC150B4A-26CA-4D34-885A-35379FBE5543`, SHA-256
`3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e`.

The Pass 05 post-run Python error remains retained as a harness post-check
failure. The unchanged QMP and marker validators were rerun read-only in the
repair root. It does not erase the product route and it is not silently omitted.

## Q2 immutable Build 95 identity

| Dimension | Bound value |
| --- | --- |
| Source at attended launch | `57d969548ab197d6358d68eccc9aeed044a2e27b` |
| Source at unattended launch | `0a9a12653d922cb8e6ecc69069de3619a3e698b1` |
| Package | `/Users/terry/Documents/PXE/dist/pass07-smb-ntlm-fix/PXEStudio-local-helper-0.1.0-95-20260829T090203Z.pkg` |
| Package SHA-256 | `48e33a588797dcd2b7e4dfabc9d52e08570139695f516e5ad919c3bba19b8899` |
| App executable SHA-256 | `5aab1eaa077d5a6d81795b25d440ebb520bc40a4118abcafa14a44310595a0a8` |
| Helper SHA-256 | `a46dd2c73db066dc7640f460c43d85e933ccae3945b7d7a4b1bd1baf8f73fba3` |
| HTTP server SHA-256 | `68cd10918360aa6ae1e8746cc2f999336869c8bff76478c8dcbe8aae6e35630c` |
| PXECore SHA-256 | `f8bd76e65e60932bf40daf190e193ae592a0ac4aeb03cbf1e14cce4490303f27` |
| PXEServiceKit SHA-256 | `aadb5fb66ad900a815741ced67a99ec18043be0a3a16d8695992f80a63e2ad7e` |
| WinPE bootstrap SHA-256 | `7c4131a63260ffa33bad86c621e8735cec0068887deb49e2a6221df7968f4d1c` |
| Windows image | `B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B`; Windows 11 IoT Enterprise LTSC 2024 x64, release `26100.1742` |
| ISO identity | 5,144,817,664 bytes; SHA-256 `4f59662a96fc1da48c1b415d6c369d08af55ddd64e8f1c84e0166d9e50405d7a` |
| Selected WIM image | index `2`; edition ID `IoTEnterpriseS` |
| Attended profile | `C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C` (`ATTENDED_SMB`) |
| Unattended profile | `C3C96D96-E455-43FD-B45C-B6351AD553FD` (`UNATTENDED_SMB`) |
| Qualification VM | UEFI/q35, TPM 2.0 through `swtpm`, 20,480 MiB RAM, 4 vCPUs, 100 GiB NVMe disk, one-shot network boot |

## Root cause and final media topology

Build 91 proved that Windows Setup authenticated to the protected UNC source,
opened `sources/install.wim`, and selected index 2. Setup later assigned its
media-layout source to `Z:` and failed in
`CDlpActionWimLayout::ActionMediaToLayout` with `0x8007003A`. The WIM and SMB
transport were not the failing boundary; Windows Setup required a stable local
media-layout container in addition to the remote install image.

Build 95 supplies that split topology:

1. iPXE/wimboot loads WinPE plus a hash-bound `pxease-media.iso` generated from
   the qualified Windows source.
2. The Rust WinPE bootstrap validates the ISO byte count, whole-file hash, and
   marker, then uses Windows VirtDisk APIs to attach it read-only and permanent
   for Setup's media-layout lifetime.
3. The bootstrap maps the protected SMB source temporarily, recursively checks
   the boot/EFI trees and top-level Sources layout, compares mapped and UNC
   identities, and reads `install.wim` at the beginning, middle, and end.
4. The temporary drive-letter mapping is detached. The authenticated,
   deviceless UNC session remains available.
5. Local `setup.exe` receives the protected UNC
   `\\server\\one-time-share\\sources\\install.wim` as the install image while
   the attached local ISO supplies the media layout.

This is an intentional product binding, not a manual VM workaround. It preserves
the requirement that the multi-gigabyte `install.wim` is delivered by the
protected SMB route while giving Windows Setup the local layout semantics it
requires.

## Protected SMB security and health contract

The qualifying source is a per-session PXEase-owned share with a one-time,
client-bound credential. TCP 445, the credential broker, native SMB daemon
lease, signed/encrypted read-only SMB3 verification, exact generation, and
owned share/lease are all required before QEMU starts. Credentials and opaque
share names are not copied into this document.

The old UI contradiction is resolved at the service-model boundary: the
attended evidence records a running SMB component with the active generation,
TCP 445 and broker endpoints, one protected owned share/lease, and completed
signed/encrypted read-only SMB3 verification. Current source adds a typed
`protectedWindowsSMBReady` evidence kind so the app cannot infer readiness from
an unrelated text string. The Overview transfer card reports `SMB ready` and
states that its throughput graph meters HTTP boot assets only; SMB 445 traffic
is intentionally not included in that graph.

## Attended Build 95 result

The attended transaction passed the former 5% blocker, completed Windows
installation and OOBE, reached the Administrator desktop, and shut down. Serial
evidence records exactly one UEFI PXE boot followed by three Windows Boot
Manager starts from the local NVMe disk. Runtime health remained ready throughout.

`cleanup.txt` reports `transaction-cleanup-result: PASS`, no remaining owned
processes/listeners or verification mounts, TPM/QMP runtime removal, no new SMB
role accounts, native `smbd` restored to its pre-run state, and the helper log
retained. `post-stop-topology.txt` reports `result: PASS`.

The evidence directory name retains `controlled-diagnostic` because it was
allocated before the run became the first complete attended pass. The directory
must not be renamed; its contents and transaction identity are authoritative.

## Unattended Build 95 result

The unattended profile completed Windows Setup and its answer-file path without
guest input, rebooted from the 100 GiB local NVMe disk, and reached the usable
Administrator desktop. Retained serial evidence records exactly one iPXE start
and two Windows Boot Manager starts. The clean desktop frame at
`screenshots/qemu-20260829T125424Z.png` is SHA-256
`488990534513054b3790bd12d86521b190ab9e4a77eef551ef83f0c8220e48b8`.

Build 95 did not include a post-proof guest shutdown command, so the completed
desktop remained running after its display entered normal idle power-off. The
operator later selected Windows shutdown after observing the completed desktop;
this was after unattended installation and first-logon completion. QEMU exited
normally with status `0`. Runtime protected-SMB health remained `PASS` from the
first observation through `2026-08-29T14:13:46Z`.

`cleanup.txt` records `transaction-cleanup-result: PASS`, no remaining owned
processes, listeners, or SMB verification mounts, TPM cleanup `PASS`, native
SMB state restoration `PASS`, and no newly retained role accounts.
`post-stop-topology.txt` records `result: PASS`. The transaction completed at
`2026-08-29T14:14:04Z`.

Current qualification tooling adds a capture-only delayed Windows shutdown and
an opt-in, fail-closed pre-bound QEMU-exit requirement so future unattended
install evidence closes without this final post-success operator action.

## Pass 07 closeout result

The week-long Build 52-95 protected-SMB investigation is Pass 07 itself. It is
not a new side campaign and does not create an extra pass number. Both lanes and
their exact cleanup have passed, so the route advances directly to Pass 08.
Build 52-94 failures stay retained as forensic history and are not carried as
the active operator workflow.

## Post-closeout Build 97 boundary

Build 95 remains the immutable attended/unattended Q2 authority. Subsequent
source cleanup did not alter that historical package or evidence. The current
installed post-Q2 baseline is Build 97 from source commit
`ea59617430ae392c22ecef9e7f3f249de5b08a5c`:

| Dimension | Build 97 value |
| --- | --- |
| Package | `/Users/terry/Documents/PXE/dist/post-q2-startup-hardening-build97/PXEStudio-local-helper-0.1.0-97-20260829T150437Z.pkg` |
| Package SHA-256 | `c5639bffbc3852285bfbeb268286732db4e02d218785b5c1ca974a1cb4ae33c5` |
| Application CDHash | `085b2be948c30e73cccebf9884e0610231f74294` |
| Helper CDHash | `b842b4dff4437fab1a335c09dba32e553c0f89f5` |
| Swift/Xcode evidence | `/Users/terry/Documents/PXE-Evidence/2026-08-29/build97-swift64-ea59617-20260829T150037Z/` |
| Package evidence | `/Users/terry/Documents/PXE-Evidence/2026-08-29/build97-package-ea59617-20260829T150424Z/` |
| Installed smoke evidence | `/Users/terry/Documents/PXE-Evidence/2026-08-29/build97-installed-smoke-ea59617-20260829T151242Z/` |

Build 97 adds the completed Swift/Xcode/Rust cleanup plus two installed-startup
corrections discovered in Build 96 smoke testing: runner-only snapshots no
longer issue unsupported control-plane enrichment commands, and the current
`Library/catalog.sqlite3` / `State` layout no longer triggers a false legacy
data-root migration. Migration itself now preflights every destination and
rolls back only files created by the failed transaction.

The exact Swift 6.4 run passed 968 tests with zero failures or skips plus one
known expected macOS-beta mini-TFTP issue. The universal package and installed
CDHash pair passed independent audit. The installed app retained 2 images and 7
profiles and ran offline for more than 15 minutes with zero occurrences
of the former migration or runner-surface errors; QEMU and TCP 445 remained
stopped. This is post-pass package/install/offline evidence. It neither replaces
Build 95's live evidence nor requires the already-passed Q2 lanes to be rerun
unchanged.

## Work after Pass 07/Q2

Closing Q1/Q2 does not close R0. The remaining dependency-ordered work is:

1. Pass 08: exact qualification-campaign/publication admission, recipe-pack,
   Secure Boot, and Gemma trust-boundary qualification.
2. Pass 09: representative physical x86_64 wired-IPv4 client qualification.
3. Pass 10: privileged helper/app lifecycle and S35.
4. Pass 11: complete installed UI, accessibility, and Image Library matrix.
5. Pass 12: runtime/performance work, including replacing the measured fixed
   90-second SMB stabilization hold and reducing post-preflight server start
   from roughly 146 seconds toward the product target of about 10 seconds.
6. Pass 13: clean current-tip qualification.
7. Pass 14: freeze and qualify the release candidate.
8. Pass 15: uninterrupted 24-hour S39 soak.
9. Pass 16: post-soak S40-S44 audit, fresh-clone/release checks, Section 19.1,
   claims reconciliation, final cleanup, and freeze.

Physical hardware, Secure Boot, broad distro/driver coverage, Developer ID and
notarized public distribution, the complete UI/accessibility matrix, and final
soak/freeze remain independent claims. None is implied by Q1 or Q2.

## Subsequent Pass 10 checkpoint — 2026-09-02

The fresh installed Build 116 replacement route passed the Windows
protected-SMB unattended transaction and completed to first logon with normal
QEMU/TPM/SMB cleanup. This is the finished fresh Pass 10 Q2/SMB confirmation;
the exact source, package, installed pair and evidence are recorded in
[`PASS10_RESULT_2026-09-02.md`](validation/PASS10_RESULT_2026-09-02.md).

Build 95 remains the immutable historical attended/unattended Q2 authority.
Build 116 adds the fresh installed replacement confirmation; it does not alter
the old evidence. The subsequently completed installed lifecycle matrix is
recorded in
[`PASS10_S35_FINAL_2026-09-04.md`](validation/PASS10_S35_FINAL_2026-09-04.md),
which closes Pass 10/S35 and hands the same installed candidate to Pass 11.

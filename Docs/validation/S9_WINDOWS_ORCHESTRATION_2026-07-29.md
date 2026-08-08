# S9 Windows and WinPE orchestration — 2026-07-29

## Result

S9 is `IMPLEMENTED_LOCAL`.

The local software path is complete for one exact Windows image digest. PXE
Studio now imports and persists exact media metadata, stages the qualified
BCD/SDI/boot WIM set without modifying the ISO, renders deterministic wimboot
destinations, prepares bounded Windows install sessions, owns an opaque
guest-readable/read-only SMB share, launches interactive Setup from WinPE, seals
the runtime scripts into an immutable boot generation, and removes the share
before detaching the ISO mount.

This is not `VM_VERIFIED` or `PHYSICAL_VERIFIED`. No Windows Setup client has yet
read the share over the LAN, and no installation has completed. The native app
therefore continues to demote Windows to Action Required and
`supportsWindowsSMB` remains false until Q2 evidence exists.

## Exact retained media qualification

The test used Terry's retained read-only source outside Git:

```text
/Users/terry/Documents/ISOS/en-us_windows_11_iot_enterprise_ltsc_2024_x64_dvd_f6b14814.iso
bytes: 5,144,817,664
SHA-256: 4f59662a96fc1da48c1b415d6c369d08af55ddd64e8f1c84e0166d9e50405d7a
qualification: windows11-ltsc2024-en-us-amd64-26100.1742-f6b14814
```

Read-only WIM inspection recorded:

```text
architecture: amd64
language: en-US
build: 26100.1742
boot.wim setup index: 2
install.wim editions:
  Windows 11 Enterprise LTSC 2024
  Windows 11 IoT Enterprise LTSC 2024
  Windows 11 IoT Enterprise Subscription LTSC 2024
```

The qualification also pins these mounted-media sizes:

| Path | Bytes |
|---|---:|
| `boot/bcd` | 16,384 |
| `boot/boot.sdi` | 3,170,304 |
| `sources/boot.wim` | 539,092,340 |
| `sources/install.wim` | 4,332,322,774 |
| `setup.exe` | 99,896 |

The original S9 run used hdiutil automount flags. That historical mechanism is
superseded on macOS 27 by the retained 2026-08-09 validation in
[`MACOS_27_HYBRID_ISO_MOUNTING_2026-08-09.md`](MACOS_27_HYBRID_ISO_MOUNTING_2026-08-09.md):
the managed ISO is attached read-only with automount disabled, its exact virtual
whole-device association is proven, and the advertised UDF filesystem is mounted
explicitly beneath an owner-only staging root. This matters for the retained
disc because `mount_cd9660` succeeds but exposes only `README.TXT`; the explicit
UDF view exposes every pinned Windows path. The current importer validated the
exact layout, extracted and hashed 542,279,028 bytes of boot assets, detached the
mount, and reopened the catalog record as Ready. A Windows session now repeats
the pinned path/size validation on its fresh mount before creating SMB.

The digest is an exact qualification identifier, not a publisher-provenance
claim. A Microsoft-signed/public checksum record was not established during S9.

## Implemented workflow

- Bundled core recipe pack 1.1 contains the exact LTSC recipe and fixture while
  preserving immutable core pack 1.0 as its declared predecessor.
- Automatic bundled-pack upgrades demote old bindings first, then re-hash the
  complete ISO and extracted assets before rebinding still-compatible images.
- Only the pinned ISO digest/size/metadata tuple can enter the Windows readiness
  path; generic filenames and lookalike layouts remain unqualified.
- Each Windows session mounts the exact managed ISO read-only beneath the managed
  session root and creates one ledger-owned opaque read-only SMB share.
- Importing the exact qualification while the server is already running prepares
  one additional idempotent session, refreshes the publisher context, and lets
  the pending import publication complete without requiring a service restart.
- Sessions default to 12 hours, are capped at 24 hours and 16 concurrent
  sessions, and have expiry plus crash/orphan cleanup.
- `install.bat` runs `wpeinit`, retries a guest mapping to the numeric server
  address, launches `Z:\setup.exe`, and emits bounded actionable failure text.
- `winpeshl.ini`, the batch file, wimboot, BCD, SDI, and boot WIM are copied into
  the same immutable HTTP generation before its Active pointer switches.
- Stop, Quit, startup recovery, startup failure, coordinator shutdown, and
  session expiry remove the SMB share before detaching its mount. A failed
  expiry cleanup remains owned and retries instead of silently abandoning the
  capability.

The original ISO is never patched. Generated scripts contain no password and no
host mount path.

## Trusted-home-LAN SMB decision

For Terry's personal home-LAN scope, S9 deliberately uses macOS guest-readable
SMB instead of creating temporary local accounts or delivering reusable
credentials into WinPE. The share is read-only, opaque, session-bounded, and
removed on terminal cleanup.

This accepts a clear limitation: any client already on the selected LAN can read
an active Windows installation source if it discovers the share. The opaque name
reduces accidental discovery but is not authentication. Windows sessions must
not be enabled on an untrusted or shared network. Authenticated remote
administration and stronger per-client source authorization remain separate X0
work.

## Tests and build evidence

The complete package run passed:

| Test target | Passed |
|---|---:|
| `PXEStudioIntegrationTests` | 18 |
| `PXEStudioAppTests` | 126 |
| `PXEServiceKitTests` | 347 |
| `PXECoreTests` | 73 |
| **Total** | **564** |

The environment-gated retained-media test was then run separately with
`PXE_STUDIO_WINDOWS_ISO` pointing to the exact qualified ISO and passed in 16.4
seconds. That run copied and hashed the real media, validated and extracted its
qualified UDF layout, reopened persisted catalog state, and proved detach and
ledger cleanup.

Focused Windows coverage includes exact qualification rejection, a retained
real-media UDF import and detach, rejection of an incomplete mounted view before
SMB creation, normalized metadata restart, deterministic wimboot destinations,
generation-contained session assets, absence of credentials/mount paths, expiry
ownership, and share-before-unmount cleanup. Recipe-pack, migration, rollback,
readiness, publication, identity, and production-composition tests also passed
in the complete run.

The generated unsigned Debug app then built successfully for arm64 with Xcode 27
beta 3:

```text
.build/xcode-s9-check/Build/Products/Debug/PXE Studio.app
```

The app, daemon, and HTTP child are Mach-O arm64. The in-build production fixture
guard passed against the exact application executable.

## Official implementation references

- [iPXE WinPE boot procedure](https://ipxe.org/howto/winpe)
- [wimboot architecture](https://ipxe.org/appnote/wimboot_architecture)
- [Windows Setup command-line options](https://learn.microsoft.com/windows-hardware/manufacture/desktop/windows-setup-command-line-options)
- [WinPE startup scripts](https://learn.microsoft.com/windows-hardware/manufacture/desktop/wpeinit-and-startnetcmd-using-winpe-startup-scripts)
- [winpeshl.ini reference](https://learn.microsoft.com/windows-hardware/manufacture/desktop/winpeshlini-reference-launching-an-app-when-winpe-starts)
- [Windows Setup automation overview](https://learn.microsoft.com/windows-hardware/customize/desktop/automate-windows-setup)
- [Add and remove drivers from an offline image](https://learn.microsoft.com/windows-hardware/manufacture/desktop/dism-driver-servicing-command-line-options-s14)

## Unmet acceptance criteria

- No live root-helper `/usr/sbin/sharing` session has served this ISO to a client.
- No SeaBIOS or OVMF VM has reached Setup through the PXE Studio network path.
- No physical client or NIC family has reached Setup.
- No complete clean installation, restart, expiry-under-load, or multi-client run
  has been retained.
- Optional unattend XML and driver bundles are intentionally deferred to X0,
  after the interactive path is proven, with preview/redaction rules.
- The Mac desktop remained locked, so the pending S8 native screenshot and any
  S9 live-app inspection could not be captured in this run.

## Next executable gate

Run Q0/Q2 with the exact digest above: start the production helper on the
controlled wired LAN, retain the generated Windows session, boot separate
SeaBIOS and OVMF x86-64 clients through PXE Studio, prove that WinPE maps the
read-only share and reaches Setup, then confirm Stop/expiry removes the share and
mount. Keep the app-level Windows capability disabled unless that evidence is
retained and reviewed.

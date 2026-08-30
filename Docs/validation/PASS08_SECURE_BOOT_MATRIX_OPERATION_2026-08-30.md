# Pass 08 Secure Boot complete-matrix operation — 2026-08-30

**Disposition before execution:** reviewed, isolated S30 OVMF qualification
operation. This record precedes every matrix VM and every task-local HTTP
listener. The earlier predicate VM is separate and already stopped.

**Selected source before Pass 08 mutation:**
`30c8eb7421c3d47d499bd18b1b2044b285e9a59e`.

**Installed baseline (not live Secure Boot authority):** Build 97, package
SHA-256
`c5639bffbc3852285bfbeb268286732db4e02d218785b5c1ca974a1cb4ae33c5`.

**Historical live authority (not replayed):** Build 95 Q1/Q2 records named in
`../PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md`. No result below upgrades or
replaces those records and no Windows lane is in scope.

## 1. Predicate and mandatory stop condition

The isolated predicate at
`/Users/terry/Documents/PXE-Evidence/2026-08-30/pass08-secureboot-predicate-20260830T003840Z/`
booted official iPXE 2.0.0 under the exact Microsoft-enrolled Noble OVMF
template. The framebuffer showed iPXE after the CA-2011 leaf and trust-anchor
validity dates. Certificate expiry therefore is not a revocation decision for
this firmware state, and the old `EXTERNAL_BLOCKED` inference is no longer
current for this exact OVMF variant.

That predicate is necessary but insufficient. Qualification stops fail-closed
unless all required positive controls, negatives, and the exact Ubuntu payload
entrypoint agree. One failed negative, a masked revocation, an unverified
firmware variable, or a child-payload failure prevents activation. It is not
permitted to relabel a partial matrix as Q2-SB.

## 2. Immutable inputs

- iPXE release `v2.0.0`; the official release API exposes no later release on
  2026-08-30.
- Official signed ISO, 4,194,304 bytes, SHA-256
  `23d56089da9879ce8cc7d1ace1b7e917a23d13b1ae352f72e5136f7b7c7c234d`.
- Official signed USB URL
  `https://github.com/ipxe/ipxe/releases/download/v2.0.0/ipxe-x86_64-sb.usb`,
  release-reported size 3,096,576 bytes. Its measured SHA-256 is frozen in the
  new evidence root before a working copy is edited.
- Official unsigned USB URL
  `https://github.com/ipxe/ipxe/releases/download/v2.0.0/ipxe.usb`,
  release-reported size 8,773,632 bytes. Its measured SHA-256 is frozen before
  use.
- Exact signed first stage `BOOTX64.EFI`, file SHA-256
  `83ad71c7d4f2cf328b75b653d09bf3bea5f29bee2e67ca058f37d83c07133885`,
  Authenticode SHA-256
  `bff12745e039fb28e7dff8b4888a6d48aa7b635fc031b5af3dc6b2c242805894`.
- Exact signed full iPXE child `IPXE.EFI`, file SHA-256
  `6558e37887516b246d6a97122e8d18bedfe4197b7ba7f67bf1bf102a16678d33`.
- QEMU 11.1.1 executable SHA-256
  `25afcb2986e4a0f2c567de17273f55de3c99792b78a07c99e923bb62024c088f`.
- Ubuntu Noble OVMF Secure Boot code SHA-256
  `08b23c98054a6312306a0e6a3b6fab9cf6f3b0a6300f8ee0254aa5c7514e0aee`.
- Microsoft-enrolled OVMF vars template SHA-256
  `2ef1f9c515fcd9aea8c1d92f71e0c6c2c86b0a28ef615ab42c99a70e74f61d89`.
- Empty vars template SHA-256
  `5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e`.
- Snakeoil-enrolled vars template SHA-256
  `2e46ff606f296e21821080c4d50b17797af04cabd55c3afb7aa2917ef032a4de`.
- The retained snakeoil certificate and private key are test fixtures only.
  Their hashes may be recorded, but the private key is never copied into the
  new evidence root or treated as product signing material.
- Exact Ubuntu 24.04.4 desktop ISO, 6,655,619,072 bytes, SHA-256
  `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e`.
- Ubuntu distribution shim `EFI/boot/bootx64.efi`, SHA-256
  `6fe6e1bcbe6cf6baec8e056d40361ca1aa715cc04ddcc2855351de060b84350b`,
  with its embedded generic and Ubuntu-product SBAT identities retained for
  exact revocation testing. The mandatory product-specific negative uses
  `shim.ubuntu,2`; the separate generic diagnostic uses `shim,5`.
- Ubuntu kernel `casper/vmlinuz`, SHA-256
  `d3f1cc6693d93fcf6663cd1e04d31031f41e8abd0c14b0ca953ef524a62e4489`.
- Ubuntu initrd `casper/initrd`, SHA-256
  `b5dd55a35ccb0e43f597531f8c5fc27bf10169bbf675c4ac902980667f493f50`;
  it is not Authenticode signed and remains bound by exact server-side media
  integrity rather than a false signature claim.

The firmware fixtures remain read-only. Every VM receives its own copied vars
file. Every mutable USB image is a task-local copy; signed EFI payloads are
measured again after editing `autoexec.ipxe`.

## 3. Tool and trust-state construction

`virt-firmware` 26.8.1 is installed only in a venv inside the fresh evidence
root. The accepted PyPI wheel is
`virt_firmware-26.8.1-py3-none-any.whl`, SHA-256
`b3747ade95d42ccce7df6260cf368212b99fd773749a6b44317c519f943fae83`.
The resolver report and every installed wheel hash are retained. No global
Python environment is changed.

Offline variable-store inspection records `PK`, `KEK`, `db`, `dbx`,
`SecureBoot`, `SetupMode`, and `SbatLevel` as applicable. Mutation uses copies
only:

- Microsoft template unchanged for the positive and expiry-policy control;
- snakeoil template for a locally test-signed positive and Microsoft-signer-
  absent negative;
- a Microsoft copy with the first-stage Authenticode digest added to `dbx`;
- an enrolled copy with `db` deleted while `PK` remains enrolled;
- a Microsoft copy with an exact product-specific `SbatLevel` containing
  `shim.ubuntu,2`;
- a separate Microsoft copy containing generic `shim,5` for the native-shim
  diagnostic control.

A retained Swift fixture utility flips one byte in a measured executable
section of a copied first-stage PE while leaving its certificate table bytes
unchanged. Before/after hashes, offset, section, and `osslsigncode verify`
results distinguish tamper from merely removing a signature.

## 4. Required matrix

| ID | Trust/media variant | Required terminal result |
| --- | --- | --- |
| SB-POS-MS | Microsoft vars + untouched signed iPXE | iPXE marker; `efi/SecureBoot=01`; `efi/SetupMode=00` |
| SB-NEG-UNSIGNED | same Microsoft vars + official unsigned iPXE | firmware rejects before the marker |
| SB-NEG-TAMPER | same Microsoft vars + signed first stage with one measured executable byte changed | firmware rejects before the marker; embedded certificate remains present but digest verification fails |
| SB-POS-SNAKE | snakeoil vars + unsigned iPXE signed by the matching retained test key | iPXE marker plus `SecureBoot=01`, `SetupMode=00`; control only, never product authority |
| SB-NEG-WRONGKEY | same snakeoil vars + untouched Microsoft-signed iPXE | firmware rejects before the marker |
| SB-NEG-DB-ABSENT | enrolled/SetupMode-off vars with `db` absent + signed iPXE | firmware rejects before the marker; offline vars dump proves the exact state |
| SB-NEG-DBX | Microsoft vars + exact first-stage digest in `dbx` + signed iPXE | firmware rejects before the marker |
| SB-POS-EXPIRED | unchanged Microsoft vars + exact CA-2011 chain after recorded not-after | positive exactly as firmware implements it; expiry is recorded but not invented as revocation |
| SB-NEG-SBAT-PRODUCT | Microsoft vars + product-specific `SbatLevel` containing `shim.ubuntu,2` + the product’s exact default `shim` invocation | must fail before the Ubuntu kernel/live entrypoint; reaching it proves a masked-revocation defect and fails the qualification |
| SB-NEG-SBAT-NATIVE | Microsoft vars + generic `SbatLevel` containing `shim,5` + `shim --allow-sbat` diagnostic | shim rejects; this isolates native SBAT behavior but cannot compensate for a product-default failure |
| SB-POS-UBUNTU-NATIVE | non-revoking Microsoft vars + `shim --allow-sbat` + exact Ubuntu payloads | required if unmasked SBAT is selected for product use; must reach the intended live/installer entrypoint |
| SB-POS-UBUNTU-PRODUCT | non-revoking Microsoft vars + exact renderer order (`kernel`, `initrd`, `shim`, `boot`) | reaches the intended Ubuntu live/installer entrypoint with exact hashes and secure variables retained |

The iPXE 2.0.0 source is part of the adjudication. Its default shim path wraps
`GetVariable()` and normally replaces `SbatLevel` data with an empty value.
The exact Ubuntu kernel contains no observed SBAT row. Therefore:

1. if the product-default SBAT case reaches the payload, the current renderer
   is not revocation-correct and cannot be qualified;
2. if `--allow-sbat` enforces revocation but its matching positive cannot boot
   the exact Ubuntu payload, changing one flag does not create a supportable
   chain;
3. only a product invocation that both honors revocation and completes the
   positive exact OS path may become `qualified`.

## 5. VM containment and evidence

Every case uses Q35, SMM, x86-64 TCG, read-only secure pflash code, one
disposable vars copy, no TPM, no writable guest disk, no credentials, and a
read-only task-local USB image. Short trust cases use `-nic none`. Each case is
bounded, records the exact argv, input and output hashes, OVMF debug output,
serial output, a QEMU network dump when applicable, and framebuffer captures.
QEMU exits through its monitor; a timeout is a case failure, not permission to
leave it running.

The full Ubuntu cases are the only networked VMs. They do not start PXEase,
dnsmasq, TFTP, SMB, ProxyDHCP, or any LAN listener. Two task-local HTTP servers
bind only to `127.0.0.1` after port preflight:

- TCP 18080 serves the read-only mounted/extracted exact Ubuntu assets;
- TCP 18081 serves only the directory containing the exact ISO used by the
  `url=` casper argument.

QEMU user networking uses `restrict=on` and explicit `guestfwd` rules to those
two loopback endpoints. The guest has no unrestricted outbound path and no
host forwarding. The autoexec script uses the guestfwd address, DHCP, the
product renderer’s exact kernel/initrd/shim/boot order, and the already-proven
casper `url=` shape. The terminal target is the Ubuntu live/installer
entrypoint. The full Ubuntu VM uses the established 20 GiB memory identity so
casper's RAM-backed ISO has its historical capacity; no guest disk is present
and no installation or persistent guest mutation can occur. The full case is
bounded to 15 minutes.

### Bounded positive-entrypoint retry

The first exact 20 GiB product-positive run reached the Ubuntu live system's
multi-user target, serial login prompt, and the
`ubuntu-desktop-bootstrap.subiquity-server` service under Secure Boot, but the
15-minute watchdog fired while `casper-md5check.service` was still delaying the
graphical frontend. It is retained as an endpoint-near timeout and is not
silently promoted to a clean positive.

One reviewed retry may add `fsck.mode=skip` to the exact candidate profile's
kernel arguments. This creates a distinct, hash-bound route identity; it does
not alter the signed iPXE, shim, kernel, initrd, ISO, firmware, 20 GiB memory,
product renderer order, restricted guest forwarding, or cleanup boundary. The
retry must still show `SecureBoot=01`/`SetupMode=00`, kernel lockdown, exact
asset/ISO transfer, and the intended graphical live/installer entrypoint within
15 minutes. Only the route containing this exact argument set may rely on that
result.

This is S30 virtual-firmware evidence only. It is not a physical-client,
physical Secure Boot, LAN data-plane, or release-package claim.

## 6. Acceptance and cleanup

Activation remains unchanged until the matrix is sealed. A PASS requires every
mandatory row, exact trust-state dumps, the full payload entrypoint, and clean
teardown. Otherwise the current chain is recorded as not supportable and no
Q2-SB campaign or publication admission is created. The ordinary UEFI and
historical non-SB Q1/Q2 authorities remain unchanged.

Cleanup is exact:

1. quit every QEMU process through its case monitor;
2. stop both task-local loopback HTTP PIDs and verify ports 18080/18081 are no
   longer listening;
3. unmount/detach every task-created USB/ISO device;
4. verify no QEMU, test HTTP, PXEase server, dnsmasq, SMB, or new port 445
   listener remains;
5. retain immutable inputs, working vars, scripts, argv, logs, packet captures,
   screenshots, tool reports, and a SHA-256 manifest beneath the fresh evidence
   root;
6. do not modify or delete the predicate, Q1, Q2, Build 95, Build 97, OVMF
   fixture, source ISO, installed application, or helper state.

## 7. Execution result and adjudication

**Final S30 disposition:** `OPEN / FAIL-CLOSED UNSUPPORTED FOR PRODUCTION`.
The trust predicate and required rejection controls are strong, but neither
positive Ubuntu endpoint route completed the required graphical
live/installer entrypoint. No Secure Boot qualification record, campaign, or
production publication admission was created.

The retained execution root is:

`/Users/terry/Documents/PXE-Evidence/2026-08-30/pass08-secureboot-matrix-20260830T005336Z/`

| Row | Observed result | Adjudication |
| --- | --- | --- |
| Predicate / SB-POS-EXPIRED | Official signed iPXE reached its marker under the unchanged Microsoft-enrolled Noble OVMF state after the leaf validity date. | `PASS` as an expiry-policy control only; expiry was not treated as revocation. |
| SB-POS-MS | Signed iPXE marker reached with `SecureBoot=01`, `SetupMode=00`. | `PASS`. |
| SB-NEG-UNSIGNED | Official unsigned iPXE was rejected before its marker. | `PASS` negative. |
| SB-NEG-TAMPER | One-byte executable-section tamper was rejected before its marker while the copied certificate table remained present. | `PASS` negative. |
| SB-POS-SNAKE | Locally test-signed iPXE reached its marker under the matching isolated snakeoil trust state. | `PASS` diagnostic control; never product authority. |
| SB-NEG-WRONGKEY | Microsoft-signed iPXE was rejected by the snakeoil-only trust state. | `PASS` negative. |
| SB-NEG-DB-ABSENT | Enrolled, SetupMode-off state without `db` rejected before the marker. | `PASS` negative. |
| SB-NEG-DBX | Exact first-stage digest revocation rejected before the marker. | `PASS` negative. |
| SB-CTRL-UNSIGNED-SETUP | The unsigned image reached its marker only with Secure Boot off and Setup Mode on. | `PASS` non-authoritative control. |
| SB-NEG-SBAT-NATIVE | Generic `shim,5` plus `shim --allow-sbat` rejected; the bounded retry agreed. | `PASS` negative. |
| SB-NEG-SBAT-PRODUCT | Product-specific `shim.ubuntu,2` plus the exact product-default shim invocation rejected before the kernel. | `PASS` negative. The product-specific row supersedes the earlier generic-variable draft. |
| SB-POS-UBUNTU-NATIVE | Non-revoking native `shim --allow-sbat` did not boot the exact Ubuntu kernel route. | `FAIL`; this invocation cannot be selected for production. |
| SB-POS-UBUNTU-PRODUCT, exact 20 GiB | Reached `SecureBoot=01`, `SetupMode=00`, kernel lockdown, the exact ISO, multi-user target, Ubuntu login, graphical target scheduling, and the Ubuntu desktop bootstrap/subiquity server; the checksum delay consumed the 15-minute bound. | `TIMEOUT / OPEN`; endpoint-near evidence is not the required graphical entrypoint. |
| SB-POS-UBUNTU-PRODUCT-20G-SKIPCHECK | The separately bound `fsck.mode=skip` route again proved secure variables, lockdown, exact media, graphical target scheduling, completed `casper-md5check`, subiquity server start, and Ubuntu login. The framebuffer became black and no graphical installer frame appeared before the 15-minute watchdog. | `TIMEOUT / OPEN`; the argument change does not manufacture a positive. |

The transient 16 GiB experiment is retained as investigation history only. It
was stopped when the established VM identity was corrected and is not
qualification evidence. Every full Ubuntu VM identity for this project is
**20 GiB (20,480 MiB)**.

Key immutable/result hashes include:

- signed iPXE USB input:
  `1bba4318a1818ef148a80b32c7cfe3199d4f7cd93b600d74f1d8f64cea64eb46`;
- unsigned iPXE USB input:
  `deaa45f496bbdafd6c9ce7c0c4e8382f07bbcd18a7a11c6f2e718d089f4d2b17`;
- skip-check route script:
  `168e8c41f43b3411ce949f2cbecf6e18d79300ec919775d4711cfded83fc7cd7`;
- skip-check serial log:
  `85cd22587b62d1bc29e885bdbf009c3f7c93855c76ac0cb4052ecc0abe17cb3b`;
- skip-check packet capture (21,071,510,347 bytes):
  `78ae8608bd2503d421e9fc250cc0a4e190549000d6c040039325f633e58f5b4a`;
- final framebuffer PNGs:
  `4d79afdf9b0776becd8af546acb893073946c4b8d58944aa9d02be77e345f61e`
  and
  `7d6b8438acb3d2e071df5231fa3bdc03b5a23eb9beb4e0f4c3cfce98d0f45410`.

The matrix exited with no remaining QEMU process, no task-local HTTP listener,
and no PXEase/dnsmasq/SMB listener introduced by this operation. Ordinary
non-Secure-Boot UEFI and the historical Build 95 Q1/Q2 authorities are
unchanged. The representative physical laptop and physical Secure Boot route
are deferred to the frozen-candidate pre-soak qualification in Pass 14, per
the 2026-08-30 route amendment.

# S10 Secure Boot chain — 2026-07-29

## Result

S10's repository work is complete and the activation gate is
`EXTERNAL_BLOCKED`.

PXE Studio now binds its exact iPXE 2.0.0 Secure Boot bootstrap bytes to release
and Authenticode provenance, refuses a manifest-only promotion to qualified,
and keeps the mode Action Required. It also records the exact Ubuntu 24.04.4
shim, kernel, and initrd bytes needed by the complete Linux payload path and can
render iPXE's `shim` transition in the required kernel → initrd → distribution
shim → boot order.

This is not `VM_VERIFIED` or `PHYSICAL_VERIFIED`. The current official iPXE
first stage chains through Microsoft Corporation UEFI CA 2011. An isolated
OVMF engineering run with `SecureBoot=01` rejected the official iPXE 2.0.0
Secure Boot ISO before iPXE appeared. Activation therefore remains disabled
until a firmware-compatible first stage and an exact end-to-end Q2 run are
retained.

## Exact bootstrap provenance

The bundled release archive is:

```text
release: iPXE 2.0.0
URL: https://github.com/ipxe/ipxe/releases/download/v2.0.0/ipxeboot.tar.gz
SHA-256: 01a526d4cc791fc30362259c609d6c506cc64a7bdff51b9a5eb788354e17eee1
qualification: ipxe-2.0.0-x86_64-sb-ca2011
activation: actionRequired
```

| Role | Staged name | File SHA-256 | Authenticode digest SHA-256 | Embedded signer / issuer |
|---|---|---|---|---|
| First stage | `shimx64.efi` | `83ad71c7d4f2cf328b75b653d09bf3bea5f29bee2e67ca058f37d83c07133885` | `bff12745e039fb28e7dff8b4888a6d48aa7b635fc031b5af3dc6b2c242805894` | Microsoft Windows UEFI Driver Publisher / Microsoft Corporation UEFI CA 2011 |
| SNP second stage | `ipxe.efi` | `b1e67c3e4a1e8708ddfd0079ad4505e3a02245acb55ee9a95437ab3c507be82a` | `fd4537cd2b5bcec57f3b09489d73b0ce790b31ce08682e1367a6bc79b7359ded` | iPXE Secure Boot Automatic Code Signing G1A / iPXE Secure Boot Intermediate G1A |
| Windows loader | `wimboot` | `5f067ccdc4d084d5bf77b6c853bd0f8402dfc2b4cd1b103d358993ae97fae8e3` | `d2af9436c5160c4284e626fe357bf95edc567d4222f510aca9c3be1aedaeae76` | Microsoft Windows UEFI Driver Publisher / Microsoft Corporation UEFI CA 2011 |

The first-stage signer expires at `2026-05-15T18:47:47Z`; its CA 2011 trust
anchor expires at `2026-06-27T21:32:45Z`. The second-stage signer expires at
`2027-01-01T15:39:26Z`. Recomputed Authenticode digests matched the embedded
digests. This audit does not claim local CA-store validation of either UEFI
signing hierarchy; firmware acceptance is a separate Q2 fact.

The upstream shim expects a sibling named `ipxe.efi`. PXE Studio deliberately
stages the signed SNP image under that fallback name and never substitutes the
unsigned build. The signed full iPXE image remains available separately as
`ipxe-signed.efi`.

## Exact Ubuntu payload evidence

The local qualification catalog pins Terry's retained, Canonical-checksum-
verified ISO:

```text
/Users/terry/Documents/ISOS/ubuntu-24.04.4-desktop-amd64.iso
bytes: 6,655,619,072
SHA-256: 3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e
qualification: ubuntu-24.04.4-desktop-amd64-secureboot
activation: actionRequired
```

| Role | ISO path | Bytes | File SHA-256 | Trust fact |
|---|---|---:|---|---|
| Distribution shim | `EFI/boot/bootx64.efi` | 966,664 | `6fe6e1bcbe6cf6baec8e056d40361ca1aa715cc04ddcc2855351de060b84350b` | Authenticode digest `724de6844dd0fe618ba5776c7bca0728be38a6544e24e44ef259b987b7abce80`; Microsoft UEFI publisher / CA 2011 |
| Kernel | `casper/vmlinuz` | 16,738,376 | `d3f1cc6693d93fcf6663cd1e04d31031f41e8abd0c14b0ca953ef524a62e4489` | Authenticode digest `2a14017f5ada57f66aa62b7343522e92bbfa578e9e68c83e75621e7e28e97cca`; Canonical Secure Boot Signing (2022 v1) / Canonical Master CA |
| initrd | `casper/initrd` | 85,387,847 | `b5dd55a35ccb0e43f597531f8c5fc27bf10169bbf675c4ac902980667f493f50` | Not Authenticode signed; bound only by PXE Studio's server-side ISO and extracted-asset hashes |

The unsigned-initrd fact is represented explicitly and cannot be converted into
a signed claim by manifest data. HTTP/TFTP transport and the initrd integrity
boundary assume Terry's selected trusted home LAN.

## Firmware engineering evidence

Reproducible evidence is retained outside Git at:

```text
/Users/terry/Documents/PXE-Evidence/2026-07-29/S10-engineering-ipxe-2.0.0
```

The input was the official `ipxe-x86_64-sb.iso`, 4,194,304 bytes, SHA-256
`23d56089da9879ce8cc7d1ace1b7e917a23d13b1ae352f72e5136f7b7c7c234d`,
running on QEMU 11.0.3 with q35, SMM, TCG, and `-nic none`.
The evidence-bundle README has SHA-256
`596cdb3ceb450b43578336a9b96fd3c9cd94651bc4b54f8ed8b90883e889f0e8`.

- A setup-mode firmware template reached iPXE. This proves that the ISO is
  bootable, not that Secure Boot accepted it.
- UTM's enrolled Secure Boot variables produced a UEFI-shell fallback.
- A retained UEFI-shell capture shows `SecureBoot=01` for the failed run.

That result is consistent with a firmware trust database that rejects the
CA-2011-signed first stage, but it does not isolate the exact firmware
verification code path. It is deliberately labelled
`ENGINEERING_NEGATIVE_EVIDENCE`, not Q2 acceptance.

## Fail-closed implementation

- Manifest schema 2 records exact release, first-stage, second-stage, wimboot,
  signer, issuer, signing-time, expiry, staged-name, and limitation fields.
- The service compares that provenance to a compiled audited value and binds its
  file hashes back to the artifact entries; changing only `activationState` to
  `qualified` is rejected.
- Secure Boot readiness remains false in the daemon and the app explains the
  current CA-2011/Q2 boundary.
- The renderer has a distinct signed-Linux payload case and validates at least
  one initrd before emitting the distribution-shim transition.
- Kernel arguments must be single printable-ASCII iPXE tokens at recipe-pack,
  persisted-profile, and renderer boundaries. Whitespace, comment tokens, and
  the exact `;`, `&&`, and `||` control operators are rejected before scripts
  are published.

## Tests and build evidence

The complete package gate ran with the retained 5.14 GB LTSC ISO and passed:

| Test target | Passed |
|---|---:|
| `PXEStudioIntegrationTests` | 2 |
| `PXEStudioAppTests` | 25 |
| `PXEServiceKitTests` | 210 |
| `PXECoreTests` | 45 |
| **Total** | **282** |

The focused renderer regression exercises both ordinary Linux and signed-Linux
payload cases and rejects whitespace-separated command injection, the exact
iPXE control tokens, comment tokens, tab separation, and non-ASCII input.

XcodeGen regenerated the project, after which the unsigned Debug application,
daemon, and HTTP child built successfully for arm64 with Xcode 27 beta 3. The
production fixture guard passed against the built application executable.

## Remaining external gate

Q2-SB still requires all of the following on one exact declared configuration:

1. firmware with a trust database compatible with the first-stage signing path;
2. `SecureBoot=01` retained from that same run;
3. the exact signed iPXE chain and exact Ubuntu qualification above;
4. ProxyDHCP, TFTP, and HTTP through PXE Studio on the controlled LAN;
5. the intended Ubuntu installer/live entrypoint;
6. PCAP, runtime state, screenshot, cleanup, and build/revision evidence.

If upstream publishes a Microsoft UEFI CA 2023-compatible first stage, it must
receive a new immutable qualification ID and complete provenance audit; it must
not silently replace this record.

## Primary references

- [iPXE 2.0.0 release](https://github.com/ipxe/ipxe/releases/tag/v2.0.0)
- [iPXE Secure Boot documentation](https://ipxe.org/secboot)
- [iPXE shim fallback-name compatibility discussion](https://github.com/ipxe/ipxe/issues/1684)
- [Microsoft Secure Boot key-management and CA transition guidance](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-secure-boot-key-creation-and-management-guidance?view=windows-11)

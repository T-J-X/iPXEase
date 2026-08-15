# Pass 06 — Windows Zero-Touch PXE Install

**Model:** DeepSeek V4 Pro  
**Reasoning:** Max  
**Approval:** Default

```text
PXEase R0 — PASS 06: TRUE WINDOWS PXE UNATTENDED INSTALL

Follow the V4 starter prompt and the evidence-manifest contract.

Prerequisite:
The real UEFI PXE → wimboot → WinPE → qualified network Setup-source path is
already proved.

Objective:
Qualify the Windows unattended UEFI path on a blank disposable QEMU disk.

Canonical acceptance path:

blank disposable virtual disk
→ UEFI PXE
→ PXEase
→ iPXE/wimboot
→ qualified WinPE
→ authenticated session-scoped network source
→ reviewed answer profile/unattend.xml
→ Windows Setup
→ exact required signed drivers
→ target disk installation
→ reboot
→ local disk
→ successful first-boot terminal marker
→ session credential/share/cache teardown.

STRICT:
No locally attached Windows ISO/CDROM in the canonical test.

Answer profiles:
- only reviewed settings;
- no unsupported compatibility bypasses;
- no silent security reductions;
- no plaintext reusable credentials in Git;
- avoid credentials in command lines;
- no secrets in logs/evidence/PCAP.

Drivers:
- exact hardware IDs;
- exact architecture and supported OS/build;
- dependency closure;
- catalog/signature/revocation/trust result;
- derived WIM provenance;
- original WIM/ISO/source unchanged.

Do not claim Q2 completion merely because Setup launches.

Retain:
- QEMU command;
- PXE/wimboot evidence;
- WinPE network evidence;
- non-secret answer-profile identity;
- derived WIM provenance;
- Setup result;
- first-boot proof;
- revocation/share/cache cleanup proof.
```

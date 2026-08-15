# Pass 04 — Linux Zero-Touch PXE Install

**Model:** DeepSeek V4 Pro  
**Reasoning:** Max  
**Approval:** Default

```text
PXEase R0 — PASS 04: TRUE ZERO-TOUCH LINUX PXE INSTALL

Follow the V4 starter prompt and the evidence-manifest contract.

Objective:
Qualify the required Ubuntu/Linux unattended paths on disposable QEMU disks
through the real PXEase network path.

This is NOT:
- booting an attached ISO;
- attaching a QEMU CDROM;
- manually completing the installer.

Before implementing:
inspect how much unattended/autoinstall/NoCloud/profile generation already
exists and reuse the current architecture rather than creating a parallel
system.

Required canonical path:

blank disposable guest disk
→ BIOS or UEFI firmware as the current row requires
→ PXE
→ PXEase ProxyDHCP/TFTP/iPXE
→ network kernel/initrd
→ installer media/source over the PXEase-managed network path
→ PXEase-generated reviewed unattended configuration
→ automatic disk partition/install
→ bootloader installation
→ automatic reboot
→ local-disk boot
→ successful first-boot terminal marker
→ deterministic cleanup.

Qualify BIOS and UEFI separately where both are MUST.

Security/safety:
- original ISO/source remains reference-in-place and byte-unchanged;
- generated answer/seed data lives only in PXEase-managed disposable storage;
- no secrets in Git/logs/PCAP/evidence;
- target disk must be provably disposable;
- never infer install completion from merely reaching Subiquity/initrd.

On failure classify the first failing boundary:
- PXE publication;
- kernel/initrd;
- installer networking;
- installation media URL;
- NoCloud/autoinstall discovery;
- answer schema/validation;
- storage selection;
- package installation;
- bootloader installation;
- reboot;
- first local boot.

Fix the smallest root cause and rerun in a fresh evidence root.

Do not advance to Windows Q2 until the current Linux unattended dependency
order is truthfully closed or the authority permits a bounded continuation.
```

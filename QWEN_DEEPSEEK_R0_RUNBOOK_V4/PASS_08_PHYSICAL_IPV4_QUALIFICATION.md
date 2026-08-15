# Pass 08 — S31/S32 Representative Physical IPv4 Qualification

**Model:** DeepSeek V4 Pro  
**Reasoning:** Max  
**Approval:** Default  
**Human interaction:** required

```text
PXEase R0 — PASS 08: REPRESENTATIVE PHYSICAL IPV4 QUALIFICATION

Follow the V4 starter prompt and evidence-manifest contract and current ExecutionScopeRecord.

This is vendor-neutral R0 qualification.
Do not resurrect ASUS/RST/VMD-specific MUST requirements.

S31 is MUST:
a representative supported x86_64 physical client must qualify the retained
non-destructive IPv4 path.

S32 is MUST:
the representative physical client must qualify admission, correct resource
selection, capability-based firmware path and cleanup.

The physical device's actual BIOS/UEFI capabilities determine applicable
firmware expectations. A UEFI-only device is not failed merely for lacking
legacy BIOS.

Required non-destructive proof, where retained by current R0:
- router remains DHCP lease authority;
- PXEase ProxyDHCP/TFTP/iPXE/HTTP path;
- correct client admission;
- correct resource selection;
- Linux live/installer entry;
- Windows Setup entry;
- no disk mutation;
- network/firmware/session state restored after each run;
- deterministic Stop/cleanup.

Human Gates:
Terry performs physical boot/firmware actions and approves the exact device.

S33 is CONDITIONAL:
do not perform a physical unattended disk installation unless Terry explicitly
approves the exact disposable/backed-up physical disk after the non-destructive
gate.

S34 is CONDITIONAL:
do not change physical Secure Boot firmware state unless S30 passes and Terry
explicitly approves the exact firmware change.

If either conditional predicate is false, close only in the authority-approved
OUT/Unsupported manner. Never mark a non-executed conditional as PASS.

No product key, password, one-time credential or secret may enter logs/PCAP/
evidence.

Retain separate physical evidence; never substitute QEMU evidence.
```

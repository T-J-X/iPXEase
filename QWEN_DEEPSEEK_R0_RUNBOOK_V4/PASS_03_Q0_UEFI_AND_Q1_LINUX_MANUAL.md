# Pass 03 — Q0 UEFI + Q1 Linux Manual

**Model:** DeepSeek V4 Pro  
**Reasoning:** Max  
**Approval:** Default

```text
PXEase R0 — PASS 03: Q0 UEFI + Q1 LINUX MANUAL

Follow the V4 starter prompt and the evidence-manifest contract.

Prerequisite:
SeaBIOS Q0 has an accepted result or an explicitly bounded authoritative
blocker that permits independent continuation.

Run x86_64 UEFI/OVMF as a completely fresh transaction.
Never reuse BIOS evidence for UEFI.

Then qualify the supported Ubuntu/Linux manual Q1 paths separately for BIOS
and UEFI as required by the current frozen scope.

Canonical guest constraints:
- PXE/network boot first;
- no attached installer ISO;
- no -cdrom shortcut;
- source image remains reference-in-place;
- disposable target disk only where required and explicitly identified.

Trace separately:
firmware
→ PXE
→ iPXE
→ product menu/resource
→ kernel/initrd
→ installer/live environment
→ installer network availability
→ declared manual terminal outcome
→ cleanup.

If the failure is after kernel/initrd boot:
do not regress the proven PXE stages.
Diagnose installer kernel arguments, datasource/media URL, network, storage or
terminal-outcome behavior separately.

Retain distinct BIOS and UEFI evidence roots and exact identities.
```

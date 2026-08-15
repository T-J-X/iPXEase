# Pass 05 — Windows Q2 Network Foundation

**Model:** DeepSeek V4 Pro  
**Reasoning:** Max  
**Approval:** Default  
**Sandbox:** controlled unsandboxed lane where real provider/SMB/system state requires it

```text
PXEase R0 — PASS 05: WINDOWS Q2 REAL NETWORK FOUNDATION

Follow the V4 starter prompt and the evidence-manifest contract.

Production supportsWindowsSMB must remain false until the real qualifying
provider path satisfies the authority. Local contract tests are not a live
provider.

Objective:
Qualify the genuine Windows network deployment foundation:

UEFI PXE
→ PXEase/iPXE
→ wimboot
→ BCD + boot.sdi + qualified derived boot.wim
→ WinPE
→ WinPE network availability
→ session-scoped authenticated read-only SMB2/3 source
→ Windows Setup source access.

Before mutation reconcile:
- current Windows recipe;
- current wimboot publication;
- current worker/provider implementation;
- production feature gate;
- exact ADK/WinPE/DISM identity;
- driver-source catalog;
- boot.wim NIC-bootstrap servicing;
- storage-driver path;
- temporary SMB transaction contract;
- credential redaction and teardown;
- original ISO/WIM hashes.

Do NOT:
- use SMB1;
- use guest access;
- expose permanent credentials;
- enable a provider merely because a unit test passes;
- mutate original ISO/WIM/driver source;
- attach the Windows ISO directly to QEMU;
- misdiagnose a missing WinPE NIC driver as an SMB-share problem.

Driver selection must remain exact:
hardware ID + architecture + OS/build + dependency closure + catalog/signature
trust, never marketing-generation guesses.

If a Windows-worker administrator Human Gate is reached:
stop and present the exact action. Never request the credential itself.

Pass only when the real network path through WinPE can reach the qualified
Windows Setup source with retained provider/credential/ACL/cleanup evidence.
```

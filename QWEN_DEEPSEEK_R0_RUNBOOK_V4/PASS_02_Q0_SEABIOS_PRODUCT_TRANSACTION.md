# Pass 02 — Q0 SeaBIOS Product PXE Transaction

**Model:** DeepSeek V4 Pro  
**Reasoning:** Max  
**Approval:** Default  
**Sandbox:** controlled unsandboxed integration lane if required

```text
PXEase R0 — PASS 02: Q0 SEABIOS PRODUCT PXE TRANSACTION

Follow the V4 starter prompt and evidence-manifest contract; bind this run to a fresh manifest.

Prerequisite:
the exact active Q0 Human Gate established by Pass 01
(HG-Q0-START, HG-Q0-CAPTURE-START, or a later authority-superseding label) has
been satisfied and the app is truthfully Online with an
eligible product-published resource.

Preserve proven boot infrastructure.

Do not treat any of these as full Q0 by themselves:
- router DHCP;
- iPXE link-up;
- fetched menu;
- fallback menu;
- Boot from local disk;
- HTTP health response;
- attached local ISO.

Run the canonical product transaction with fresh evidence and prove the full
applicable chain:

firmware
→ router DHCP lease
→ PXEase ProxyDHCP
→ TFTP first stage
→ iPXE option-loop prevention
→ PXEase-generated published menu/script
→ selected eligible resource
→ exact required HTTP/resource requests
→ declared Linux client terminal outcome
→ normal Stop
→ owned-process/listener cleanup.

If failure occurs:
identify the FIRST boundary where expected state differs from observed state.
Fix the smallest root cause only.
Do not redesign upstream stages already proved healthy.

Any sudo password is entered only by Terry.

Retain:
- manifest;
- serial;
- raw menu;
- health response;
- hashes;
- exact QEMU command;
- packet evidence only where authorized;
- cleanup result;
- exact candidate/source/config identity.

A fallback-only result remains INCONCLUSIVE/FAIL as the authority dictates.
Rerun into a fresh evidence root after any repair.

Stop after an authoritative SeaBIOS Q0 outcome.
```

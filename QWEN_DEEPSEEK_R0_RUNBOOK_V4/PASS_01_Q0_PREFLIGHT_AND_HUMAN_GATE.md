# Pass 01 — Q0 Preflight and Active Human Gate

**Model:** DeepSeek V4 Pro  
**Reasoning:** High  
**Approval:** Default  
**Sandbox:** controlled unsandboxed lane only where required

```text
PXEase R0 — PASS 01: Q0 PREFLIGHT AND ACTIVE HUMAN GATE

Follow 00_STARTER_PROMPT.md and the V4 evidence-manifest contract and the current live authority.

Objective:
Reach the exact currently active Q0 Human Gate with a truthful
product-published Linux resource and safe runtime state.

Do not assume the active gate name.
The live handover records HG-Q0-START, while later audit checkpoints may record
HG-Q0-CAPTURE-START. Read the newest retained audit/evidence and determine
which named gate actually governs the current tip.

Do not assume historical:
- interface;
- host address;
- HTTP port;
- installed candidate;
- source tip;
- image/profile eligibility.

Revalidate all of them.

The latest live handover warned that historical docs mention port 8080 and
earlier runs used 9091, while its installed state used 9090. Treat every number
as a fact to dynamically verify before constructing a command.

Before any QEMU transaction prove:
- installed app/helper identity;
- no conflicting PXEase/QEMU/dnsmasq listeners;
- router remains sole DHCP lease authority;
- current interface/address/port;
- selected source is reference-in-place and unchanged;
- product profile is genuinely eligible/published;
- generated menu contains a real actionable PXEase resource, not only
  Boot-from-local-disk/fallback content;
- normal Start/Online state or the exact capture-lane state required by the
  current authority.

Terry performs any attended GUI Start action and enters any sudo/admin password.

Never request or capture the password.

If helper cold-start prevents reaching the gate, diagnose only the minimum
lifecycle blocker necessary to establish truthful Start/Online state. Do not
turn this into the full S35 campaign yet.

Stop at the exact Human Gate and present:
- gate label;
- exact current GUI action if any;
- exact dynamically derived command;
- exact disposable/client target;
- evidence root;
- pass/fail boundary;
- cleanup command/state.

Do not cross the gate until Terry explicitly performs/approves the named
action.
```

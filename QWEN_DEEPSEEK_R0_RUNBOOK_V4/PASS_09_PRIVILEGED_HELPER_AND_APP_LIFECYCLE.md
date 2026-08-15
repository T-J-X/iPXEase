# Pass 09 — S35 Privileged Helper and Application Lifecycle

**Model:** DeepSeek V4 Pro  
**Reasoning:** Max  
**Approval:** Default  
**Sandbox:** controlled unsandboxed lane

```text
PXEase R0 — PASS 09: S35 PRIVATE HELPER / APPLICATION LIFECYCLE

Follow the V4 starter prompt and evidence-manifest contract and current S35 authority.

Reproduce current owner-observed lifecycle defects:
- helper may not become truthfully ready immediately after app launch;
- visible Exit/Quit control may not terminate correctly while app-menu Quit
  works;
- distinguish server Stop from application Quit.

Use current Apple ServiceManagement/SMAppService, launchd, XPC and
NSApplication lifecycle semantics.

Never:
- fix the root issue with arbitrary sleeps;
- poll forever;
- bypass authorization/static identity validation;
- kill the launchd-managed root helper just to make cleanup appear clean.

Trace:
app launch
→ SMAppService registration/status
→ approval state
→ launchd state
→ helper process
→ helper static identity
→ XPC connection
→ first authenticated request
→ truthful UI readiness.

Prove the complete applicable S35 personal-lane matrix:
install/deny/retry/start/stop/repair/replace/update/rollback/reboot/uninstall/
cleanup plus mixed-pair/tamper expectations defined by current authority.

Also prove:
- app-menu Quit;
- visible Exit/Quit;
- no orphan GUI listener/process;
- helper remains correctly launchd-managed;
- no unexpected PXE listeners.

Use Computer Use for installed behavior where useful, but retain the
authoritative process/log/test evidence.

One meaningful commit per completed source-changing checkpoint.
```

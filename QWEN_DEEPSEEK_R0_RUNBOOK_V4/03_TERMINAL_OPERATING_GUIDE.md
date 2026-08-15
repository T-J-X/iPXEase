# Terminal Operating Guide — V4

## 1. Preflight every pass

From the repository root:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
```

Record both in the pass evidence manifest.

Do not silently upgrade Qwen in the middle of the R0 candidate lane. Pass 00
records the validated Qwen CLI identity. If Qwen must change later, record the
old/new versions, reason, effective settings change, and requalify any pass
whose approval/sandbox/tool behavior could have been affected.

Inside Qwen, inspect the currently supported equivalents of:

```text
/model
/tools
/skills
/permissions
```

Also inventory enabled extensions, MCP servers and hooks using the commands
supported by the installed build. Do not expose credentials.

## 2. Approval modes

Use **Default / Ask Permissions** for privileged, network, installer, Git
remote, lifecycle, QEMU and evidence-finalization work.

Use **Auto-edit** only for bounded in-workspace source editing where shell
commands still require approval.

**Do not use Auto mode for Pass 12.** Auto mode uses a classifier for shell/
network/out-of-workspace decisions. V4 uses Auto-edit instead so shell commands
remain explicitly approved.

Never use YOLO for R0.

## 3. Optional deterministic permission profile

`08_QWEN_PERMISSION_PROFILE_TEMPLATE.json` is a reviewable template, not a file
to install blindly.

If adopted, merge it deliberately into the applicable Qwen settings scope,
review the effective `/permissions`, and capture a redacted copy/hash in the
evidence manifest. The profile forces confirmation for privileged/network/
remote/disk/QEMU operations and hard-blocks selected destructive/history-
rewriting/secret-read patterns.

A Human Gate in the PXEase authority is still required even if Qwen itself
would allow a command.

## 4. Sandboxed source/test work

Prefer the Qwen sandbox for ordinary source work when it does not block the
required operation.

Typical sandbox work:
- reading/editing Swift;
- Swift tests;
- xcodebuild;
- parsing XCResults;
- Git status/diff;
- static configuration generation;
- reviewing authority docs;
- generating answer files in managed test storage.

On macOS, if the validated Qwen build supports Seatbelt sandboxing, record the
actual sandbox provider/profile selected rather than merely saying "sandboxed".

## 5. Controlled unsandboxed integration lane

For work that truly requires host integration, launch explicitly:

```bash
cd /Users/terry/Documents/PXE
QWEN_SANDBOX=false qwen --approval-mode=default
```

Use this only when a pass must inspect/exercise:
- ServiceManagement / launchd;
- installed privileged helper/XPC;
- ProxyDHCP/TFTP/HTTP;
- QEMU bridged/network integration;
- SMB/provider state;
- privileged listener/packet state;
- installed system GUI behavior that sandboxing blocks.

## 6. Human Gate rule

When a command requires sudo/admin approval:
- show the exact command and target;
- Terry types the password himself;
- never ask for the password in chat;
- never place it in a command, script, log, PCAP or evidence artifact;
- re-read the resulting state after the action.

Remote fetch, first push/scope changes, merge/master integration, release-tag
creation/push, and the 24-hour-soak permission are separate authority gates.

## 7. Evidence roots

Every run/rerun gets a unique directory. Never overwrite old evidence.

Each root must contain:
- `evidence-manifest.json`;
- direct artifacts referenced by the manifest or stable paths to immutable
  artifacts;
- redaction-scan result;
- cleanup result when the pass changes runtime/system state.

## 8. Computer Use

Use Computer Use for installed visual behavior, Xcode GUI observations where
necessary, viewport/overlap/Liquid Glass checks, visible Quit/Exit, and attended
Start/Stop actions.

Visual observations do not replace the logs/XCResults/process/raw-transaction
evidence required by the canonical gate.

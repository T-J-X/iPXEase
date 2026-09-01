# V14 skill routing

Every fresh task reads the complete `SKILL.md` for each selected skill before
acting. Skill guidance narrows execution; it never overrides the user's scope,
current authority, or a Human Gate. If a required skill is absent, record the
exact missing path and continue only where the authority permits a safe
fallback.

## Always route

| Skill | Typical location | Purpose |
|---|---|---|
| `pxease-release-evidence` | `/Users/terry/.agents/skills/pxease-release-evidence/SKILL.md` | Candidate identity, evidence manifests, exact claim language, fresh-root discipline |
| `project-skill-audit` | `/Users/terry/.codex/skills/project-skill-audit/SKILL.md` | Confirm project and installed skill supply before execution |

Run the skill audit read-only at task entry. Do not automatically install,
update, or trust a skill because a prompt names it. Preserve any pinned/local
skill provenance required by current authority.

## Pass-specific routing

| Pass | Required when applicable | Why |
|---|---|---|
| 10 | `macos-beta-toolchain-rebaseline`, `swift-concurrency-strict-review`, `macos-privileged-helper-xpc`, `macos-pxe-network-stack`, `pxe-protocol-forensics`, `windows-pxe-zero-touch`, `pxease-signing-packaging-release`, `review-and-simplify-changes` | Fresh toolchain/build, helper/XPC lifecycle, PXE/SMB transaction, package/signing, and focused post-repair simplification |
| 11 | `pxease-release-evidence` plus the pinned native SwiftUI/Liquid Glass set below | Installed UI confirmation without reopening accepted architecture |
| 12 | `swift-concurrency-strict-review`, `macos-privileged-helper-xpc`, `macos-pxe-network-stack`, `pxease-release-evidence` | Measure condition-based readiness/Start behavior without weakening ordering |
| 13 | All source-relevant Pass 10 skills, `audit-xcode-security-settings`, `review-and-simplify-changes` | Clean-tip security/concurrency/package audit and bounded simplification |
| 14 | `device-interaction`, `macos-pxe-network-stack`, `pxe-protocol-forensics`, `windows-pxe-zero-touch`, `pxease-signing-packaging-release`, `pxease-release-evidence` | Physical client, exact firmware/network predicates, and frozen identity |
| 15 | `pxease-release-evidence`, `macos-privileged-helper-xpc`, `macos-pxe-network-stack` | Immutable soak telemetry and ownership/cleanup interpretation |
| 16 | `pxease-release-evidence`, `pxease-signing-packaging-release`, `audit-xcode-security-settings`, `project-skill-audit` | Fresh-clone, package/security, evidence, and final claim audit |

## Skill-triggered boundaries

- Toolchain rebaseline is read-only until an actual mismatch requires a scoped
  source/project repair. Do not normalize beta drift by editing unrelated
  settings.
- Helper/XPC work preserves static-code validation, authorization, launchd
  lifecycle, mutation-aware disconnect cleanup, and bounded readiness.
- PXE/network work runs preflight before Start and maintains router DHCP
  authority in proxyDHCP mode.
- Windows zero-touch work treats unattended as no guest input and proves the
  protected-UNC/media-layout split from artifacts, not screenshots alone.
- Signing/package work distinguishes source, package, installed pair, and
  runtime; it does not invent notarization credentials.
- Device interaction is Pass 14 only and never clicks through an unknown or
  destructive prompt. The user owns passwords and named physical Human Gates.
- Security audits are evidence-producing/read-only by default. A discovered
  defect returns to an explicitly scoped repair and affected revalidation.
- `review-and-simplify-changes` runs only after functional repair and tests; it
  must preserve behavior and cannot expand the pass.

## Pass 11 inherited native UI skill set

Begin with `project-skill-audit`. For installed confirmation, select the
smallest applicable subset; if a UI source repair becomes necessary, the Pass
09 supply-chain record requires the full relevant set:

- `swift-best-practices`, `swift-concurrency-expert`, `swiftui-specialist`,
  `swiftui-whats-new-27`, `swiftui-ui-patterns`, `swiftui-view-refactor`, and
  `swiftui-performance-audit`;
- `/Users/terry/.codex/skills/liquid-glass/SKILL.md`, historically pinned at
  SHA-256 `cf184b7c9f3adde2a1b684103619bfb29105c6979d7ac7a48f73743ec9105050`,
  including `references/availability-and-sdk27.md`;
- `/Users/terry/.codex/skills/apple-swiftui-custom-liquid-glass/SKILL.md`,
  historically pinned at SHA-256
  `31699001e84627277514790e6b34e7f28afbdbcb60b31f29422b69378c0d948d`,
  and its retained official-article reference;
- `/Users/terry/.codex/skills/liquid-glass-motion/SKILL.md`, historically
  pinned at SHA-256
  `f2ec5a727e6390c54b1204a2210504061138bd72ef5097b00ff2aa350add5ac1`;
- `/Users/terry/.codex/skills/apple-motion-feel/SKILL.md`, historically pinned
  at SHA-256
  `88d984e59f3114f2e0b73e1ab0ac334c1a77fbe09b00de3049c94f78be2f34b3`;
- `device-interaction` and `modernize-tests` for exercised installed behavior,
  followed by `audit-xcode-security-settings` and
  `review-and-simplify-changes` when a source change actually occurred.

These are historical supply-chain hashes. Re-hash the installed files at task
entry and record any drift; never silently trust a skill merely because its
path still exists. Frontend web skills do not apply to the native app.

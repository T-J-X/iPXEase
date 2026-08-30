# Pass 09 Liquid Glass skill supply-chain record — 2026-08-30

**Disposition:** requested skills installed and re-audited for use by a fresh
Pass 09 task. Installation does not make generated code correct; the Pass 09
task must read the skills completely, verify active SDK interfaces, implement
the product, and retain local test and Instruments evidence.

## Requested repository

- Source: <https://github.com/YordiLorenzo/liquid-glass-skills>
- Pinned audited commit:
  `a6bac94c5a7a65ac42207452e3e63bb4eb7518e8`
- Commit time: `2026-08-09T14:03:21+02:00`
- Subject: `Liquid Glass and Apple motion agent skills`
- License: MIT; repository license SHA-256
  `a715ee49813fd899ca084ba845044c60b4c395874ab6d5d3d0935059b5f38ac4`.

The repository was fetched again after the host restart at the exact pinned
commit. The three installed directories compare byte-for-byte with the pinned
source (`diff -qr` produced no differences). The installed payload contains 37
regular files, no symbolic links, and no executable files. The optional Python
trace helpers were reviewed: their process-launch surface is the documented
local `xctrace` recording/inspection path; no network downloader, privilege
escalation, or destructive filesystem hook was found.

Installed entry points:

| Skill | Installed path | `SKILL.md` SHA-256 |
| --- | --- | --- |
| Liquid Glass material | `/Users/terry/.codex/skills/liquid-glass/SKILL.md` | `cf184b7c9f3adde2a1b684103619bfb29105c6979d7ac7a48f73743ec9105050` |
| Liquid Glass motion | `/Users/terry/.codex/skills/liquid-glass-motion/SKILL.md` | `f2ec5a727e6390c54b1204a2210504061138bd72ef5097b00ff2aa350add5ac1` |
| Apple motion feel | `/Users/terry/.codex/skills/apple-motion-feel/SKILL.md` | `88d984e59f3114f2e0b73e1ab0ac334c1a77fbe09b00de3049c94f78be2f34b3` |

## Apple custom-view skill

The official Apple article was converted into a concise local routing skill:

- live authority:
  <https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views>;
- skill:
  `/Users/terry/.codex/skills/apple-swiftui-custom-liquid-glass/SKILL.md`;
- retained official-article distillation:
  `/Users/terry/.codex/skills/apple-swiftui-custom-liquid-glass/references/official-article.md`;
- skill SHA-256:
  `31699001e84627277514790e6b34e7f28afbdbcb60b31f29422b69378c0d948d`;
- reference SHA-256:
  `e9b29ad4e566c1814680c167a7a7daee46fafd3bad4b6e03f288c4767278f10c`.

The local skill intentionally does not replace Apple documentation or the
active SDK. It routes implementation through native components first,
functional chrome rather than blanket glass, correct modifier ordering,
intentional container spacing, stable IDs/namespaces, system materialization
or matched-geometry transitions, accessibility variants, and measured
performance.

## Required Pass 09 use

The new task must begin with `project-skill-audit` and then read each selected
`SKILL.md` completely before source changes. At minimum it must use:

- `swift-best-practices`;
- `swift-concurrency-expert`;
- `swiftui-specialist`;
- `swiftui-whats-new-27`;
- `swiftui-ui-patterns`;
- `swiftui-view-refactor`;
- `liquid-glass` and its mandatory
  `references/availability-and-sdk27.md`;
- `apple-swiftui-custom-liquid-glass` and its official reference;
- `liquid-glass-motion`;
- `apple-motion-feel`;
- `swiftui-performance-audit`;
- `device-interaction` and `modernize-tests` for exercised UI behavior;
- `audit-xcode-security-settings` before completion;
- `review-and-simplify-changes` after implementation.

The task may add another locally installed native Swift/Xcode skill only after
the audit establishes that it applies. Frontend web skills and third-party web
design systems are not applicable to this native macOS refactor.


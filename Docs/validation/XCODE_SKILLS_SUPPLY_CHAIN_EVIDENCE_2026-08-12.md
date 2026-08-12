# xcode-skills supply-chain evidence — 2026-08-12

This supplements `XCODE_SKILLS_AUDIT_2026-08-11.md`. The repository is an
unofficial packaging mirror, not an Apple distribution channel.

## Resolved installation

- Upstream repository: `https://github.com/mariusfanu/xcode-skills`
- Resolved revision: `e9206b8c7765acc32d1929b3f21e4518bce15b65`
- Plugin version: `1.3.0`
- Supported install commands: `codex plugin marketplace add mariusfanu/xcode-skills`; `codex plugin add xcode-skills@xcode-skills`
- Installed root: `/Users/terry/.codex/plugins/cache/xcode-skills/xcode-skills/1.3.0`
- Audited payload file count: 84 (excluding `.git`)
- Aggregate SHA-256 recorded during the installation audit: `33ae3b515fde17db48b8b93146b3e7572c14f7cae6b489d483709f80d7443c01`

The standalone 84-file per-file hash list is not retained in the evidence
tree; only this aggregate value and the selected native/repository hashes
below are retained. The aggregate must not be described as an independently
reproducible per-file manifest.

## Plugin-list retention

The current `codex plugin list` output reports:

```text
Marketplace xcode-skills
xcode-skills@xcode-skills  installed, enabled  1.3.0
path /Users/terry/.codex/.tmp/marketplaces/xcode-skills/plugins/xcode-skills
```

The enabled plugin inventory is the ten-skill inventory recorded in the audit:
`adopt-c-bounds-safety`, `app-intents-specialist`,
`app-intents-whats-new-27`, `audit-xcode-security-settings`,
`building-document-based-swiftui-applications`, `device-interaction`,
`modernize-tests`, `swiftui-specialist`, `swiftui-whats-new-27`, and
`uikit-app-modernization`.

## Native/repository comparison

The installed selected skills and the audited repository payload were compared
with `cmp -s` at the resolved revision. All selected comparisons matched:

| Skill | Installed SKILL.md SHA-256 | Repository SKILL.md SHA-256 | Result |
|---|---|---|---|
| `modernize-tests` | `880f46b4b39ca7d895f78857230e0082c299d481f74461ee977cd14f3315cfb3` | same | MATCH |
| `device-interaction` | `0b399be24fc627a8ae48d4eb9ffb244747b05d92ef505548492a97c44b64f` | same | MATCH |
| `swiftui-specialist` | `1222786ea81aabd7bf18052d7fe5e688687c63059c6cfbcb1342d1d1b6c08093` | same | MATCH |
| `swiftui-whats-new-27` | `2b0fea2d9fe5215cb2f6335a1c2bf98aff613e7d83c4cff57aa529ded9b040e8` | same | MATCH |
| `audit-xcode-security-settings` | `b4e9689979ddd97d9c0dd32bd0f863615c9107c96f5ba6d79c543de541577748` | same | MATCH |

The authoritative command output is retained below with the complete values:

```text
modernize-tests installed/repository 880f46b4b39ca7d895f78857230e0082c299d481f74461ee977cd14f3315cfb3
device-interaction installed/repository 0b399be24fc627a8ae48d4eb9ffb2447478b05d92ef505548492a97c44b64f
swiftui-specialist installed/repository 1222786ea81aabd7bf18052d7fe5e688687c63059c6cfbcb1342d1d1b6c08093
swiftui-whats-new-27 installed/repository 2b0fea2d9fe5215cb2f6335a1c2bf98aff613e7d83c4cff57aa529ded9b040e8
audit-xcode-security-settings installed/repository b4e9689979ddd97d9c0dd32bd0f863615c9107c96f5ba6d79c543de541577748
```

All five selected comparisons are exact byte matches. The aggregate value from
the installation audit and the prior audit’s native/repository comparison are
retained, but no standalone 84-file per-file manifest is claimed. No selected
skill was used from an unaudited payload.

## Applicability

`modernize-tests` influenced the current 125-test SourceLease batch by keeping
Swift Testing suites explicit and retaining XCResult public summaries;
`device-interaction` remains applicable to later installed/runtime UI proof;
`swiftui-specialist` and `swiftui-whats-new-27` remain deferred to functional
UI review and later visual refinement; and
`audit-xcode-security-settings` remains a collection/filter subset only. No
irrelevant App Intents, UIKit, document-based, or C bounds-safety work was
invented.

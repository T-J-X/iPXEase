# Skill Routing

Skills are selected by applicability. Reading a skill is not execution
evidence.

## Q0/Q1/Q2 core/backend work

Useful only when the slice matches:

- Swift concurrency/session-state expertise
- modernize-tests
- security review/threat review around XPC, credentials, rollback and
  publication boundaries

## macOS 27 UI

Use:

- `swiftui-specialist`
- `swiftui-whats-new-27`
- `device-interaction`
- `modernize-tests`

Optional only when specifically applicable:

- SwiftUI view refactor
- SwiftUI performance audit

## Installed UI / Xcode interaction

Use:

- Qwen Computer Use
- `device-interaction`

Terminal + `xcodebuild` + retained public `xcresulttool` summaries remain
authoritative for test claims.

## Packaging/release

Use where applicable:

- Xcode/XcodeGen knowledge
- `audit-xcode-security-settings`
- device interaction for installed proof
- bounded security validation

## Do not turn these repositories into giant always-on skills

### Wolg/awesome-swift

Reference catalogue only. Do not treat old package recommendations as current
platform authority.

### Terryc21/Xcode-tools

Excellent Xcode CLI reference. Extract/use relevant command knowledge
(`xcodebuild`, `xcresulttool`, `xctrace`, `simctl`, `devicectl`, `lldb`, etc.)
without loading the entire catalogue into every prompt.

### swiftlang/swift-tools-protocols

A Swift LSP/BSP library dependency, not a general coding skill.

### altserver-macos27-anisette-fix

Unrelated to core PXEase R0 unless an explicit PXEase requirement actually
touches AltServer/anisette. Do not inject it into R0 context by default.


## V4 execution-agent/tooling rule

Before relying on a Qwen skill, extension, MCP or hook, record its identity and
applicability in the evidence manifest. Do not install or upgrade one during
the frozen Pass 13–15 candidate lane unless authority requires it; if changed,
reassess reproducibility and invalidate/requalify affected evidence as needed.

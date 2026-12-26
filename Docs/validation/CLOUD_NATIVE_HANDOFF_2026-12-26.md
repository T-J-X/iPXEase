# IPXease native handoff • 26 December 2026

## Reconcile sources before installation

The cloud review used a separate native-only working copy. No Mac or PC
was attached. The latest local Git state and installed app are unverified.

| Source | What the retained files establish |
| --- | --- |
| GitHub master `39e5497` | September harness and records for PXEase Build 116. XPC 22 and SQLite reader 24. |
| Installed Build 123 record | The [project runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md) records the paired installation and schema 26. Its local Windows preparation and attended menu are bounded results. |
| October source `11f934a7` | The combined Build 125 candidate declares XPC 23 and SQLite reader 28. Its first full gate stopped in service tests before the Xcode and package phases. |
| Saved master `bb53bbf9` | Fixture corrections followed the failed run. Seven targeted tests passed. The [workboard](SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md) has no completed second full run. |
| Later saved files | The 18–20 October snapshot contains 18 changed and 18 additional source and project files. These edits are separate from the saved Git tip. |

The non-remote cloud checkout uses synthetic snapshot commits to preserve the
two October inputs. They are comparison points only. The original October
commit IDs above come from the saved repository metadata.

The V14 packet has the same Git tree in both sources. Historical validation
requires the original ancestry, remote tracking reference, V10 documents
and Pass 09 evidence. The synthetic review history cannot establish those
facts. With the original Git history and all 12 archived V10 references in
a temporary checkout, the unchanged V14 validator still reported the missing
Pass 09 evidence directory.

1. Record the Mac's branch, `git rev-parse HEAD`, `git status --short --branch`,
   tracked diffs and untracked source. Preserve the original checkout and its
   working edits. Do not replace it with the September repository.
2. In an isolated review copy including the later source edits, check the native
   patch with `git apply --check --whitespace=error <patch-file>`. Compare any
   mismatch manually, especially the app identity, generated project, servicing,
   local model, profile state and installer scripts. Retain newer fixes.
3. Review the resulting diff without settings, build products, caches, private
   keys, model weights, user media or original evidence logs. Regenerate the
   project from `project.yml` and compare the generated changes. Keep
   `dev.pxestudio` identities and existing data roots stable.

The repository uses **S3** for the [operations, events and telemetry milestone](S3_OPERATIONS_EVENTS_TELEMETRY_2026-07-29.md).
The saved event model, event journal and journal tests match the September
versions. This comparison cannot identify a different local fix referred to
as S3. Confirm its intended behavior against the working Mac before replacing
any related code.

The new telemetry regression tests use synthetic dnsmasq log lines. They
check that the parser ignores partial event names and extended hardware
addresses and discards oversized hostnames without truncating them. Compare
`ServiceTelemetryModels.swift` with any newer Mac changes before adoption.
These checks establish no live session or network result.

## Reproduce software checks

Follow [Development](../Development.md#portable-checks) for the Linux or macOS
domain, journal, view-state, bootstrap and packaging fixtures. They use
temporary directories without starting a boot service. The CAB reader tests
cover synthetic archives. They do not prove integration into a Windows
servicing workflow.

For the full native gate, use a Mac with macOS 26 or later, a compatible
Xcode 27 toolchain with Apple Swift 6.4, XcodeGen, Python, zsh and Cargo.
Record exact tool versions. The historical `Scripts/qualify-swift64.sh`
campaign pins Xcode 27.0 build `27A5252f` and Apple Swift
`6.4.0.33.1` with clang `2100.3.33.1`. A different toolchain requires
separate evidence. Keep the production storage reserve and allow space
for the verified runtime, build products and temporary staging.

On the reconciled source, check inputs before downloading anything.

```sh
xcode-select -p
xcodebuild -version
xcrun swift --version
xcodegen --version
./Scripts/fetch-local-model.sh --check
```

The cloud snapshot excludes the 1,834,426,016-byte Qwen3-1.7B Q8_0 file and
`Packages/PXELlama/Artifacts/llama.xcframework`. If inputs are missing, use
the reviewed `./Scripts/fetch-local-model.sh` on the Mac, then repeat the
read-only check. Investigate mismatched existing inputs before proceeding.
Cache the locked Cargo dependencies and run the combined gate.

```sh
cargo fetch --locked --manifest-path Tools/WinPEBootstrap/Cargo.toml
swift package resolve
xcodegen generate --spec project.yml
git diff -- PXEStudio.xcodeproj
make check
```

Record the complete exit status, compiler, test counts, skips and Xcode results.
Check that the app, tests, local supervisor and CAB sources compile. Retest
the corrected service fixtures and the affected UI cases. A focused test pass
does not close the unfinished combined run.

## Mac acceptance checklist

- Review the selected build number against the installed pair and supported
  catalog reader. Verify both architecture slices, signed entitlements, staged
  payload and licence hashes, pair manifest, installer receipt and protected
  migration evidence. Inspect a disposable upgrade and compatible recovery.
  Preserve edits made after migration.
- In Profiles, edit a Ready profile containing historical notes. Confirm that
  the notes survive Save without becoming current blockers. Choose Boot Menu,
  then Details for the same row and reveal it through the command palette.
  Repeat in the compact sheet and in a wide inspector.
- In Diagnostics, compare stale, unavailable, running and current results with
  VoiceOver. Check that each Copy action names its check. Exercise Account,
  onboarding and settings restoration. Test all nine routes and sheets at
  900×620 and 1440×900 or larger, both appearances, keyboard-only navigation,
  focus order, increased contrast and reduced motion.
- Use a logged-in authorized desktop for UI Automation, Accessibility and
  genuine captures. The [September Pass 11 attempt](PASS11_RESULT_2026-09-08.md)
  stopped before app launch. It yielded zero fresh UI methods.
- Verify the private installer, mounted disk image and uninstall refusals in
  a disposable macOS environment. Confirm what happens when an installer-managed
  helper remains registered. The script refuses removal in that state. The
  in-app removal option is available only for app-managed registration.
- Keep the Sparkle feed unset until the release owner confirms the endpoint
  and existing key. A dry run emits a plan only. Public publication requires
  separate authorization, valid signing identities, notary acceptance, a
  checked update feed, authentic release artifacts and a tested upgrade path.

## Later qualification

Continue software work first under the [October order](SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md).
Measured performance, installed lifecycle, recognition quality, connected
account and licence integration, native Windows worker behavior, authorized
network tests, physical clients, the full Secure Boot chain, an immutable
24-hour soak, a fresh clone and the final audit remain separate gates.
Keep physical installation campaigns deferred until the owner resumes them.

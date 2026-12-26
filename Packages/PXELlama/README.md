# Pinned local inference runtime

This package exposes the official `llama` C module only to `PXELocalModelRunner`.
The app and `PXEServiceKit` do not link it. Xcode embeds the selected universal
macOS framework once in the app's `Contents/Frameworks`; the owned unprivileged
runner uses its app-relative rpath from `Contents/Library/LaunchServices`.

Prepare a fresh checkout explicitly before package resolution or native builds:

```sh
./Scripts/fetch-local-model.sh
./Scripts/fetch-local-model.sh --check
swift package resolve
make check
```

The tracked authority is
[`model-manifest.json`](../../Resources/App/ThirdParty/local-model/model-manifest.json).
It pins the official Qwen repository revision, GGUF size/digest, and llama
release archive size/digest and unsigned macOS binary digest. Weights and the
extracted XCFramework are ignored. Preparation verifies every download before
publishing it and refuses to overwrite a mismatched existing input. The official
zip nests the XCFramework under `build-apple/`, so this package uses verified
local extraction instead of a remote binary target that assumes a root archive.
No Homebrew library, local server, account token, conversion environment, or
startup download is required.

The new app excludes the retained `gemma-classifier` folder without deleting it.
`qualify-swift64.sh` verifies and stages the current pinned inputs into its
isolated clone. Existing Gemma bytes are optional historical test fixtures.
The local package's verified framework contains both `arm64` and `x86_64`.

Framework signing changes its bytes. The source verifier checks the unsigned
upstream digest; packaged verification checks the exact layout and code
signatures instead. Developer ID signing uses the same Team ID for runner and
framework, with no additional runner entitlements. The current application has
sandboxing disabled; this runner does not claim sandbox inheritance. Private
ad-hoc hardened signing adds only the local library-validation exception needed
for dynamic frameworks without Team IDs. App/helper exact pairing remains
restricted to the privileged daemon and is unchanged by this unprivileged tool.

`--help` packaging checks are bounded and inert. They establish linkage, not
recognition correctness, worker cancellation, latency, memory limits, boot
readiness, or release qualification. Those need the relevant actual-request
tests and retained candidate evidence.

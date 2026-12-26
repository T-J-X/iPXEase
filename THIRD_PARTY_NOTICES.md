# IPXease third-party notices

This inventory covers IPXease's pinned components and optional local inference payloads. Model-specific entries apply only to builds containing that model. Exact license texts are distributed in `ThirdParty/licenses/` inside the application bundle. Source/release URLs and runtime hashes are recorded in `ThirdParty/manifest.json`, `ThirdParty/local-model/model-manifest.json`, `Package.resolved`, and `Tools/WinPEBootstrap/Cargo.lock` as applicable.

## dnsmasq 2.93

- Copyright: Simon Kelley and contributors
- License: GNU General Public License, version 2 or version 3 at the distributor's option, as described by the upstream release
- Upstream source: `https://thekelleys.org.uk/dnsmasq/dnsmasq-2.93.tar.gz`
- Included texts: `dnsmasq-COPYING`, `dnsmasq-COPYING-v3`
- Local changes: built as universal `arm64`/`x86_64` for macOS 26 with inotify, IDN, Lua, DNSSEC, D-Bus, and UBus integrations disabled; no source patch is applied

The source archive hash, compiler flags, output hash, and build procedure are in `manifest.json` and `Scripts/build-dnsmasq.sh`.

## iPXE 2.0.0 signed boot bundle

- Copyright: iPXE project contributors
- License: GNU General Public License version 2 or later, subject to the project's documented licensing clarifications
- Upstream release: `https://github.com/ipxe/ipxe/releases/tag/v2.0.0`
- Included text: `ipxe-COPYING.GPLv2`
- Local changes: none; selected official signed BIOS, UEFI, and Secure Boot release artifacts are redistributed unmodified

The release archive and boot-critical file hashes are in `manifest.json`. iPXE build and licensing details are available from the upstream project at `https://ipxe.org/licensing`.

## wimboot 2.9.0

- Copyright: iPXE project contributors
- License: GNU General Public License version 2 or later
- Upstream release: `https://github.com/ipxe/wimboot/releases/tag/v2.9.0`
- Included text: `wimboot-LICENSE.txt`
- Local changes: none; the official x86 hybrid release binary is redistributed unmodified

## llama.cpp b11146 (builds containing the local inference runner)

- Copyright: 2023–2026 The ggml authors
- License: MIT; included text `llama-b11146-LICENSE`
- Upstream source revision: `7fe450e19305b828c199d602c23a8337aaa1f03b` in `https://github.com/ggml-org/llama.cpp`
- Release: `https://github.com/ggml-org/llama.cpp/releases/tag/b11146`
- Payload: the macOS slice of the official `llama-b11146-xcframework.zip`; local signing may change the packaged code identity

The pinned upstream `build-xcframework.sh` combines llama, ggml, mtmd, and vendor hash code into the framework. Its embedded vendor license inventory includes:

- miniaudio — MIT No Attribution or Unlicense; the complete upstream alternatives are retained in `llama-b11146-miniaudio-LICENSE.txt`
- stb_image — MIT or Unlicense; the complete upstream alternatives are retained in `llama-b11146-stb-image-LICENSE.txt`
- sheredom subprocess.h — Unlicense; `llama-b11146-sheredom-subprocess-LICENSE.txt`
- xxHash — BSD-2-Clause; `llama-b11146-xxhash-LICENSE`
- SHA-1 by Steve Reid — public-domain declaration; `llama-b11146-sha1-NOTICE.txt`
- SHA-256 by Igor Pavlov — public-domain declaration; `llama-b11146-sha256-LICENSE`
- rotate-bits by William Casarin — MIT; `llama-b11146-rotate-bits-LICENSE.md`

`Scripts/fetch-license-texts.sh` pins the exact upstream source files before extracting complete license comment blocks. These notices cover the framework's embedded libraries; a separate CLI or server is not part of this inventory.

## Qwen3-1.7B GGUF (builds containing the local recognition model)

- Copyright: 2025 Alibaba Cloud
- License: Apache License 2.0; included text `qwen3-1.7b-gguf-LICENSE`, with upstream line endings preserved
- Upstream model: `https://huggingface.co/Qwen/Qwen3-1.7B-GGUF`
- Exact revision: `90862c4b9d2787eaed51d12237eafdfe7c5f6077`
- Payload: the official `Qwen3-1.7B-Q8_0.gguf`, redistributed without a local weight conversion

The model and runtime pins belong to `ThirdParty/local-model/model-manifest.json`. License text availability does not establish that a model payload is present, that inference runs, or that recognition has been qualified.

## Gemma 3 270M (legacy builds containing the classifier)

- Copyright: Google LLC and the Gemma authors
- License: Gemma Terms of Use (`https://ai.google.dev/gemma/terms`) and the Gemma license terms referenced therein; the coremltools conversion tooling is BSD-3-Clause (Apple Inc. and contributors)
- Upstream model: `https://huggingface.co/google/gemma-3-270m-it` (exact revision pinned in `Scripts/convert-gemma-classifier.sh`)
- Included texts: `gemma-TERMS-OF-USE.txt`, `gemma-PROHIBITED-USE-POLICY.txt`, and the required `gemma-NOTICE.txt`
- Local changes: the checkpoint weights are converted locally to a Core ML `.mlmodelc` by `Scripts/convert-gemma-classifier.sh` (float16 with 4-bit weight palettization and the generation contract declared by its manifest). The weights are never committed to this repository; the script, its pins, and the emitted hash manifest are the tracked provenance

The required notice also prominently identifies the converted classifier as a modified Model Derivative. The repository license makes compliance with Section 3.2 and the incorporated prohibited-use policy an express condition for any package containing that classifier.

## SwiftNIO 2.101.3

- Copyright: Apple Inc. and SwiftNIO project authors
- License: Apache License 2.0
- Upstream source: `https://github.com/apple/swift-nio/tree/2.101.3`
- Included texts: `swift-nio-LICENSE.txt`, `swift-nio-NOTICE.txt`, and the vendored llhttp text `swift-nio-llhttp-LICENSE`

## SwiftNIO transitive packages

The resolved SwiftNIO graph also includes these Apple packages in the shipped service framework:

- Swift Atomics 1.3.1 — Apache License 2.0 with Runtime Library Exception; `swift-atomics-LICENSE.txt`
- Swift Collections 1.6.0 — Apache License 2.0 with Runtime Library Exception; `swift-collections-LICENSE.txt`
- Swift System 1.7.5 — Apache License 2.0 with Runtime Library Exception; `swift-system-LICENSE.txt`

Exact revisions are pinned in `Package.resolved`.

## Sparkle 2.9.5

- Copyright: Sparkle project contributors
- License: MIT License
- Upstream source: `https://github.com/sparkle-project/Sparkle/tree/2.9.5`
- Included texts: `sparkle-LICENSE` (including Sparkle's external component notices) and `sparkle-ed25519-ALTERATIONS.txt`

## IPXease WinPE credential bootstrap dependencies

The distributed `pxease-winpe-bootstrap.exe` is built from the Rust package graph locked by `Tools/WinPEBootstrap/Cargo.lock`. Its 38 reachable third-party packages and every exact license text found in their pinned crate sources are retained in `winpe-bootstrap-rust-crates-NOTICES.md`. The deterministic generator resolves only the shipped `x86_64-pc-windows-gnu` graph and fails on a missing license declaration or text.

The helper also contains Rust standard-library code from Rust 1.96.1 and MinGW-w64 runtime code from 14.0.0. Their complete notices are retained as `rust-1.96.1-COPYRIGHT-library.html` and `mingw-w64-14.0.0-COPYING`. The build script pins Rust 1.96.1, GCC 16.2.0, and the Homebrew MinGW-w64 14.0.0_3 formula before rebuilding the binary or these notices.

## Operating-system media

IPXease does not include, redistribute, or automatically download Linux or Windows ISO images. Users are responsible for importing media they are entitled to use.

## Windows TPM 2.0 qualification host tools (not distributed)

The Windows QEMU qualification lane requires Homebrew `swtpm` 0.10.2 on the qualification Mac. IPXease does not bundle or redistribute this executable or its libraries, and the installed application does not use them. A physical TPM-capable Windows client does not require this host tool.

- swtpm 0.10.2 — BSD-3-Clause; `swtpm-LICENSE`
- libtpms 0.10.2 — BSD-2-Clause; `libtpms-LICENSE`
- json-glib 1.10.8 — LGPL-2.1-or-later; `json-glib-LGPL-2.1-or-later.txt`

Their exact host-qualification versions, provenance, expected arm64 `swtpm` executable hash, and license hashes are recorded separately in `Resources/Qualification/ThirdParty/manifest.json`. These notices document the reproducible test environment; they are deliberately excluded from the application runtime bundle because those tools are not shipped.

## Corresponding source

A distributor of IPXease binaries must make the complete corresponding source and build materials for the exact GPL payloads available in the manner and for the period required by the selected licenses. `Scripts/fetch-source-offer.sh` produces a versioned bundle containing the verified source archives, build/selection scripts, runtime manifest, hashes, licenses, and distribution instructions. Publish that artifact beside the matching binary and retain it as required by the applicable license. This notice is not by itself a source offer or a substitute for legal review.

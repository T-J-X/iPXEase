# PXE Studio third-party notices

PXE Studio uses the following pinned components. Exact license texts are distributed in `ThirdParty/licenses/` inside the application bundle. Source/release URLs and runtime hashes are recorded in `ThirdParty/manifest.json`.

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

## Gemma 3 270M (bundled on-device classification tier)

- Copyright: Google LLC and the Gemma authors
- License: Gemma Terms of Use (`https://ai.google.dev/gemma/terms`) and the Gemma license terms referenced therein; the coremltools conversion tooling is BSD-3-Clause (Apple Inc. and contributors)
- Upstream model: `https://huggingface.co/google/gemma-3-270m-it` (exact revision pinned in `Scripts/convert-gemma-classifier.sh`)
- Included text: the Gemma terms text must accompany the converted payload when it is distributed; the payload's `model-manifest.json` records the pinned revision and input hashes
- Local changes: the checkpoint weights are converted to a Core ML `.mlmodelc` at build time by `Scripts/convert-gemma-classifier.sh` (float16 with 4-bit weight palettization, stateful generation contract). The weights are never committed to this repository; the script, its pins, and the emitted hash manifest are the tracked provenance

## SwiftNIO 2.101.3

- Copyright: Apple Inc. and SwiftNIO project authors
- License: Apache License 2.0
- Upstream source: `https://github.com/apple/swift-nio/tree/2.101.3`
- Included text: `swift-nio-LICENSE.txt`

## Sparkle 2.9.5

- Copyright: Sparkle project contributors
- License: MIT License
- Upstream source: `https://github.com/sparkle-project/Sparkle/tree/2.9.5`
- Included text: `sparkle-LICENSE`

## Operating-system media

PXE Studio does not include, redistribute, or automatically download Linux or Windows ISO images. Users are responsible for importing media they are entitled to use.

## Corresponding source

A distributor of PXE Studio binaries must make the complete corresponding source and build materials for the exact GPL payloads available in the manner and for the period required by the selected licenses. `Scripts/fetch-source-offer.sh` produces a versioned bundle containing the verified source archives, build/selection scripts, runtime manifest, hashes, licenses, and distribution instructions. Publish that artifact beside the matching binary and retain it as required by the applicable license. This notice is not by itself a source offer or a substitute for legal review.

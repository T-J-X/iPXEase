# Change Phase A-NEXT — On-device Gemma evidence classifier wrapper + conversion lane

- Commit: `c36fde0` — `feat(evidence): on-device Gemma evidence classifier wrapper + conversion lane`
- Date: 2026-08-16
- Program: PXEase in-app architecture (design `Docs/design/IN_APP_ARCHITECTURE_2026-08-16.md`, spec 13c/13d)
- Preceded by: `07a68ea` (ISO evidence-bundle extractor — the bundle this tier consumes)

## What shipped

The deterministic classifier stays the authority. This unit adds the **on-device
Gemma tier** that refines metadata/firmware/boot-profile classification from an
`ISOEvidenceBundle` (volume label + sampled excerpt), with every suggestion
validated against the deterministic rules before use. The model file itself is
NOT in the repository: the conversion script, its pins, and the emitted hash
manifest are the tracked provenance.

### New files

| File | Content |
|---|---|
| `Sources/PXECore/GemmaEvidenceVerdictModels.swift` | The 13c output spec: `GemmaEvidenceVerdict` (family, edition, architecture, deploymentStyle, bootModes, confidence, profileSuggestion, kernelArguments, evidence) + `GemmaDeploymentStyle` |
| `Sources/PXEServiceKit/GemmaEvidenceClassifier.swift` | `GemmaEvidencePrompt` (bounded deterministic prompt), `GemmaEvidenceVerdictDecoder` (strict JSON extraction), `GemmaEvidenceVerdictValidator` (safe kernel args via `IPXEScriptRenderer.isSafeKernelArgument`, firmware facts from El Torito/EFI evidence, confidence clamp, text caps), `GemmaModelLocator` (hash-bound payload verification incl. the canonical tree-manifest contract), `GemmaTokenizer` (first-party SentencePiece unigram Viterbi encode + decode with `<0xXX>` byte fallback), `GemmaGenerationEngine` seam + `CoreMLGemmaGenerationEngine` (stateful greedy generation; `inputIds`/optional `causalMask` → `logits`), `CoreMLGemmaEvidenceClassifier` actor (load-per-classify, unload after; absent payload → nil = deterministic-only tier) |
| `Scripts/convert-gemma-classifier.sh` | Operator-run lane (like `fetch-boot-assets.sh`): pins `google/gemma-3-270m-it` revision `ac82b4e820549b854eebf28ce6dedaf9fdfa17b3` + byte counts; venv with pinned `coremltools==9.0` + `sentencepiece==0.2.2`; float16 → 4-bit palettization; emits `GemmaClassifier.mlmodelc`, `gemma-vocab.json`, `tokenizer-test-vectors.json`, `model-manifest.json` into `Resources/App/ThirdParty/gemma-classifier/` (git-ignored); prints input SHA-256s for back-pinning |
| `Tests/PXEServiceKitTests/GemmaEvidenceClassifierTests.swift` | 15 model-free tests (prompt bounds/determinism, decoder strictness, validator rules, tokenizer vectors, locator hash verification + fail-closed paths, pipeline with stub engine + load/unload accounting, absent-model nil) |

### Modified files

- `Package.swift` / `project.yml` — `CoreML` linked into PXEServiceKit.
- `THIRD_PARTY_NOTICES.md` — Gemma 3 270M entry (license terms, conversion provenance).
- `.gitignore` — `Resources/App/ThirdParty/gemma-classifier/` (generated payload never committed).

## Key contracts (do not rediscover)

- **Prompt budget**: instruction + hand-rolled JSON (critical parser facts first:
  volumeLabel, filename, elTorito, efiFiles) capped at 640 chars (~50–150 tokens).
  JSONEncoder key order is NOT stable on SDK 27 — the prompt is hand-serialized.
- **Payload layout**: `ThirdParty/gemma-classifier/{GemmaClassifier.mlmodelc, gemma-vocab.json, tokenizer-test-vectors.json, model-manifest.json}`.
  The locator verifies the vocab file SHA-256 and the model directory
  **tree-manifest SHA-256** (canonical `DIR<TAB>/`, `FILE<TAB><size><sha256>`,
  rows sorted by UTF-8 bytes, symlinks rejected) against `model-manifest.json`.
  Absent manifest/directory → `nil` (deterministic-only tier). Mismatch →
  `integrityFailed` (fail-closed).
- **Model I/O**: coremltools stateful LLM convention — `inputIds` (int32
  `[1,N]`), optional `causalMask` (float32 `[1,1,N]`), output `logits`
  (`[1,1,V]` or `[1,seq,V]`; float16/float32/double handled).
- **Tokenizer**: vocab JSON `{schemaVersion:1, unkId, bosId, eosId, pieces:[{id,piece,score}]}`.
  Encode = whitespace collapse → space→`▁` → dummy prefix → byte-level Viterbi
  over piece scores with `<0xXX>` byte-fallback. ASCII-only conformance vectors
  are emitted by the conversion script for the app test suite when the model lands.
- **Validation never bypasses the rules**: unsafe kernel arguments are dropped,
  bootModes are intersected with parser firmware facts, confidence is clamped.

## Verification

- `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer swift test --filter 'GemmaEvidenceClassifierTests'` — 15/15.
- Extractor regression (`ISOEvidenceBundleExtractorTests`) green.
- `./Scripts/build-local-helper-installer.sh` — completed; CoreML linkage validated in the Xcode lane
  (package `PXEStudio-local-helper-0.1.0-1-20260816T070414Z.pkg`, app CDHash `9c3979dd…`).
- Full-suite failures at this commit are the pre-existing flip-era set
  (production composition ×2, capture parse, plist ProgramArguments, mount
  timing) — none in this unit.

## Human gates / follow-ups

1. ~~**HF/Gemma setup (operator, browser)**: accept the Gemma license at
   `https://huggingface.co/google/gemma-3-270m-it`, create a read token
   (`https://huggingface.co/settings/tokens`), `export HF_TOKEN=...` in the
   operator's own shell. Then run `./Scripts/convert-gemma-classifier.sh`
   (operator-run lane). After the first run, back-pin the printed SHA-256s
   into the script's `PINNED_INPUT_SHA256_*` variables.~~ **COMPLETED — see
   `changes/2026-08-16_G_GemmaModelLanded.md`**: the lane ran end-to-end and the
   payload landed (129 MiB mlmodelc + vocab + vectors + manifest). Note: the
   checkpoint SHA-256s are recorded in `model-manifest.json` `provenance.inputs`;
   the script has no `PINNED_INPUT_SHA256_*` variables yet (optional hardening).
2. **Model landing integration** (next unit): the Gemma enrichment plugs into the
   admission's mounted-evidence classification seam
   (`ManagedLibrary.classifySourceObservationWithMountedEvidence`) and the
   tokenizer conformance vectors get a Swift-side test against the landed
   `tokenizer-test-vectors.json`.

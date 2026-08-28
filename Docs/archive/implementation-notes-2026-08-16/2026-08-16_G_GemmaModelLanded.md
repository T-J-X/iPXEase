# Change Phase G — Gemma 3 270M Core ML payload landed (conversion lane unblocked)

- Commit: `0ba43e5` — `fix(script): add int/float/bool op overrides that fold 1-element constants numpy 2 refuses to scalar-convert` (last of a 12-commit fix chain, `5f115dc`…`0ba43e5`)
- Date: 2026-08-16
- Program: PXEase in-app architecture (design 13d, spec 13c/13d)
- Preceded by: `c36fde0` (Phase A-NEXT — on-device Gemma evidence classifier wrapper + conversion lane)

## What shipped

The operator lane `Scripts/convert-gemma-classifier.sh` now completes end-to-end. The
pinned checkpoint `google/gemma-3-270m-it` @ `ac82b4e820549b854eebf28ce6dedaf9fdfa17b3`
converted (float16 → 4-bit uniform palettization, macOS 14 target) and the payload was
bundled at `Resources/App/ThirdParty/gemma-classifier/` (git-ignored, 143 MB):

| Component | Facts |
|---|---|
| `GemmaClassifier.mlmodelc` | 132208 KiB; input `inputIds` int32 `[1, 1–1024]` → `logits`; 3476 ops converted, 243 palettized |
| `gemma-vocab.json` | `schemaVersion:1`, `unkId:3`, `bosId:2`, `eosId:1`, 262144 pieces, SHA-256 `d40d30fb…` |
| `tokenizer-test-vectors.json` | 9 encode + 9 decode pairs (incl. empty-string round trip), SHA-256 `45275c7e…` |
| `model-manifest.json` | canonical tree-manifest SHA-256 `ef6bf3d3…` + component hashes + input provenance (all 7 checkpoint files, sizeBytes + SHA-256) |

The conversion was unblocked by the override chain against coremltools 8.2's PyTorch
frontend (each commit is one operator-visible failure mode):

| Group | Commits | What |
|---|---|---|
| Environment / trace | `5f115dc`, `a57ebe7`, `0342a5e`, `db73c68` | venv deps; robust trace + palettized export; force `attn_implementation="eager"` (SDPA off); explicit `position_ids` + int32 shape cast in `new_ones` |
| MIL op overrides | `76cc91e`/`d05644f` (`diff`), `6d3056e`/`d05644f` (`new_ones`) | `aten::diff` (Gemma 3 position IDs) and `aten::new_ones` converters |
| Mask bitwise ops | `9e95df5` → `ce210c2` → `5a59e98` → `4dabcae` → `b2e1956` | `and`/`or` (incl. `__and__`/`__or__`/`bitwise_*` aliases) registered via `_TORCH_OPS_REGISTRY` injection, mapped to the stripped keys coremltools resolves |
| Scalar casts | `0ba43e5` | `int`/`float`/`bool` overrides folding 1-element constants (this phase's final fix) |

## Key contracts (do not rediscover)

- **NumPy 2 strictness**: coremltools' builtin `_cast` folds constants with
  `dtype(x.val)`; NumPy ≥ 2 raises `TypeError: only 0-dimensional arrays can be
  converted to Python scalars` for any ndim > 0. The `int`/`float`/`bool` overrides
  fold constant inputs to their scalar (`arr.item()`, first element for ndim > 0 —
  traced scalar conversions are always 0-d or 1-element) and keep `mb.cast` for
  runtime inputs, mirroring the builtin fallback. Non-constant inputs were already
  guarded by the builtin; the crash is exclusively the constant path.
- **Where the `int` op comes from**: torch 2.13's tracer constant-folds `int(tensor)`
  in plain traced code, but `aten::Int` nodes fed by constant 1-element tensors
  survive in the traced mask construction (`masking_utils` helpers). The registry
  key is `"int"` — `sanitize_op_kind` strips `aten::`/`prim::` and lowercases.
  This is version-agnostic: registry injection, not transformers monkeypatching.
- **Working environment matrix**: numpy 2.4.6 / torch 2.13.0 / coremltools 8.2 /
  sentencepiece 0.2.2. Torch 2.13 prints "not tested with coremltools" — benign.
  TracerWarnings at `masking_utils.py:603/857` (torch.tensor constants, tensor→bool
  in `if batch_size != position_ids.shape[0]:`) are benign; the mask values are
  trace-time constants by design.
- **Manifest is the runtime contract**: `components.classifier.treeManifestSHA256`
  must equal `GemmaModelLocator.treeManifestSHA256(of: mlmodelc)` — the canonical
  `DIR<TAB>/` / `FILE<TAB><size><sha256>` manifest (sorted by UTF-8 bytes, symlinks
  rejected); vocab + test-vector SHA-256s must match. Any mismatch → `integrityFailed`
  (fail-closed), enforced at `GemmaEvidenceClassifier.swift:394-416`.
- **Tests are payload-agnostic**: `GemmaEvidenceClassifierTests` builds synthetic
  payloads in temp dirs with an explicit `resourceRoot`; the landed repo payload
  does not alter test behavior (15/15 model-free tests stand).

## Verification

- **Operator lane run** (the operator's machine, HF token in their own shell):
  downloads (536 MB safetensors), trace, conversion 3475/3476 ops → 100%, MIL
  default + backend pipelines, palettization 243/243 ops, `coremlcompiler`,
  "Conversion and packaging complete!", payload bundled (129 MB).
- **Standalone repro of the final fix** (scratch venv, numpy 2.4.6 / torch 2.13.0 /
  coremltools 8.2): a `torch.jit.script`'d module leaving `aten::Int(constant (1,))`
  reproduced the exact operator traceback (`ops.py:2969 _int` → `ops.py:2951 _cast`
  → same TypeError) unpatched; with the script's override block extracted verbatim:
  `CONVERT OK`; numeric check — prediction `[[3,4,5]]` = `x + 2`, fold is
  semantically correct.
- **On-disk self-consistency** (post-landing): `canonical_tree_manifest` recomputed
  over the bundled `GemmaClassifier.mlmodelc` matches the manifest's
  `treeManifestSHA256`; vocab and test-vector SHA-256s match; 262144 pieces; 9
  vector pairs.

## Human gates / follow-ups

1. **Admission enrichment seam (the last wiring)**: merge the validated verdict into
   the card's classification at
   `ManagedLibrary.classifySourceObservationWithMountedEvidence`.
2. **Swift-side tokenizer conformance**: add a test running the landed
   `tokenizer-test-vectors.json` encode/decode pairs through `GemmaTokenizer`.
3. **Back-pin input hashes (optional hardening)**: the checkpoint SHA-256s currently
   live only in `model-manifest.json` `provenance.inputs`; the script has no
   `PINNED_INPUT_SHA256_*` fail-fast variables yet.
4. **Live gate**: first app install with the payload — the locator verifies the
   bundled model at admission (operator live check).
5. **`Scripts/gemma-coreml-converter.py` is the committed lane** (refactor `3b89608`
   split the converter out of the bash heredoc). The first refactor draft regressed the
   13d contract (vocab without `schemaVersion`/`unkId`/`bosId`/`eosId`, no test
   vectors, non-canonical manifest schema, writes bypassing `$work_dir`); restored to
   be byte-identical to the payload-producing heredoc. The `.sh` tail dittos
   vocab/vectors/manifest from `$work_dir` — the converter must keep writing them
   there, not into the runtime root.

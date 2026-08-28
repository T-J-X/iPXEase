# Change Phase H — Gemma admission enrichment seam + tokenizer conformance fix

- Commits: `333b8a5` (tokenizer BPE fix + prompt alignment + cancellation + model identity),
  `07fb1cf` (enrichment seam + merge engine + cache), `28e71fb` (test suites), `e0feeaf` (docs)
- Date: 2026-08-16
- Program: PXEase in-app architecture (design 13c/13d)
- Preceded by: `0ba43e5`/`958f00d` (phase G — payload landed, converter restored)

## What shipped

1. **Admission enrichment seam** — `ManagedLibrary.classifySourceObservationWithMountedEvidence`
   now runs the on-device classifier over the deterministic evidence bundle and merges the
   validated verdict into the `ISOClassification`:
   - New `GemmaVerdictEnrichment` (PXEServiceKit) — the host merge engine. Deterministic
     stays the authority: the model can only fill fields the deterministic tier left
     unresolved (family/architecture from `.unknown`, nil `kernelArguments`, nil
     `recommendation`), and only above the `0.45` confidence floor; `observedFirmware`
     unions parser-backed boot modes; firmware/recipe/qualification fields are never
     touched. PXECore↔service type bridges (family incl. Windows 10/11 edition
     disambiguation, architecture, firmware).
   - Injectability: `ManagedLibrary(root:classifier:mounter:gemmaClassifier:)` —
     `CoreMLGemmaEvidenceClassifier()` by default; absent payload, extraction failure,
     classifier failure, or a below-threshold verdict all leave the deterministic
     classification untouched (enrichment can never fail admission).
2. **Tokenizer conformance fix (the model is BPE, not unigram)** — the conformance
   vectors test exposed that `GemmaTokenizer` implemented a unigram Viterbi, which does
   not reproduce the bundled sentencepiece model's encoding. Investigation against the
   real `tokenizer.model` (verified via the operator's HF token, never logged):
   - `model_type=2` (BPE), `byte_fallback=true`, `split_digits=true`,
     `add_dummy_prefix=false`, `remove_extra_whitespaces=false`, `identity` normalizer.
   - The landed vocab's scores are id-derived placeholders; BPE uses only merge
     **priority** (piece order), which the placeholders preserve.
   - `encode` is now a faithful port of `bpe_model.cc` `SampleEncode(alpha=0)`: spaces →
     `▁` without collapsing or a dummy prefix, one symbol per Unicode character, digits
     frozen (split_digits), adjacent pieces merge by descending score (ties: smaller left
     index), unknown characters fall back to `<0xXX>` byte pieces. The port was validated
     9/9 against the conformance vectors and matches the real model on edge cases
     (`\n`/`\t` kept raw, multi-space `▁▁` pieces, digit strings, literal `▁`).
3. **Bounded enrichment cache** — new `GemmaEnrichmentCache` (State dir, capacity 64,
   LRU, atomic writes). Keyed by the evidence-bundle fingerprint + scanner/prompt/policy
   version constants + the payload's tree-manifest digest (`GemmaEvidenceClassifying.modelIdentity`,
   nil disables caching). Same ISO + same model → verdict reused; model swap or schema
   change invalidates naturally. Advisory: corruption/absence degrades to re-running.
4. **Generation cancellation** — the token loop checks `Task.isCancelled` between steps.
5. **Prompt/schema alignment** — the prompt instruction listed the removed
   `kernelCandidate/initrdCandidate` string fields; now instructs `bootArtifacts{kernelCandidateIndex,initrdCandidateIndices}`
   and the current output field set, within the 640-char budget.

## Trust-boundary audit (external review checklist → status)

| Review item | Status |
|---|---|
| AI cannot assign deterministic provenance | Already satisfied — `FieldProvenance` is host-populated only ("never decodable from model output"); the verdict has no provenance field. |
| No free-form kernel/initrd paths | Already satisfied — `GemmaBootArtifacts` uses candidate indices only; `resolvedKernelCandidate`/`resolvedInitrdCandidates` bounds-check. |
| `requiresUserReview` host-computed | Already satisfied — computed property, not decoded. |
| Evidence via scanner IDs | Already satisfied — `evidenceIDs` stripped against `bundle.validEvidenceIDs`. |
| Index/confidence validation | Already satisfied — validator rejects out-of-range/duplicate indices and non-finite/out-of-range confidence. |
| Capability-specific thresholds | Already satisfied — `GemmaConfidenceTier.threshold(for:)` (subtitle 0.75 / distro 0.85 / profile 0.90 / artifact pair 0.95). |
| Cache envelope versions | Already satisfied — envelope carries schema/scanner/prompt/policy/model/id/hash/fingerprint. |
| Bounded remediation | Already satisfied — enum actions with derived user-facing descriptions (`reviewSecureBootCompatibility`, not "disable shim"). |
| Hostile-input boundary | Already satisfied — `<UNTRUSTED_ISO_EVIDENCE>` isolation + adversarial suites. |
| Production inference controls | Partially new — cancellation added; token budget (`maximumNewTokens`) existed. |
| Enrichment cache (real store) | NEW — `GemmaEnrichmentCache` above. |
| Feedback dataset capture | Not implemented — needs UI call sites (user corrections / boot outcome); deferred. |
| Real-model benchmark gate | Deferred to the operator's live gate — needs latency/memory/ANE measurements on-device. |

## Verification

- `GemmaEvidenceClassifierTests` + `GemmaVerdictEnrichmentTests` +
  `SourceObservationMountedClassificationTests`: **39/39 pass**, including the payload
  conformance vectors test and the seam/cache integration tests (a repeated admission of
  the same ISO hits the cache — the model is invoked once).
- Real-model cross-check: the Python port of the Swift tokenizer matches SPM 0.2.2 loaded
  with the actual `tokenizer.model` on all 9 vectors and edge cases.
- Full test suite: the only failures are the documented pre-existing set
  (HelperLifecycleTests owner-machinery, MiniTFTP bind-timing known issue,
  ProductionComposition*, LocalHelperPackaging, QualificationCaptureLaunch) — verified
  identical on the pristine tree.

## Human gates / follow-ups

1. **Live gate** (operator): install the rebuilt candidate; first real admission with the
   payload exercises locator verification + the enrichment seam + the cache. Acceptance
   measurements to record: cold/warm inference latency, peak resident memory, ANE/GPU/CPU
   placement, invalid-output rate, abstention accuracy, deterministic conflicts.
2. **FunctionGemma assessment**: the external recommendation (FunctionGemma 270M) is a
   different checkpoint; the landed Gemma 3 270M IT already implements the recommended
   architecture (evidence bundle → model → deterministic validation). Switching models
   only makes sense after the live benchmark shows a capability gap — the lane pins
   `google/gemma-3-270m-it` and the verdict schema is model-agnostic.
3. **Feedback dataset** (medium): capture ISO fingerprint + scanner evidence + verdict +
   profile actually selected + boot outcome locally (opt-in before any future export).
4. **D3 (legacy cleanup)** remains: delete `claimManagementOwner` +
   `ManagementOwnerPolicy`, peer-pair validation, `_pxestudio` identity/install contract,
   sealed-root machinery; onboarding gates → skippable + add-ISO first-class.

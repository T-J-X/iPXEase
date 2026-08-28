# Change Phase G — Gemma On-Device Intelligence Engine (Hardened Trust Boundaries)

- Commit: `a84b5e6`
- Date: 2026-08-16
- Program: PXEase in-app architecture; deploy an optimized, quantized `google/gemma-3-270m-it` on-device, targeting Core ML and Apple Neural Engine acceleration where supported, with Apple Silicon CPU/GPU fallback determined by profiling.

## Trust-Boundary Hardening & Security Guarantees

1. **AI Cannot Assign Deterministic Provenance**:
   - `FieldAuthority.deterministic` is assigned exclusively by the PXEase host merge engine.
   - Decoded model JSON is structurally prohibited from specifying field provenance or claiming deterministic authority; all model inferences are strictly `.advisory`.

2. **Structural Elimination of Hallucinated Paths**:
   - Removed `kernelCandidate: String?` and `initrdCandidate: String?` from the model verdict.
   - Model outputs `bootArtifacts: GemmaBootArtifacts` containing candidate indices (`kernelCandidateIndex: Int?`, `initrdCandidateIndices: [Int]`) which are checked against `0..<bundle.kernelCandidates.count` and `0..<bundle.initrdCandidates.count`.
   - Host resolves indices back to validated filesystem paths. Out-of-bounds, negative, or duplicate indices are dropped.

3. **Host-Controlled `requiresUserReview`**:
   - Removed model decoding for `requiresUserReview`.
   - Host computes `requiresUserReview` based on capability thresholds, ambiguity, and distro detection facts.

4. **Grounded Inference via Scanner Evidence IDs**:
   - `ISOEvidenceBundle` computes `validEvidenceIDs: Set<String>` from scanner facts (`ev_volume_label`, `ev_filename`, `ev_eltorito_*`, `ev_efi_*`, `ev_file_*`, `ev_kernel_*`, `ev_initrd_*`, `ev_str_*`).
   - Gemma outputs `evidenceIDs: [String]`.
   - Validator strips any evidence ID not present in `validEvidenceIDs`.

5. **Strict Finite Confidence Bounds & Capability-Specific Thresholds**:
   - Rejects non-finite (`NaN`, `Inf`) or out-of-range confidence values.
   - Capability-specific thresholds:
     - Subtitle / Icon: `≥ 0.75`
     - Distro / Lineage / Edition: `≥ 0.85`
     - Recommended Boot Profile: `≥ 0.90`
     - Boot Artifact Pair (Kernel/Initrd): `≥ 0.95`

6. **Full Cache Envelope Structural Fingerprint**:
   - `GemmaEnrichmentEnvelope` stores `schemaVersion`, `scannerSchemaVersion`, `promptVersion`, `policyVersion`, `modelIdentifier`, `modelVersion`, `modelSHA256`, `isoFingerprint`, `generatedAt`, and `verdict`.

7. **Bounded Remediation Actions**:
   - `GemmaRemediationAction` maps to operations PXEase understands (`verifyHTTPRootfsURL`, `compareFedoraAtomicProfile`, `increaseInitrdTimeout`, `reviewSecureBootCompatibility`, `forceTextInstallerMode`, `switchTransportToHTTP`, `switchTransportToTFTP`, `selectAlternativeKernelPair`, `addNomodesetKernelArg`, `verifyClientArchitectureMatch`).
   - User-facing descriptions are derived from the typed enum, not model prose.

8. **Hostile-Input Testing & Adversarial Isolation**:
   - Prompt isolates metadata inside `<UNTRUSTED_ISO_EVIDENCE>` tags.
   - Verified by unit tests covering prompt injection in labels, out-of-bounds indices, fake evidence IDs, and malformed confidence values.

## Verification

- `GemmaEvidenceClassifierTests` (20/20 passed, including adversarial suites).
- Ready for offline model conversion and Apple Silicon hardware benchmark gate.

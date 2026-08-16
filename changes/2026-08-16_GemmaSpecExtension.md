# Change Phase G — Gemma On-Device Intelligence Engine (Complete Specification)

- Commit: `a7fc10e` (and extensions)
- Date: 2026-08-16
- Program: PXEase in-app architecture; deploy an optimized, quantized `google/gemma-3-270m-it` as an entirely offline ISO enrichment and troubleshooting engine, targeting Core ML / Apple Neural Engine acceleration where supported, with appropriate Apple Silicon compute fallback determined by profiling.

## Core Non-Negotiable Invariants

1. **Deterministic Authority & Zero-AI-Dependency Fallback**:
   - PXEase retains 100% full functionality when the intelligence engine is unavailable, disabled, incompatible, loading, or produces invalid output.
   - The data flow is:
     ```
                     Scanner
                        │
               ┌────────┴─────────┐
               │                  │
               ▼                  ▼
      Deterministic result   Gemma enrichment
               │                  │
               └────────┬─────────┘
                        ▼
                       UI
     ```
2. **AI Proposes Only**:
   - AI output must never directly configure DHCP, modify disks, determine cryptographic trust, execute arbitrary commands, bypass profile validation, or emit unrestricted executable iPXE.
3. **Structured & Constrained Outputs**:
   - AI enrichment uses a constrained typed schema containing suggestions, confidence, and supporting evidence rather than unrestricted prose.

---

## 12 Core Architecture & Semantic Capabilities

### 1. Kernel/Initrd Candidate Pair Selection by Index (`GemmaBootArtifacts`)
- Scanner supplies deterministic candidate lists (`kernelCandidates`, `initrdCandidates`).
- Gemma selects candidate indices (`kernelCandidateIndex`, `initrdCandidateIndices`), never inventing arbitrary paths.
- Resolves hallucinated paths out of existence structurally.

### 2. Inference Evidence Attribution (`GemmaInferenceEvidence`)
- Every AI conclusion carries supporting evidence markers:
  - `source`: `"treeinfo"`, `"volumeLabel"`, `"grub.cfg"`, `"filesystemMarker"`, `"wimMetadata"`.
  - `value`: `"Fedora"`, `"Bazzite"`, `"ostree"`, `"IoTEnterpriseS"`.
- Inspector displays: *"Fedora Atomic — 97% confidence · Inferred from Bazzite volume label, Fedora metadata, and OSTree markers."*

### 3. Explicit `unknown` & Safe Abstention (`GemmaDecision<T>`)
- Tri-state decision wrapper: `.suggestion(T, confidence:)`, `.ambiguous([T], confidence:)`, `.unknown`.
- Rewards the model for returning `unknown` on insufficient evidence rather than guessing.

### 4. Central Confidence Gating Policy (`GemmaConfidenceTier`)
- **0.90 – 1.00 (High confidence)**: Show normally as AI-enriched metadata.
- **0.75 – 0.89 (Probable)**: Show as "Suggested".
- **0.50 – 0.74 (Ambiguous)**: Surface alternatives / require user review.
- **< 0.50 (Below threshold)**: Do not auto-apply; display "Possible match" or "Unknown".
- Strict thresholds for boot profiles; tolerant thresholds for display subtitles.

### 5. Model Failure Fallback
- Complete decoupling ensuring network booting, publishing, and library operations work flawlessly without the model.

### 6. Bounded Remediation Candidate Ranking (`GemmaRankedRemediation`)
- Bounded remediation enum understood natively by PXEase:
  `verifyHTTPRootfsURL`, `compareFedoraAtomicProfile`, `increaseInitrdTimeout`, `disableSecureBootShim`, `forceTextInstallerMode`, `switchTransportToHTTP`, `switchTransportToTFTP`, `selectAlternativeKernelPair`, `addNomodesetKernelArg`, `verifyClientArchitectureMatch`.

### 7. Secure-Boot Compatibility Explanation
- Explains verified signature/shim facts (shim present, signed EFI loader, Microsoft CA signer) in plain English without deciding trust.

### 8. Client Compatibility Explanation
- Explains architecture and firmware mismatches (e.g. *"This ARM64 image cannot boot on this x86-64 client"* or *"UEFI-only image requested by BIOS client"*).

### 9. Windows WIM Semantic Enrichment
- Converts raw WIM metadata (Index 1: `IoTEnterpriseS`, build `10.0.19044`, arch `9`, `en-GB`) into rich representation: *"Windows 10 IoT Enterprise LTSC 2021 · x86-64 · English (UK)"*.

### 10. Semantic Duplicate & Relationship Grouping
- Groups related ISOs, variants, editions, and revisions (e.g. `Ubuntu 26.04 Desktop` / `26.04.1` / `Server`, `Bazzite KDE` / `GNOME` / `NVIDIA`).

### 11. Successful-Boot Feedback Dataset Capture (`GemmaBootFeedbackRecord`)
- Captures `(ISO fingerprint, scanner evidence, Gemma output, recommended profile, user-selected profile, boot stage reached, outcome)` for future fine-tuning and evaluation.

### 12. Enrichment Caching & Schema Versioning (`GemmaEnrichmentEnvelope`)
- Caches enrichment against `(ISO SHA-256 / structural fingerprint + scanner schema + model version + prompt version)`.
- Prevents redundant inference on unchanged ISOs and gracefully invalidates across version bumps.

---

## Data Models

- `Sources/PXECore/GemmaEvidenceVerdictModels.swift`:
  - `GemmaEvidenceVerdict`
  - `GemmaFailureVerdict`
  - `GemmaDecision<T>`
  - `GemmaConfidenceTier`
  - `GemmaInferenceEvidence`
  - `GemmaBootArtifacts`
  - `GemmaRankedRemediation`
  - `GemmaRemediationAction`
  - `GemmaBootStage`
  - `GemmaDeploymentStyle`
  - `GemmaBootFramework`
  - `GemmaTransportPreference`
  - `GemmaIconSuggestion`
  - `GemmaProfileCompatibility`
  - `GemmaEnrichmentEnvelope`
  - `GemmaBootFeedbackRecord`
  - `FieldProvenance`
  - `FieldAuthority`

## Verification

- `GemmaEvidenceClassifierTests` (18/18 passed).
- Conversion script `./Scripts/convert-gemma-classifier.sh` ready for offline weights.

# Change Phase G — Gemma evidence spec extension (full ISO-intelligence contract)

- Commit: (this phase — see git log)
- Date: 2026-08-16
- Program: PXEase in-app architecture; the operator's non-negotiable
  ISO-intelligence spec (OS/edition recognition, lineage, boot frameworks,
  kernel/initrd candidates, transport preference, icon, metadata, failure
  interpretation) implemented behind design 13c/13d boundaries.

## What shipped

The verdict schema now covers the full intelligence contract, while the
boundaries stay non-negotiable: **Gemma proposes, the policy engine decides**.
Kernel arguments are filtered through `IPXEScriptRenderer.isSafeKernelArgument`,
boot modes are intersected with the parser's El Torito/EFI facts, and
suggested kernel/initrd paths must exist in the extractor's own deterministic
candidate lists (re-verified again at serve time). No DHCP, signing, disk,
script-writing, or boot decisions touch the model.

## Files

- `Sources/PXECore/GemmaEvidenceVerdictModels.swift` —
  - `GemmaEvidenceVerdict` extended: lineage, vendor, editionHints,
    bootFramework (archISO/casper/dracut/anaconda/debianInstaller/liveOS/
    ostree/wimboot/winPE/grubChainload/systemdBoot/memdisk), kernelCandidate/
    initrdCandidate, transportPreference (tftpSuitable/httpRecommended/
    httpRequired/nfsLikely/isoLoopback/wimbootRequired), iconSuggestion
    (enum; the app picks the bundled asset), subtitle, profileCompatibility
    (high/partial/none) + recommendedProfile + profileDifferences,
    explanation; `deploymentStyle` gained rescue/diagnostic.
  - Tolerant wire decode: family/architecture/bootModes/confidence stay
    strict; every enrichment defaults when the model omits it.
  - `GemmaFailureVerdict` (failureClass, probableCause, suggestion,
    confidence, explanation) for the boot-failure interpretation tier.
- `Sources/PXECore/ISOEvidenceBundleModels.swift` — kernel/initrd candidate
  lists (deterministic scan output; default [] keeps old records decodable).
- `Sources/PXEServiceKit/ISOEvidenceBundleExtractor.swift` — bounded
  kernel/initrd candidate collection during the directory walk (≤ 8 each;
  vmlinuz*/kernel*/bzimage* and initrd*/initramfs*).
- `Sources/PXEServiceKit/GemmaEvidenceClassifier.swift` —
  - the prompt now requests the full spec and carries the candidate lists,
  - the validator drops kernel/initrd candidates that are not in the
    bundle's own lists + caps all new text fields,
  - `GemmaFailureInterpreter`: bounded failure-evidence prompt (stage
    reached, error descriptions, kernel/initrd output excerpts, profile) +
    capped verdict decoding.
- `Tests/PXEServiceKitTests/GemmaEvidenceClassifierTests.swift` — minimal +
  full-spec decode tolerance, candidate-existence validation, failure
  interpreter bounds (4 new/updated tests).

## Still gated on the model payload

The wrapper was always inert without the model: your HF license/token step →
`./Scripts/convert-gemma-classifier.sh` lands the `.mlmodelc` and the tier
goes live through the existing seams (no further code changes needed). The
admission enrichment seam (merge the validated verdict into the card's
classification) is the next wiring step when the payload exists.

## Verification

- Focused suites green (Gemma evidence classifier, extractor, mini-TFTP ×3).
- Full suite: only the pre-existing flip-era failures + the documented
  beta-loopback known issue.

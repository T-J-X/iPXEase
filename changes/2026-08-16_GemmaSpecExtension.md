# Change Phase G — Gemma ISO-Intelligence & Troubleshooting Engine

- Commit: `98fafeb` (and extensions)
- Date: 2026-08-16
- Program: PXEase in-app architecture; on-device Gemma-class (~270M–600M CoreML Q4) model serving as an ISO intelligence and enrichment engine behind deterministic parsers.

## Scope & Non-Negotiable Invariants

- **Gemma proposes, the policy engine decides**:
  - The model interprets evidence, normalizes messy metadata, suggests profiles, and explains failures in plain English.
  - It NEVER determines cryptographic validity, configures DHCP, executes shell commands, writes arbitrary scripts, or bypasses security rules.
  - Kernel arguments are filtered through `IPXEScriptRenderer.isSafeKernelArgument`.
  - Boot modes are intersected with the parser's El Torito/EFI facts.
  - Suggested kernel/initrd paths must exist in the extractor's deterministic candidate lists.

## 25 Native Intelligence Capabilities

1. **Intelligent ISO Identification**: `osFamily`, `distribution`, `lineage`, `edition`, `architecture`, `imageType`, `confidence`.
2. **OS Naming Normalization**: Normalizes `amd64`/`x86_64`/`Intel 64` and messy Windows/Linux edition strings into clean structured representations.
3. **Firmware Classification & Grouping**: BIOS, UEFI x64, Dual BIOS/UEFI, UEFI ARM64, Legacy BIOS.
4. **Boot Technology Classification**: `archISO`, `casper`, `dracut`, `anaconda`, `debianInstaller`, `liveOS`, `ostree`, `wimboot`, `winPE`, `grubChainload`, `systemdBoot`, `memdisk`.
5. **Kernel & Initrd Discovery**: Pinpoints likely kernel/initrd pairs from scanner candidates.
6. **Installation Type Detection**: Live desktop, graphical installer, text installer, netboot, rescue, diagnostic utility.
7. **Menu Metadata Generation**: Automatic clean display names, subtitles, vendor, and category tags.
8. **Icon Suggestion**: Returns an enum (`ubuntu`, `debian`, `arch`, `fedora`, `windows`, `freebsd`, `rescue`, `diagnostics`); app chooses bundled asset.
9. **Distro Ancestry & Profile Inheritance**: Maps derivative distros to upstream bases (e.g. CachyOS/EndeavourOS -> Arch, Nobara/Bazzite -> Fedora Atomic).
10. **Unknown Distro Generalization**: Uses evidence tokens to suggest compatible boot profiles for uncataloged ISOs.
11. **Boot-Profile Recommendations**: Suggests validated kernel arguments and boot configurations.
12. **Transport Preference**: Flags when HTTP boot is required or recommended over TFTP.
13. **Windows Structure Detection**: Distinguishes WIMBoot, WinPE, and installer structures.
14. **Windows Image Metadata Normalization**: Clean edition and build display.
15. **Secure Boot Guidance**: Translates signature evidence into plain-English guidance.
16. **Platform Compatibility Warnings**: Flags architecture mismatches (e.g. ARM64 vs x86_64).
17. **Profile Compatibility Scoring**: Computes match confidence and flags differences.
18. **Continuous Improvement**: Evaluation loops from user corrections.
19. **Failure Log Interpretation**: Maps console outputs (e.g. dracut-initqueue timeout) into root-cause suggestions.
20. **Natural-Language Explanations**: Plain-English summaries of boot requirements and errors.
21. **Duplicate & Variant Detection**: Groups releases and editions cleanly.
22. **Smart Library Organization**: Automatic taxonomic folder hierarchies.
23. **Purpose Classification**: OS installer, live environment, recovery, cloning, diagnostics.
24. **Early Incompatibility Detection**: Rejects doomed boot configurations early.
25. **Native ISO Card Generation**: Rich visual cards combining type, firmware, boot system, transport, and confidence.

## Files

- `Sources/PXECore/GemmaEvidenceVerdictModels.swift`: `GemmaEvidenceVerdict`, `GemmaFailureVerdict`, `GemmaBootFramework`, `GemmaTransportPreference`, `GemmaIconSuggestion`, `GemmaDeploymentStyle`, `GemmaProfileCompatibility`.
- `Sources/PXECore/ISOEvidenceBundleModels.swift`: Deterministic scanner evidence bundle carrying candidate kernel/initrd lists.
- `Sources/PXEServiceKit/ISOEvidenceBundleExtractor.swift`: Directory walk candidate collector (≤ 8 each; `vmlinuz*`, `initrd*`).
- `Sources/PXEServiceKit/GemmaEvidenceClassifier.swift`: Prompt builder, CoreML model executor, candidate existence validator, and failure interpreter.
- `Tests/PXEServiceKitTests/GemmaEvidenceClassifierTests.swift`: Unit tests covering prompt generation, output decoding, safety validation, and fallback behavior.

## Verification

- `GemmaEvidenceClassifierTests` passed (18/18).
- Ready for offline weight conversion via `./Scripts/convert-gemma-classifier.sh`.

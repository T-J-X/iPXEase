# Change Phase G — Gemma On-Device Intelligence Engine

- Commit: `98fafeb` (and extensions)
- Date: 2026-08-16
- Program: PXEase in-app architecture; deploy an optimized, quantized `google/gemma-3-270m-it` as an entirely offline ISO enrichment and troubleshooting engine, targeting Core ML / Apple Neural Engine acceleration where supported, with appropriate Apple Silicon compute fallback determined by profiling.

## Scope & Invariants

- **Model Role**: Enriches deterministic scanner evidence by suggesting:
  - normalized OS/product metadata;
  - distribution and distro lineage;
  - edition and variant;
  - architecture normalization;
  - image purpose (installer, live environment, server installer, rescue environment, diagnostic image, firmware utility, hypervisor, firewall/appliance, WinPE, network installer);
  - boot framework (`casper`, `dracut`, `archISO`, `anaconda`, `debianInstaller`, `liveOS`, `ostree`, `wimboot`, `winPE`, `grubChainload`, `systemdBoot`, `memdisk`);
  - compatibility with existing PXEase boot-profile families;
  - kernel/initrd pairs selected only from scanner-provided candidates;
  - advisory boot/transport/profile hints;
  - structured boot-failure classification;
  - plain-English classification and troubleshooting explanations.

- **Unknown Media Enrichment**: May infer similarity between previously unseen media and known PXEase boot-profile families from deterministic evidence, always with confidence and evidence attribution.

- **Strict Invariant**: The model **proposes only**. The deterministic policy engine remains authoritative and verifies:
  - file existence and paths;
  - firmware/architecture compatibility;
  - boot-profile constraints;
  - allowed kernel arguments (`IPXEScriptRenderer.isSafeKernelArgument`);
  - network configuration;
  - cryptographic/signature state;
  - disk/install operations.

- **No AI Authority**: AI output must never directly configure DHCP, modify disks, determine cryptographic trust, execute arbitrary commands, bypass profile validation, or emit unrestricted executable iPXE.

- **Structured Output**: AI enrichment uses a constrained typed schema containing suggestion, confidence, and supporting evidence rather than unrestricted prose wherever practical.

- **Field Provenance Tracking**: Every field internally carries its provenance and authority:
  ```
  architecture = x86_64        (source: PE_HEADER, authority: deterministic)
  distribution = Bazzite       (source: GEMMA_ENRICHMENT, confidence: 0.98)
  firmware = UEFI              (source: EL_TORITO_EFI_ENTRY, authority: deterministic)
  lineage = Fedora Atomic      (source: GEMMA_ENRICHMENT, confidence: 0.96)
  ```

## 7 Core Capability Scopes

1. **Metadata Normalization**:
   - `Win10_IoTEnt_LTSC21_x64.iso` -> Windows 10, IoT Enterprise LTSC 2021, x86-64, Installer.
   - `bazzite-gnome-nvidia-open-stable.iso` -> Bazzite, Fedora Atomic, GNOME, NVIDIA, x86-64, Live Installer.
2. **Edition / Variant Identification**:
   - Differentiates Ubuntu Desktop vs Server, Windows Enterprise vs IoT LTSC, Bazzite KDE vs GNOME vs NVIDIA, Fedora Workstation vs Atomic.
3. **Image-Purpose Classification**:
   - `installer`, `live environment`, `server installer`, `rescue environment`, `diagnostic image`, `firmware utility`, `hypervisor`, `firewall/appliance`, `WinPE`, `network installer`.
   - Surfaces rich badges (e.g. `SystemRescue · Rescue Environment · Arch-based · x86-64 · UEFI`).
4. **Boot-Profile Matching**:
   - Suggests concrete profile matches with compatibility scoring:
     `{ "bootFramework": "dracut", "suggestedProfile": "fedora-atomic", "profileCompatibility": 0.96 }`
     verified deterministically by PXEase.
5. **Unknown ISO Similarity**:
   - Matches previously unseen media against known boot-profile families using scanner evidence (e.g. uncataloged gaming distro with LiveOS/dracut/ostree -> Likely Fedora Atomic lineage, 84% compatibility).
6. **Advisory Transport Hints**:
   - Suggests `http` vs `tftp` transport with confidence without touching network configuration.
7. **Structured Failure Classification**:
   - Classifies exact boot stages: `DHCP` -> `TFTP` -> `HTTP` -> `iPXE script` -> `kernel fetch` -> `initrd fetch` -> `kernel handoff` -> `initramfs` -> `rootfs discovery` -> `installer stage` -> `post-install reboot`.
   - Produces structured diagnosis:
     `{ "stage": "initramfs", "failureClass": "rootfs-not-found", "likelyCause": "installer cannot locate live filesystem", "confidence": 0.93 }`

## Files

- `Sources/PXECore/GemmaEvidenceVerdictModels.swift`: `GemmaEvidenceVerdict`, `GemmaFailureVerdict`, `GemmaBootFramework`, `GemmaTransportPreference`, `GemmaIconSuggestion`, `GemmaDeploymentStyle`, `GemmaProfileCompatibility`.
- `Sources/PXECore/ISOEvidenceBundleModels.swift`: Deterministic scanner evidence bundle carrying candidate kernel/initrd lists.
- `Sources/PXEServiceKit/ISOEvidenceBundleExtractor.swift`: Directory walk candidate collector (≤ 8 each; `vmlinuz*`, `initrd*`).
- `Sources/PXEServiceKit/GemmaEvidenceClassifier.swift`: Prompt builder, CoreML model executor, candidate existence validator, and failure interpreter.
- `Tests/PXEServiceKitTests/GemmaEvidenceClassifierTests.swift`: Unit tests covering prompt generation, output decoding, safety validation, and fallback behavior (18/18 passed).

## Verification

- `GemmaEvidenceClassifierTests` passed (18/18).
- Conversion script `./Scripts/convert-gemma-classifier.sh` ready for offline model weights.

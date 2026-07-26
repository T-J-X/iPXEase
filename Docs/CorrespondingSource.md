# PXE Studio corresponding source bundle

This bundle accompanies a PXE Studio binary distribution. It contains the complete upstream source archives corresponding to the GPL payloads shipped by the application, plus the scripts and manifest used to select, build, and install those payloads.

## Contents

- `source/dnsmasq-2.93.tar.gz`: exact upstream source used to build the universal dnsmasq binary.
- `source/ipxe-2.0.0.tar.gz`: official source tag for the unmodified iPXE 2.0.0 signed release payload.
- `source/wimboot-2.9.0.tar.gz`: official source tag for the unmodified wimboot 2.9.0 release binary.
- `build-scripts/build-dnsmasq.sh`: compiler flags and two-architecture build/installation procedure used by PXE Studio.
- `build-scripts/fetch-boot-assets.sh`: exact release binary selection and verification procedure for iPXE and wimboot.
- `runtime-manifest.json`: source, release, and installed artifact pins copied from the matching sealed application build.
- `SOURCE_SHA256SUMS`: hashes of the three included source archives and that exact runtime manifest.
- `licenses/` and `THIRD_PARTY_NOTICES.md`: exact license texts and component provenance.

The iPXE and wimboot payloads are redistributed from official releases without source changes; their tagged source includes the upstream Makefiles and build machinery. PXE Studio compiles dnsmasq without source patches using the flags recorded in `build-dnsmasq.sh`.

The repository manifest pins the reproducible unsigned dnsmasq build input. Developer ID signing changes Mach-O bytes, so a signed app records the digest of its exact signed dnsmasq in its embedded runtime manifest. The release source bundle copies that final manifest, and notarization refuses a bundle whose manifest differs from the sealed app.

## Verified source identities

| Component | Tag/commit | Source archive SHA-256 |
|---|---|---|
| dnsmasq | 2.93 official release | `cc967771abdafeb43d10db18932d6b59fd4bed2c69c22acf8cb96aff6920d55f` |
| iPXE | v2.0.0 / `12798ec29aa8a64d8675c4378b99f5fe28447afb` | `9ed6d029be901a0ccc87cb2e5f9c774620f30f84ebdd507c6dd3e1e6229b7bd5` |
| wimboot | v2.9.0 / `e5875648bd52a3b915ae54933d9adf8ac763baca` | `3b83be6d55cf49a4a997189dbbb048024c5232b0d7f8a45fc864b290dc04a4e5` |

## Redistribution workflow

Run `Scripts/fetch-source-offer.sh` from the same repository revision and with the same `MARKETING_VERSION` used for the app archive. The script downloads only the pinned official sources, rejects hash mismatches, builds a timestamped zip, and tests the archive. Developer ID application builds invoke this step automatically; notarization also refuses to proceed without a valid source-offer archive.

Publish the resulting zip beside every PXE Studio binary download and keep it available for at least as long as required by the applicable GPL version and your distribution method. If binaries are distributed through another channel or on physical media, ensure recipients receive source access in a form that satisfies that channel's obligations. Do not publish a binary if its runtime manifest and corresponding-source bundle differ.

This workflow is designed to preserve release evidence; it is not legal advice. The distributor remains responsible for satisfying all license obligations.

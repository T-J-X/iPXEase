# PXE Studio audit checkpoint

**Evidence cut:** 2026-07-26 07:23:03 BST
**Preserved in repository:** 2026-07-26
**Audit worktree:** `/Users/terry/Documents/PXE-audit`
**Audit branch:** `codex/audit-handoff-20260726`
**Baseline commit:** `3070c70283e575a536afbadbd01bba6700c3a8ff` (`PXEease`)
**Baseline tree:** `f5f80f075fd8a7aae0a801fc9e5e1c6ec68da5bf`

## Purpose and authority

This is the concise repository-owned evidence checkpoint for the implementation audit. It preserves the authoritative conclusions needed after the disposable security build trees disappear. It does not contain or depend on those 8.4 GiB of build products.

The longer source checkpoint remains the historical record at:

`/Users/terry/Documents/PXE-shared-context-20260726/INTERIM_AUDIT_CHECKPOINT.md`

Its SHA-256 is:

`950fcd78d93699dc084fda1e1469bde4cdf8180970ee23fce287f09236f5ab5d`

## Baseline repository evidence

| Item | Frozen evidence |
|---|---|
| Original repository | `/Users/terry/Documents/PXE` |
| Original branch | `master` |
| Baseline commit | `3070c70283e575a536afbadbd01bba6700c3a8ff` |
| Original worktree | Clean, with clean index; no remote or upstream |
| Tracked paths | 144 |
| Source/config changes made by the security audit | None |
| Primary validation command | `./Scripts/check.sh` |
| Validation result | Exit 0; `** BUILD SUCCEEDED **`; `All manifest, SwiftPM, and universal Xcode checks passed.` |
| Swift tests | 55/55 passed: 27 `PXECore`, 28 `PXEServiceKit` |
| Debug application | Universal `arm64`/`x86_64`, 71 MiB |
| Signing state of tested app | Unsigned/ad-hoc development evidence only; no Developer ID, Team ID, notarization, or staple acceptance |

The successful build and tests are frozen baseline evidence. This documentation-only branch did not rerun them and does not imply a later code validation.

## Runtime evidence boundary

The implementation contains a substantial native app, authenticated XPC design, privileged daemon runtime, proxyDHCP/TFTP renderer and supervisor, non-root HTTP server, managed SQLite catalog, ISO importer, recipes, lifecycle handling, diagnostics, packaging, and pinned boot assets.

The following end-to-end chain has **not** been completed by any VM or physical client:

```text
existing router assigns client IPv4
→ PXE Studio supplies ProxyDHCP metadata only
→ client fetches an architecture-appropriate TFTP bootstrap
→ iPXE chainloads without a loop
→ iPXE fetches the HTTP menu and selected image script
→ a supported image reaches an installer/live entrypoint
```

No Windows installation, Secure Boot boot, Wi-Fi PXE boot, IPv6 PXE boot, release-signed helper acceptance, notarization, or physical ASUS PXE run has occurred.

The correct product conclusion is therefore:

> PXE Studio is a substantial, buildable implementation foundation. It is not an end-to-end proven PXE server.

## Frozen platform status

| Area | Evidence state | Preserved conclusion |
|---|---|---|
| IPv4 | `IMPLEMENTED_UNVERIFIED` | Wired same-L2 ProxyDHCP is rendered and locally tested; no packet proof exists. |
| IPv6 | `MISSING` | Product configuration, DTOs, and generated URLs are IPv4-only. Bundled dnsmasq DHCPv6 capability is not product support. |
| Legacy BIOS | `IMPLEMENTED_UNVERIFIED` | Pinned `undionly.kpxe` is verified and staged; no SeaBIOS or physical boot exists. |
| UEFI x86-64 | `IMPLEMENTED_UNVERIFIED` | SNP/full EFI artifacts are verified and staged; no OVMF or physical boot exists. |
| Secure Boot | `PARTIAL` | Signed bootstrap artifacts exist, but imported payload trust is not verified and no firmware acceptance exists. |
| Ubuntu/Debian | `IMPLEMENTED_UNVERIFIED` | Detection/render tests exist; no installer/live boot exists. |
| Fedora/Arch | `PARTIAL` | Detection exists; incomplete trees are intentionally Action Required. |
| Windows | `PARTIAL` | Metadata, wimboot, and a safe SMB primitive exist; WinPE/session orchestration is disabled. |
| Physical ASUS | `BLOCKED` | No DHCP capture, bootstrap fetch, menu, or installer evidence exists; the Phase 0 gate remains to be executed. |

`en7` was the recorded active wired adapter at the evidence cut (`192.168.68.107/24`). `en0` Wi-Fi was also active (`192.168.68.102/24`) but is outside the supported path.

## Frozen security evidence

The security inventory was fully receipted: 63 declared files checked, zero missing, and zero mismatched. Eighteen raw observations reconciled to thirteen canonical candidates. All thirteen received validation and attack-path analysis; twelve were provisionally reportable and one was rejected.

| Evidence | Frozen identifier or SHA-256 |
|---|---|
| Security target | `local-workspace:sha256:fb45d7590e7ef666f08d02aebc37281e08c051b51d2a5c0fd28c95646f386a0f` |
| Security snapshot | `codex-security-snapshot/v1:sha256:a6ebfb6cb6aa4b78dc7c27243500f7f5026a91bb29e9081c0dd5db1a5f75a9ac` |
| Validation summary | `be82dc2de389fd6a2442f5b18df73a92ecacade190c23e0d28c63f21e118eb16` |
| Attack-path aggregate | `8f121b717e09d7abf7a53545755788d8d7647de5c947ef7c7ff5225e78fd3aed` |
| Deduplication report | `af747a2fbf704098077e1003267920d7f57ec0991751b1ee6771870f61732993` |
| Master product plan | `3e95db16b52a0ae7b22f0fcfbe8acab6fd85181cadad1d18c3fb0b2318ca5e12` |

The candidate mix used by the product audit is one High, two unconditional Medium, one policy-dependent Medium/Low, eight Low, and one rejected reliability note. There is no demonstrated Critical issue, remote/LAN management endpoint, unsigned-client bypass, arbitrary root write, arbitrary host deletion, root code execution, privilege escalation, Secure Boot bypass, parser compromise, or measured denial of service.

The product-facing disposition and deployment context for all thirteen candidates are preserved in [`SECURITY_TRIAGE.md`](SECURITY_TRIAGE.md).

## Most important functional blocker

The implementation has never produced the decisive packet-and-client evidence chain. In addition, the importer can classify structurally matching empty/unverified boot assets as Ready. The first physical gate therefore requires independent ISO provenance and manual confirmation that extracted kernel/initrd files are non-empty and plausible before services start.

## Safe continuation

The next gate is a single bounded physical IPv4 test on `en7`, using one official Ubuntu LTS x86-64 image, with packet capture started before PXE Studio and with no installation or client-disk mutation. The complete procedure is [`PHASE0_PHYSICAL_IPV4_TEST_PLAN.md`](../../PHASE0_PHYSICAL_IPV4_TEST_PLAN.md).

Security discovery, deeper validation, production XPC flooding, stress/exhaustion, hostile-LAN testing, disclosure-style report generation, and release-signed reproduction are closed for this phase.

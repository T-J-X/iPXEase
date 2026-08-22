# iPXE ProxyLoaderPkg controlled intake

Status: `RECORDED_NOT_VENDORED`

Upstream lead: <https://github.com/ipxe/ProxyLoaderPkg>

The operator supplied ProxyLoaderPkg while Pass 04 was exercising the existing
UEFI network-bootstrap path. It is intentionally not substituted into the live
candidate during that pass. The current proven first-stage object remains the
sealed `snponly-unsigned.efi` payload, acquired from PXEase MiniTFTP.

## Why this is a separate lane

ProxyLoaderPkg is pre-OS firmware-path code. Adding it can change the initial
NBP/iPXE origin, Secure Boot behavior, firmware trust boundary, and S21 evidence
classification. A URL or moving branch is not an acceptable executable
identity, and Pass 04 has web access disabled.

The supplied review policy is retained in
`Docs/IPXE_AGENT_GUIDANCE_UPSTREAM.md` with its original attachment hash.

## Admission requirements

Before vendoring, building, or executing ProxyLoaderPkg:

1. Resolve an immutable upstream commit and retain the commit ID plus archive
   SHA-256; do not consume a floating branch.
2. Retain and review the upstream license, `AGENTS.md`, `CONTRIBUTING.md`,
   `SECURITY.md`, threat model, submodules, and build instructions.
3. Record toolchain, target architecture, build flags, output byte count/hash,
   signing state, and Secure Boot role.
4. Review all network/firmware input parsing under the supplied iPXE threat
   model. Do not submit autonomous upstream issues or pull requests.
5. Define the exact PXEase role: firmware driver, proxy loader, first-stage NBP,
   diagnostic fixture, or shipping payload. Do not blur these classifications.
6. Update the pinned third-party manifest, fetch verification, bootstrap
   allowlist, dnsmasq mapping, package resources, tests, and evidence schema as
   one reviewed change.
7. Re-run S21 from a fresh evidence root and prove network acquisition, exact
   bytes, iPXE origin, effective QEMU argv, QMP state, service ownership, and
   cleanup. Existing Pass 04 evidence cannot qualify the new component.

## Current Pass 04 disposition

- ProxyLoaderPkg execution: `NOT_AUTHORIZED`
- ProxyLoaderPkg source present locally: `NO`
- Existing PXEase bootstrap changed: `NO`
- Follow-up needed: operator-authorized, network-enabled, supply-chain-pinned
  intake outside the canonical Pass 04 transaction


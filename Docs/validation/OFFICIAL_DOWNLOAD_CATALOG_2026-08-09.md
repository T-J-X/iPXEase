# Official download catalog expansion — 2026-08-09

The built-in download catalog now seeds three official providers on a fresh
service data root:

- Ubuntu official images (existing provider, including 24.04.4 and 22.04.5)
- Debian 13.6.0 amd64 netinst — 791,674,880 bytes,
  SHA-256 `65273beed27b2df543b68b65630ba525cfbad8df2b12035732b2dff87d6664e7`
- Arch Linux 2026.08.01 x86-64 — 1,597,014,016 bytes,
  SHA-256 `4e82dced1c4fd3e498b22a853f8db2a4d262d32b97e7e07d97390d9e425ffe5e`

The Debian and Arch entries use official HTTPS checksum metadata and retain
their exact publisher key fingerprints in the immutable provider manifests.
The Debian ISO URL's observed `cdimage.debian.org` redirect to
`saimei.ftp.acc.umu.se` is explicitly allowlisted; arbitrary mirror expansion
remains rejected by the transport.
They are download sources only: their current recipes remain Action Required,
and neither provider is treated as a client-menu qualification claim.

The 2026-08-11 currency refresh confirmed Debian stable 13.6.0 at
791,674,880 bytes and corrected the Arch signature contract: Arch publishes a
detached signature for the ISO itself, not `sha256sums.txt.sig`. The provider
now points to `archlinux-2026.08.01-x86_64.iso.sig`, fingerprint
`3E80CA1A8B89F69CBA57D98A76A5EF9054449A5C`, and the official SHA-256 metadata.

Focused arm64 evidence:

- `DownloadProviderTests`: 6/6 passed, including exact size/digest/provider
  identity assertions for both new providers.
- `UserTrustedDownloadSourceTests`: 4/4 passed after the default catalog
  expanded to three built-in providers; user-trusted source boundaries remain
  unchanged.
- `.build/validation/official-provider-catalog-focused-20260809.log`

The catalog remains bounded and resumable. Each provider is installed
idempotently by its immutable provider ID/version/digest, so existing download
jobs retain their original provider manifest binding.

The follow-up canonical arm64 gate passed with 20 + 167 + 369 + 78 = 634
SwiftPM tests, the arm64 Debug build, production fixture guard, and Q2
workflow structural smoke. The retained log is
`.build/validation/check-official-download-catalog-redirect-20260809.log`;
Q2 remains workflow smoke rather than client or physical qualification.

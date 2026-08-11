# B4 provider and executable currency record

Date (UTC): 2026-08-11

## Official provider refresh

The refresh used the official publisher directories and recorded metadata
without downloading a 1.6 GiB Arch image or changing any installed runtime
state.

| Provider | Current artifact | Size | SHA-256 | Signature contract | Result |
|---|---|---:|---|---|---|
| Canonical Ubuntu Noble | 24.04.4 Desktop AMD64 | 6,655,619,072 | `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e` | `SHA256SUMS` + `SHA256SUMS.gpg`; Canonical CD key `843938DF228D22F7B3742BC0D94AA3F0EFE21092` | unchanged, exact |
| Debian stable | 13.6.0 AMD64 netinst | 791,674,880 | `65273beed27b2df543b68b65630ba525cfbad8df2b12035732b2dff87d6664e7` | `SHA256SUMS` + `SHA256SUMS.sign`; Debian CD key `10460DAD76165AD81FBC0CE9988021A964E6EA7D`; redirect allowlist retains `saimei.ftp.acc.umu.se` | unchanged, exact |
| Arch Linux | 2026.08.01 x86-64 ISO | 1,597,014,016 | `4e82dced1c4fd3e498b22a853f8db2a4d262d32b97e7e07d97390d9e425ffe5e` | detached ISO signature `archlinux-2026.08.01-x86_64.iso.sig`; developer key `3E80CA1A8B89F69CBA57D98A76A5EF9054449A5C` | refreshed, exact |

Primary sources: [Ubuntu Noble release directory](https://releases.ubuntu.com/noble/),
[Debian current AMD64 media](https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/),
[Debian image verification](https://www.debian.org/CD/verify.en.html), and
[Arch download verification](https://archlinux.org/download/).

The Arch entry previously pointed at the nonexistent
`sha256sums.txt.sig` form. The official directory exposes a detached signature
for the ISO itself; the code and fixture contract now point to that exact file.
The provider remains `Action Required`: metadata freshness and checksum/signature
provenance do not unlock a PXE recipe or client qualification.

## Executable and tool pins

The existing executable contract remains unchanged and was rechecked against
its authoritative source references:

* dnsmasq 2.93, exact repository asset and license hashes;
* iPXE 2.0.0 and wimboot 2.9.0, exact fetched asset checksums;
* QEMU 11.0.3, retained stable host installation;
* XcodeGen 2.46.0, deterministic project generation under beta 5.

No mutable PATH executable was substituted. The full beta-5 `Scripts/check.sh`
run passed its manifest, license, build, production fixture, and Q2 structural
smoke checks.

## Verification boundary

Current provider verification is application-pinned checksum/signature metadata
and exact manifest binding. The plan's production-grade OpenPGP verifier,
unknown-key/expired-or-revoked-key/malformed-signature fixtures, and real
download transport matrix remain required before any signed-provider entry can
be treated as qualification-ready. This record therefore closes the currency
refresh only; it does not claim provider boot readiness.

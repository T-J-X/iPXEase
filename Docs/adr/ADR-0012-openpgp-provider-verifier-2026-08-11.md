# ADR-0012: isolated OpenPGP provider verification

Date: 2026-08-11
Status: Accepted for the R0 verification/evidence lane; provider runtime wording remains checksum-only until the runtime integration and publisher policy are separately qualified.

## Context

S09 requires a selected detached-signature verifier before PXEase can make a
signed-provider claim. The earlier Ubuntu evidence used an ambient GnuPG
keyring and therefore did not prove a reproducible trust boundary. `gpgv` is
also insufficient by itself for this gate: its supplied keyring is treated as
trusted material and it does not enforce key expiration or revocation policy.
Its first `VALIDSIG` fingerprint can also identify a signing subkey rather
than the primary publisher key.

## Decision

Use the isolated full-GnuPG workflow in
`Scripts/verify-detached-openpgp.sh` for R0 provider verification evidence.

For every verification, the script:

1. requires regular, non-symlink data, signature, and public-key files;
2. imports the supplied public key material into a fresh mode-0700 temporary
   GnuPG home with `--no-options` and `--no-auto-key-retrieve`;
3. binds the signature's `VALIDSIG` primary-key field to the exact configured
   40-hex primary fingerprint;
4. accepts a signing subkey only when the imported key listing binds that
   fingerprint to the selected primary and marks it enabled for signing;
5. rejects GnuPG status signals for bad, missing, expired, revoked, or
   expired signatures, and rejects RSA keys below 2048 bits and MD5, SHA-1,
   and RIPEMD-160 signatures;
6. does not consult the user's keyring, trust database, keyserver, network,
   or automatic key retrieval path.

The exact primary fingerprint is the trust anchor for the provider record; a
keyring is not accepted merely because it contains a cryptographically valid
signature. The runtime continues to advertise checksum-only provider
verification until this verifier is integrated into the runtime's explicit
provider policy and the remaining S09 transport/catalog gates are proved.

The fixture harness is test-only. It uses `/usr/bin/expect` to generate a
revocation certificate and is not a PXEase runtime dependency. The verifier's
fake-clock variables are rejected unless explicit test mode is enabled and
must be unset for provider verification.

## Tool provenance, license, and SBOM record

The selected implementation is GnuPG `2.5.21`, checked as
`gpg (GnuPG) 2.5.21` at `/opt/homebrew/bin/gpg`. The binary reports
`GPL-3.0-or-later`; libgcrypt reports version `1.12.2`. This user-owned
Homebrew path is an evidence/build-time tool, not an undeclared installed
PXEase runtime dependency. A release or CI environment must supply the same
version through a declared, hash-bound toolchain before reusing this gate.

Recorded Homebrew provenance on this host:

- formula source: [GnuPG 2.5.21 source archive](https://gnupg.org/ftp/gcrypt/gnupg/gnupg-2.5.21.tar.bz2)
- source SHA-256: `e3af2c8caa46a66a9329fa7c6880af260451914d819595beabc2c26597b31352`
- arm64 Tahoe bottle SHA-256: `77a293d5ac76a99d7ca1fca4d57860bd76bb25b3c334b2504fc9b7fc145f1502`
- license: GPL-3.0-or-later; libgcrypt is separately tracked by the Homebrew
  formula dependency graph for SBOM generation.

The pinned verifier and fixture source hashes for this record are:

| Item | SHA-256 |
|---|---|
| `Scripts/verify-detached-openpgp.sh` | `be6394677fa4ffc98c3266a97ce36d6ac398608f46064d2871c30f51ab8bc011` |
| `Scripts/test-detached-openpgp.sh` | `e7d570940e3f52d7f37e298bbc3f73e58a7602b3177e8d98fa8c9647778215fc` |

## Rejected alternatives

- Ambient `gpg`/`gpgv` keyrings and keyserver retrieval are rejected because
  they make the publisher decision depend on mutable user or network state.
- `gpgv` alone is rejected for S09 because it does not supply the required
  expiration/revocation enforcement policy.
- Shelling out with provider-controlled URLs, filenames, fingerprints, or
  other interpolated fields is rejected. The verifier receives explicit
  positional option values and the runtime must not pass untrusted shell
  fragments.

## Consequences

This decision closes the verifier-selection design question and provides a
bounded, auditable tool. It does not by itself authorize a signed-provider
runtime claim: each provider must still carry an authenticated key policy and
pass the transport/catalog/reproducibility gates. Until then S09 wording stays
checksum-only with Action Required.

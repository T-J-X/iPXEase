# S09 OpenPGP verifier and publisher evidence — 2026-08-11

## Result

The selected verifier lane is `PASS (bounded)`: deterministic primary/subkey,
unknown, tampered, expired-key, revoked-key, signature-expiry, weak-digest,
wrong-primary, and malformed-signature fixtures pass; the retained official
Ubuntu `SHA256SUMS.gpg` signature verifies against explicit pinned public key
material. The product remains checksum-only for provider runtime wording until
the signed-provider integration/catalog policy is separately accepted.

The post-remediation beta-5 canonical source check also passed at commit
`2cea2e4`: 21 integration, 181 app, 394 service, and 85 core tests (681
non-UI); deterministic `PXEStudioApp` run/profile/test-macro scheme assertion;
universal arm64/x86_64 Xcode build; production fixture guard; and Q2 workflow
smoke. Retained log:
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S09-openpgp-current-tip-2cea2e4-beta5-20260811.log`
(SHA-256 `5c914c6e1a65e394004f9d60d7c60c422dffd8bd16c02ccfb82a806d6dbd7a3f`).

## Selected implementation

- ADR: [`ADR-0012-openpgp-provider-verifier-2026-08-11.md`](../adr/ADR-0012-openpgp-provider-verifier-2026-08-11.md)
- verifier: [`Scripts/verify-detached-openpgp.sh`](../../Scripts/verify-detached-openpgp.sh)
- deterministic fixture matrix: [`Scripts/test-detached-openpgp.sh`](../../Scripts/test-detached-openpgp.sh)
- GnuPG: `gpg (GnuPG) 2.5.21`, GPL-3.0-or-later, `/opt/homebrew/bin/gpg`
- no ambient keyring, keyserver, automatic retrieval, or network is used by
  the verifier; each run imports only the supplied key material into a fresh
  mode-0700 home.

The verifier binds the exact expected primary fingerprint and separately
checks a signing subkey's enabled signing capability. It rejects GnuPG
statuses for bad, missing, expired, revoked, and expired signatures; RSA
signers below 2048 bits; and MD5/SHA-1/RIPEMD-160 signatures.

## Deterministic fixture result

Command:

```text
Scripts/test-detached-openpgp.sh
```

Result:

```text
Detached OpenPGP fixture matrix passed: primary/subkey binding, tampered-data, wrong-primary, unknown-key, expired-key, revoked-key, signature-expiry, weak-digest, and malformed-signature rejection.
```

This is a test-only generated-key matrix. The revocation fixture uses the
host's `/usr/bin/expect` only to drive GnuPG's interactive revocation-certificate
generator; neither `expect` nor a generated private key is a runtime input.

## Real publisher material

The retained Ubuntu 24.04.4 `SHA256SUMS` and detached signature are:

- [`S7_UBUNTU_24.04.4_SHA256SUMS.txt`](evidence/S7_UBUNTU_24.04.4_SHA256SUMS.txt)
  SHA-256 `2c7aeea36dd83c6eafa951ab2b26c037c8342975ca12950509240856b2605bc7`
- [`S7_UBUNTU_24.04.4_SHA256SUMS.gpg`](evidence/S7_UBUNTU_24.04.4_SHA256SUMS.gpg)
  SHA-256 `35299a7907a456fb2731af087d7ede11f9864d85b3585dbb1612fe2f442a2c0a`
- pinned Ubuntu CD Image signing key:
  [`S09_UBUNTU_CDIMAGE_KEY_843938DF.asc`](evidence/S09_UBUNTU_CDIMAGE_KEY_843938DF.asc)
  SHA-256 `74a093d3208bccc72ac4548201a125cddadd75300b185f0d77b7a0aab6f5e770`
- expected primary fingerprint:
  `843938DF228D22F7B3742BC0D94AA3F0EFE21092`

The key was cross-checked against Ubuntu's official
[`ubuntu-keyring` package](https://packages.ubuntu.com/noble/all/ubuntu-keyring/download),
version `2023.11.28.1`, downloaded from the official Ubuntu archive URL
`https://archive.ubuntu.com/ubuntu/pool/main/u/ubuntu-keyring/ubuntu-keyring_2023.11.28.1_all.deb`.
The downloaded package SHA-256 was
`36de43b15853ccae0028e9a767613770c704833f82586f28eb262f0311adb8a8`;
the extracted archive key and the retained armored key produced the exact
expected fingerprint.

Command:

```text
Scripts/verify-detached-openpgp.sh \
  --data Docs/validation/evidence/S7_UBUNTU_24.04.4_SHA256SUMS.txt \
  --signature Docs/validation/evidence/S7_UBUNTU_24.04.4_SHA256SUMS.gpg \
  --keyring Docs/validation/evidence/S09_UBUNTU_CDIMAGE_KEY_843938DF.asc \
  --fingerprint 843938DF228D22F7B3742BC0D94AA3F0EFE21092
```

Result:

```text
OpenPGP detached signature verified with isolated GnuPG.
gpg: gpg (GnuPG) 2.5.21
primary fingerprint: 843938DF228D22F7B3742BC0D94AA3F0EFE21092
signing fingerprint: 843938DF228D22F7B3742BC0D94AA3F0EFE21092
signing key kind: pub
```

## Boundary and action required

This proves the bounded verifier and a real publisher signature. It does not
promote a signed-provider runtime claim, unlock catalog freshness, or replace
the existing checksum/publisher metadata contract. Provider wording remains
checksum-only with Action Required until the runtime integration, declared
toolchain/SBOM delivery, and remaining S09 transport/catalog gates are
accepted.

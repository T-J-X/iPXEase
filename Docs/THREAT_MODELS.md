# PXE Studio Threat Models

Before relying on external data, configuration, or recipes, PXE Studio evaluates its operations against these defined threat models.

## 1. Recipe Pack Tampering

**Description**: An attacker intercepts or modifies the `recipes.json` manifest to inject malicious kernel arguments, substitute an authorized kernel with a compromised one, or alter the extraction strategy to read arbitrary paths on the server.
**Impact**: Execution of malicious payload on PXE clients, or leakage of sensitive server paths if the malicious recipe mounts and serves `/etc` or `/var/root`.
**Mitigation**:
- The recipe manifest is enveloped in a `SignedRecipePack`.
- Cryptographic signatures (Ed25519) are strictly verified using an embedded root of trust (PXE Studio public key).
- Any tampering invalidates the signature, causing `RecipeManager` to drop the pack and fall back to a safe empty state or hard failure.
- Path traversal blocks prevent recipes from targeting files outside the ISO/wim.

## 2. Imported Payload Poisoning

**Description**: An attacker uploads a malicious `.iso` or `.wim` file that perfectly matches the `RecipeDetectionRule` (e.g. matching volume labels or spoofed path locations).
**Impact**: The malicious OS runs on client machines, potentially leading to lateral movement, data theft, or persistence.
**Mitigation**:
- ISO matching relies on exact path existence, but signature/checksums are not always available for all Linux media.
- In Phase 8, download provenance and SHA-256 checks will enforce that the imported payload matches the exact cryptographically signed hashes from the original distribution authors.
- Until Phase 8, administrators must manually verify ISO checksums before importing.

## 3. Unattended Install Secrets

**Description**: Answer files (like `autoinstall.yaml` or `kickstart.cfg`) generated for automated OS installations often contain plaintext passwords, API keys, or Active Directory join tokens.
**Impact**: Anyone on the local network (or who can read the TFTP/HTTP traffic) can sniff these credentials, compromising the new system or domain.
**Mitigation**:
- Recipes enforce that unattended configurations are securely bound to specific authenticated MAC addresses.
- Secrets are ephemeral per session and are cleaned up upon boot completion or timeout.
- Unattended configuration files are never served over cleartext TFTP.

## 4. Boot Script Escapes

**Description**: Dynamically generated iPXE scripts (e.g., `boot.ipxe`) are created using input parameters that might contain escape characters or arbitrary commands.
**Impact**: An attacker who can influence the generated script could inject iPXE commands to load arbitrary EFI binaries or reboot physical endpoints.
**Mitigation**:
- Strict type-checking and encoding constraints on all template substitutions.
- No client-controlled strings are evaluated directly by iPXE without sanitization.
- Hardcoded base configurations in `PXECore`.

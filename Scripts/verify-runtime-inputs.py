#!/usr/bin/env python3
"""Check the source and staged boot payloads without signing or executing them."""

import argparse
import hashlib
import json
import math
import re
import sys
from pathlib import Path


SOURCE = Path(__file__).resolve().parents[1] / "Resources/App/ThirdParty"
IPXE_PATHS = {
    "bios": "ipxeboot/x86_64/undionly.kpxe",
    "uefiSNP": "ipxeboot/x86_64/snponly.efi",
    "uefiFull": "ipxeboot/x86_64/ipxe.efi",
    "secureBootShim": "ipxeboot/x86_64-sb/shimx64.efi",
    "secureBootSNP": "ipxeboot/x86_64-sb/snponly.efi",
    "secureBootFull": "ipxeboot/x86_64-sb/ipxe.efi",
}


def regular_file(root, relative):
    # Check only the named inputs. The upstream iPXE tree also has unrelated
    # convenience symlinks which must never become the files we hash.
    if root.is_symlink() or not root.is_dir():
        raise ValueError(f"missing or symbolic runtime directory: {root}")
    path = root
    for part in relative.split("/"):
        path = path / part
        if path.is_symlink():
            raise ValueError(f"symbolic runtime path: {path}")
    if not path.is_file():
        raise ValueError(f"missing or irregular runtime file: {path}")
    return path


def unique_fields(pairs):
    result = {}
    for key, value in pairs:
        key.encode("utf-8")  # Reject unpaired surrogate escapes, even in keys.
        if key in result:
            raise ValueError(f"duplicate manifest field: {key}")
        result[key] = value
    return result


def validate_json(value, depth=0):
    # Match Foundation's nesting and Unicode limits. Python also accepts
    # nonfinite literals and overflows such as 1e999 in otherwise unused fields.
    if isinstance(value, (dict, list)):
        if depth >= 512:
            raise ValueError("runtime manifest exceeds 512 nested containers")
        children = value.values() if isinstance(value, dict) else value
        for child in children:
            validate_json(child, depth + 1)
    elif isinstance(value, float) and not math.isfinite(value):
        raise ValueError("nonfinite number in runtime manifest")
    elif isinstance(value, str):
        value.encode("utf-8")


def read_manifest(root):
    path = regular_file(root, "manifest.json")
    try:
        data = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique_fields)
        validate_json(data)
    except RecursionError as error:
        raise ValueError("excessive runtime manifest nesting") from error
    return data


def payload_pins(manifest):
    """Validate the required metadata without consulting payload bytes."""
    pins = {}

    def require(entry, relative, path_key="path", hash_key="sha256"):
        # Never use a manifest-provided path to locate a runtime file.
        if entry[path_key] != relative:
            raise ValueError(f"expected manifest path {relative}")
        expected = entry[hash_key]
        if not isinstance(expected, str) or not re.fullmatch(r"[0-9a-f]{64}", expected):
            raise ValueError(f"invalid {hash_key} for {relative}")
        pins[relative] = expected

    # Enumerate the complete graph required by BundledComponentLocator.
    # Walking whichever path/hash pairs happen to exist misses omitted records.
    if type(manifest["schemaVersion"]) is not int or manifest["schemaVersion"] != 2:
        raise ValueError("expected runtime manifest schema 2")
    components = manifest["components"]
    winpe = components["windowsSMBCredentialBootstrap"]
    if (
        winpe["version"] != "0.1.0"
        or winpe["architecture"] != "x86_64"
        or type(winpe["protocolVersion"]) is not int
        or winpe["protocolVersion"] != 1
    ):
        raise ValueError("unexpected Windows SMB credential bootstrap identity")
    require(winpe, "winpe/pxease-winpe-bootstrap.exe", "binaryPath", "binarySHA256")
    require(components["dnsmasq"], "dnsmasq", "binaryPath", "binarySHA256")
    require(components["wimboot"], "wimboot", "binaryPath", "releaseSHA256")
    artifacts = components["ipxe"]["artifacts"]
    for key, relative in IPXE_PATHS.items():
        require(artifacts[key], relative)

    secure_boot = components["secureBoot"]
    if (set(components) != {"dnsmasq", "ipxe", "secureBoot", "wimboot", "windowsSMBCredentialBootstrap"}
            or set(artifacts) != set(IPXE_PATHS)):
        raise ValueError("unexpected runtime component or iPXE role")
    if secure_boot["activationState"] != "actionRequired":
        raise ValueError("unexpected Secure Boot activation state")
    for stage, key, digest in (
        ("firstStage", "secureBootShim", artifacts["secureBootShim"]["sha256"]),
        ("secondStage", "secureBootSNP", artifacts["secureBootSNP"]["sha256"]),
        ("wimboot", "wimboot", components["wimboot"]["releaseSHA256"]),
    ):
        if secure_boot[stage]["artifactKey"] != key or secure_boot[stage]["fileSHA256"] != digest:
            raise ValueError(f"incorrect Secure Boot binding for {stage}")
    return pins


def verify_payloads(root, manifest):
    for relative, expected in payload_pins(manifest).items():
        digest = hashlib.sha256()
        with regular_file(root, relative).open("rb") as payload:
            for block in iter(lambda: payload.read(1024 * 1024), b""):
                digest.update(block)
        if digest.hexdigest() != expected:
            raise ValueError(f"SHA-256 mismatch for {root / relative}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=SOURCE, help="source ThirdParty directory")
    parser.add_argument("--staged-root", type=Path, help="archived ThirdParty directory")
    parser.add_argument("--signed-dnsmasq-sha256", help="digest captured immediately after signing")
    args = parser.parse_args()
    if args.signed_dnsmasq_sha256 is not None and args.staged_root is None:
        parser.error("--signed-dnsmasq-sha256 requires --staged-root")
    try:
        manifest = read_manifest(args.root)
        verify_payloads(args.root, manifest)
        if args.staged_root is not None:
            # Signing changes only dnsmasq. Never take the replacement digest
            # from the staged manifest, and never change the source pins.
            if args.signed_dnsmasq_sha256 is not None:
                manifest["components"]["dnsmasq"]["binarySHA256"] = args.signed_dnsmasq_sha256
            staged = read_manifest(args.staged_root)
            if json.dumps(staged, sort_keys=True) != json.dumps(manifest, sort_keys=True):
                raise ValueError("staged manifest differs from the expected source pins")
            verify_payloads(args.staged_root, staged)
    except KeyError as error:
        print(f"runtime inputs: missing required manifest field {error}", file=sys.stderr)
        return 65
    except (OSError, ValueError, TypeError) as error:
        print(f"runtime inputs: {error}", file=sys.stderr)
        return 65
    scope = "source and staged" if args.staged_root is not None else "source"
    print(f"Verified {len(IPXE_PATHS) + 3} {scope} runtime payloads.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

"""Inert, fixed-path test data for both runtime verifiers."""

import hashlib
import json


WINPE = "windowsSMBCredentialBootstrap"


def write_runtime_fixture(root):
    """Create a new private fixture. Never overwrite existing runtime inputs."""
    root.mkdir(mode=0o700)

    def payload(relative, pin="sha256"):
        path = root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        content = ("inert fixture: " + relative).encode()
        path.write_bytes(content)
        key = "path" if pin == "sha256" else "binaryPath"
        return {key: relative, pin: hashlib.sha256(content).hexdigest()}

    artifacts = {
        "bios": payload("ipxeboot/x86_64/undionly.kpxe"),
        "uefiSNP": payload("ipxeboot/x86_64/snponly.efi"),
        "uefiFull": payload("ipxeboot/x86_64/ipxe.efi"),
        "secureBootShim": payload("ipxeboot/x86_64-sb/shimx64.efi"),
        "secureBootSNP": payload("ipxeboot/x86_64-sb/snponly.efi"),
        "secureBootFull": payload("ipxeboot/x86_64-sb/ipxe.efi"),
    }
    wimboot = payload("wimboot", "releaseSHA256")
    boot = {
        "activationState": "actionRequired",
        "firstStage": {"artifactKey": "secureBootShim", "fileSHA256": artifacts["secureBootShim"]["sha256"]},
        "secondStage": {"artifactKey": "secureBootSNP", "fileSHA256": artifacts["secureBootSNP"]["sha256"]},
        "wimboot": {"artifactKey": "wimboot", "fileSHA256": wimboot["releaseSHA256"]},
    }
    components = {
        WINPE: {"version": "0.1.0", "architecture": "x86_64", "protocolVersion": 1,
                **payload("winpe/pxease-winpe-bootstrap.exe", "binarySHA256")},
        "dnsmasq": payload("dnsmasq", "binarySHA256"),
        "wimboot": wimboot,
        "ipxe": {"artifacts": artifacts},
        "secureBoot": boot,
    }
    data = {"schemaVersion": 2, "components": components, "note": 'fixture: "quotes" and \\: slash, } and , ] are quoted'}
    (root / "manifest.json").write_text(json.dumps(data), encoding="utf-8")
    return data


def malformed_manifests(manifest):
    """Malformed input that at least one platform's default parser accepts."""
    document = json.dumps(manifest)
    yield "UTF-8 byte order mark", "\ufeff" + document
    yield "trailing object comma", document[:-1] + ", \n}"
    yield "trailing array comma", document[:-1] + ', "extra": [0, \t ]}'
    for token in ("NaN", "Infinity", "-Infinity", "1e999", r'"\udc99"'):
        yield token, document[:-1] + ', "extra": ' + token + "}"
    yield "unpaired surrogate in key", document[:-1] + r', "\udc99": null}'
    yield "over 512 nested containers", document[:-1] + ', "extra": ' + "[" * 512 + "]" * 512 + "}"

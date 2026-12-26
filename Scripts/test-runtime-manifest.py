#!/usr/bin/env python3
"""Exercise the standalone Swift checker using generated text payloads only."""

import hashlib
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path


WINPE = "windowsSMBCredentialBootstrap"
SWIFT_SOURCE = Path(__file__).with_name("validate-runtime-manifest.swift")


class RuntimeManifestTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        checker = os.environ.get("RUNTIME_MANIFEST_CHECKER")
        if checker:
            cls.checker = Path(checker).resolve()
        else:
            build = tempfile.TemporaryDirectory()
            cls.addClassCleanup(build.cleanup)
            cls.checker = Path(build.name) / "validate-runtime-manifest"
            subprocess.run(["swiftc", SWIFT_SOURCE, "-o", cls.checker], check=True)

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name) / "Synthetic ThirdParty"
        self.manifest = self.root / "manifest.json"

        def payload(relative, pin="sha256"):
            path = self.root / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            content = ("inert fixture: " + relative).encode()
            path.write_bytes(content)
            key = "path" if pin == "sha256" else "binaryPath"
            return {key: relative, pin: hashlib.sha256(content).hexdigest()}

        self.artifacts = {
            "bios": payload("ipxeboot/x86_64/undionly.kpxe"),
            "uefiSNP": payload("ipxeboot/x86_64/snponly.efi"),
            "uefiFull": payload("ipxeboot/x86_64/ipxe.efi"),
            "secureBootShim": payload("ipxeboot/x86_64-sb/shimx64.efi"),
            "secureBootSNP": payload("ipxeboot/x86_64-sb/snponly.efi"),
            "secureBootFull": payload("ipxeboot/x86_64-sb/ipxe.efi"),
        }
        wimboot = payload("wimboot", "releaseSHA256")
        self.boot = {
            "activationState": "actionRequired",
            "firstStage": {"artifactKey": "secureBootShim", "fileSHA256": self.artifacts["secureBootShim"]["sha256"]},
            "secondStage": {"artifactKey": "secureBootSNP", "fileSHA256": self.artifacts["secureBootSNP"]["sha256"]},
            "wimboot": {"artifactKey": "wimboot", "fileSHA256": wimboot["releaseSHA256"]},
        }
        self.components = {
            WINPE: {"version": "0.1.0", "architecture": "x86_64", "protocolVersion": 1,
                    **payload("winpe/pxease-winpe-bootstrap.exe", "binarySHA256")},
            "dnsmasq": payload("dnsmasq", "binarySHA256"),
            "wimboot": wimboot,
            "ipxe": {"artifacts": self.artifacts},
            "secureBoot": self.boot,
        }
        self.data = {"schemaVersion": 2, "components": self.components, "note": 'fixture: "quotes" and \\: slash'}
        self.winpe = self.root / self.components[WINPE]["binaryPath"]
        self.save()

    def save(self):
        self.manifest.write_text(json.dumps(self.data), encoding="utf-8")

    def run_checker(self, *mode, success=False):
        before = self.manifest.read_bytes()
        result = subprocess.run(
            [self.checker, *mode, "--root", self.root], capture_output=True, text=True, timeout=10
        )
        self.assertEqual(result.returncode, 0 if success else 1, result.stderr or result.stdout)
        if not success:
            self.assertIn("runtime-manifest: FAIL", result.stderr)
        if not success or "--update" not in mode:
            self.assertEqual(self.manifest.read_bytes(), before)
        if success and "--update" not in mode:
            self.assertIn("PASS checked=9", result.stdout)

    def test_all_roles_and_pins_are_required(self):
        self.run_checker(success=True)
        self.run_checker("--check", success=True)
        for node, field in (
            (self.components, WINPE), (self.components[WINPE], "binarySHA256"),
            (self.components, "dnsmasq"), (self.components, "wimboot"),
            (self.artifacts["bios"], "path"), (self.artifacts["uefiFull"], "sha256"),
            *((self.artifacts, key) for key in list(self.artifacts)),
        ):
            with self.subTest(field=field):
                original = node.pop(field)
                try:
                    self.save()
                    self.run_checker("--check")
                    self.run_checker("--update")
                finally:
                    node[field] = original

    def test_roles_cannot_be_rebound_even_with_correct_hashes(self):
        for node, field, value in (
            (self.data, "schemaVersion", 2.0),
            (self.components[WINPE], "protocolVersion", True),
            (self.components[WINPE], "architecture", "arm64"),
            (self.components[WINPE], "version", "9.9.9"),
            (self.components[WINPE], "binaryPath", "dnsmasq"),
            (self.components[WINPE], "binarySHA256", "x" * 64),
            (self.boot, "activationState", "qualified"),
            (self.boot, "firstStage", self.boot["secondStage"]),
            (self.artifacts, "bios", self.artifacts["uefiSNP"]),
        ):
            with self.subTest(field=field):
                original = node[field]
                try:
                    node[field] = value
                    self.save()
                    self.run_checker("--check")
                    self.run_checker("--update")
                finally:
                    node[field] = original

    def test_symbolic_inputs_are_rejected_before_writing(self):
        for path in (self.root, self.manifest, self.root / "dnsmasq", self.winpe.parent, self.winpe):
            with self.subTest(path=path.name):
                target = self.root.parent / "outside"
                path.rename(target)
                path.symlink_to(target)
                try:
                    self.run_checker("--check")
                    self.run_checker("--update")
                    self.assertTrue(path.is_symlink())
                finally:
                    path.unlink()
                    target.rename(path)

    def test_nonregular_payload_rejected_without_blocking(self):
        self.winpe.unlink()
        os.mkfifo(self.winpe)
        self.run_checker("--check")
        self.run_checker("--update")

    def test_only_the_winpe_pin_can_change(self):
        payload = b"rebuilt fixture"
        self.winpe.write_bytes(payload)
        self.run_checker("--check")
        self.run_checker("--check", "--update")
        self.run_checker("--update", success=True)
        self.components[WINPE]["binarySHA256"] = hashlib.sha256(payload).hexdigest()
        self.assertEqual(json.loads(self.manifest.read_bytes()), self.data)
        self.run_checker("--check", success=True)

    def test_changed_dnsmasq_refuses_the_entire_update(self):
        self.winpe.write_bytes(b"rebuilt fixture")
        (self.root / "dnsmasq").write_bytes(b"unexpected fixture")
        self.run_checker("--update")
        self.run_checker("--check")

    def test_unknown_components_and_ipxe_roles_cannot_be_ignored(self):
        for group in (self.components, self.components["ipxe"]["artifacts"]):
            group["extra"] = {"path": "absent", "sha256": "0" * 64}
            self.save()
            self.run_checker("--check")
            self.run_checker("--update")
            del group["extra"]

    def test_duplicate_keys_are_not_silently_rewritten(self):
        original = json.dumps(self.data)
        for marker, duplicate in (
            ('"schemaVersion":', '"schemaVersion": 1, "schemaVersion":'),
            ('"dnsmasq":', r'"dns\u006dasq": {}, "dnsmasq":'),
        ):
            with self.subTest(marker=marker):
                self.manifest.write_text(original.replace(marker, duplicate, 1), encoding="utf-8")
                self.run_checker("--check")
                self.run_checker("--update")


if __name__ == "__main__":
    unittest.main()

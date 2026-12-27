#!/usr/bin/env python3
"""Offline release-input regressions. No payload or installer is executed."""

import hashlib
import json
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from runtime_test_fixture import malformed_manifests, write_runtime_fixture


SCRIPTS = Path(__file__).resolve().parent
VERIFIER = SCRIPTS / "verify-runtime-inputs.py"


class RuntimeInputsTests(unittest.TestCase):
    source = SCRIPTS.parent / "Resources/App/ThirdParty"

    def test_checked_in_manifest_declares_all_nine_bindings(self):
        # Always inspect the repository metadata, even when the payload
        # comparisons below are limited to synthetic files. Keep the verifier
        # CLI strictly responsible for checking all actual bytes.
        verifier = runpy.run_path(str(VERIFIER))
        manifest = verifier["read_manifest"](verifier["SOURCE"])
        self.assertEqual(len(verifier["payload_pins"](manifest)), 9)

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name) / "Staged ThirdParty"
        # Do not copy ignored model weights or unrelated architectures.
        for relative in ("winpe", "ipxeboot/x86_64", "ipxeboot/x86_64-sb"):
            shutil.copytree(
                self.source / relative, self.root / relative,
                symlinks=True, copy_function=shutil.copyfile,
            )
        for relative in ("dnsmasq", "wimboot", "manifest.json"):
            shutil.copyfile(self.source / relative, self.root / relative)
        self.manifest = self.root / "manifest.json"
        self.data = json.loads(self.manifest.read_bytes())
        self.components = self.data["components"]

    def save(self):
        self.manifest.write_text(json.dumps(self.data, sort_keys=True), encoding="utf-8")

    def check(self, *args, code=0, message=""):
        if "--root" not in args:
            args = ("--root", self.source, *args)
        result = subprocess.run([sys.executable, VERIFIER, *args], capture_output=True, text=True)
        self.assertEqual(result.returncode, code, result.stderr or result.stdout)
        self.assertIn(message, result.stderr)
        if code:
            self.assertNotIn("Verified", result.stdout)

    def test_source_and_staged_copy(self):
        self.check()
        self.save()  # JSON serialization may change during staging.
        self.check("--staged-root", self.root)

    def test_missing_roles_and_digests(self):
        for node, field in (
            (self.components, "windowsSMBCredentialBootstrap"),
            (self.components["windowsSMBCredentialBootstrap"], "binarySHA256"),
            (self.components, "dnsmasq"),
            (self.components["ipxe"]["artifacts"], "bios"),
        ):
            with self.subTest(field=field):
                value = node.pop(field)
                self.save()
                self.check("--root", self.root, code=65, message=field)
                node[field] = value

    def test_winpe_bytes_and_identity(self):
        winpe = self.components["windowsSMBCredentialBootstrap"]
        for field, value in (
            ("protocolVersion", True),
            ("architecture", "arm64"),
            ("binaryPath", "wimboot"),
            ("binarySHA256", "invalid"),
        ):
            with self.subTest(field=field):
                previous = winpe[field]
                winpe[field] = value
                self.save()
                self.check("--root", self.root, code=65)
                winpe[field] = previous
        self.save()
        (self.root / "winpe/pxease-winpe-bootstrap.exe").write_bytes(b"modified fixture")
        self.check("--root", self.root, code=65, message="SHA-256 mismatch")
        self.check("--staged-root", self.root, code=65, message="SHA-256 mismatch")

    def test_secure_boot_cannot_be_promoted_or_rebound(self):
        boot = self.components["secureBoot"]
        boot["activationState"] = "qualified"
        self.save()
        self.check("--root", self.root, code=65, message="activation state")
        boot["activationState"] = "actionRequired"
        boot["firstStage"] = boot["secondStage"]
        self.save()
        self.check("--root", self.root, code=65, message="firstStage")

    def test_unknown_components_and_ipxe_roles_cannot_be_ignored(self):
        for group in (self.components, self.components["ipxe"]["artifacts"]):
            group["extra"] = {"path": "absent", "sha256": "0" * 64}
            self.save()
            self.check("--root", self.root, code=65, message="unexpected runtime component")
            del group["extra"]

    def test_malformed_json_is_rejected_before_payload_admission(self):
        for reason, text in malformed_manifests(self.data):
            with self.subTest(reason=reason):
                self.manifest.write_text(text, encoding="utf-8")
                self.check("--root", self.root, code=65)
                self.check("--staged-root", self.root, code=65)

    def test_duplicate_manifest_keys_are_ambiguous(self):
        duplicate = '{"schemaVersion":1,' + json.dumps(self.data)[1:]
        self.manifest.write_text(duplicate, encoding="utf-8")
        self.check("--root", self.root, code=65, message="duplicate manifest field")

    def test_symlinks_are_rejected_even_if_bytes_match(self):
        for item in (self.root, self.manifest, self.root / "dnsmasq", self.root / "winpe"):
            with self.subTest(path=item.name):
                target = self.root.parent / "outside"
                item.rename(target)
                item.symlink_to(target)
                self.check("--root", self.root, code=65, message="symbolic")
                item.unlink()
                target.rename(item)

    def test_only_captured_dnsmasq_digest_can_change_after_signing(self):
        # Mimic the byte change and digest handoff only. No codesign or
        # signature verification is involved in this portable fixture.
        changed = b"post-sign fixture"
        digest = hashlib.sha256(changed).hexdigest()
        (self.root / "dnsmasq").write_bytes(changed)
        self.check("--staged-root", self.root, code=65, message="SHA-256 mismatch")
        self.check(
            "--root", self.root, "--staged-root", self.source, "--signed-dnsmasq-sha256", digest,
            code=65, message="SHA-256 mismatch",
        )
        self.components["dnsmasq"]["binarySHA256"] = digest
        self.save()
        args = ("--staged-root", self.root)
        self.check(*args, code=65, message="staged manifest")
        self.check(*args, "--signed-dnsmasq-sha256", "0" * 64, code=65)
        self.check(*args, "--signed-dnsmasq-sha256", digest)
        self.check("--signed-dnsmasq-sha256", digest, code=2)
        self.components["windowsSMBCredentialBootstrap"]["binarySHA256"] = digest
        (self.root / "winpe/pxease-winpe-bootstrap.exe").write_bytes(changed)
        self.save()
        self.check(*args, "--signed-dnsmasq-sha256", digest, code=65, message="staged manifest")

    @unittest.skipUnless(shutil.which("zsh"), "license checks require zsh")
    def test_license_roots_and_directories_cannot_be_symbolic(self):
        alias = self.root.parent / "alias"
        alias.symlink_to(self.source)
        (self.root / "licenses").symlink_to(self.source / "licenses")
        for script in (
            "verify-third-party-licenses.sh",
            "verify-qualification-third-party-licenses.sh",
        ):
            for path in (alias, self.root):
                with self.subTest(script=script, path=path.name):
                    result = subprocess.run(
                        ["zsh", "-f", SCRIPTS / script, path],
                        capture_output=True, text=True,
                    )
                    self.assertEqual(result.returncode, 66, result.stderr or result.stdout)
                    reason = "root" if path == alias else "license directory"
                    self.assertIn(f"{reason} is missing or symbolic", result.stderr)


if __name__ == "__main__":
    if sys.argv[1:] == ["--source-only"]:
        with tempfile.TemporaryDirectory() as directory:
            RuntimeInputsTests.source = Path(directory) / "Synthetic ThirdParty"
            write_runtime_fixture(RuntimeInputsTests.source)
            unittest.main(argv=sys.argv[:1])
    else:
        unittest.main()

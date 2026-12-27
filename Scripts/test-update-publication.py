#!/usr/bin/env python3
"""Exercise local release preconditions without signing, key access, or publication."""

import base64
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SCRIPTS = Path(__file__).resolve().parent
# Public-only Wycheproof verification vector 2, ed25519_test.json in swift-crypto 3.15.1.
# Its signed message is a single byte (0x78). These tests do not need a signing key.
PIN = "fU0Of2FTpptiQrUiq77mhf2kQg+INLEIw72uNp71Sfo="
SIGNATURE = "2Ac3NY7eVIrLFz734Dmfgzkv6BJbLOh33nl12Lcm71sedmMigO44r60SEl6kS5Yb+S8ReMn6gZ0CCGmXW8vhCQ=="
NAMESPACE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
URL = "https://updates.example.test/release.zip"
VERSION = "1.0.0-rc.1"
BUILD = "125"
BUILD_TAG = f"<s:version>{BUILD}</s:version>"
VERSION_TAG = f"<s:shortVersionString>{VERSION}</s:shortVersionString>"


class UpdateArchiveTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        checker = os.environ.get("UPDATE_ARCHIVE_CHECKER")
        if checker:
            cls.checker = Path(checker).resolve()
        else:
            build = tempfile.TemporaryDirectory()
            cls.addClassCleanup(build.cleanup)
            cls.checker = Path(build.name) / "verify-update-archive"
            subprocess.run(["swiftc", SCRIPTS / "verify-update-archive.swift", "-o", cls.checker], check=True)

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="Release check ")
        self.addCleanup(temp.cleanup)
        self.archive = Path(temp.name) / "signed message"
        self.archive.write_bytes(b"x")
        self.feed = Path(temp.name) / "appcast.xml"
        self.appcast()

    def appcast(self, *, url=URL, signature=SIGNATURE, length="1", namespace=NAMESPACE, items=1,
                fields=BUILD_TAG + VERSION_TAG, attributes="", extra=""):
        # A different prefix must work as long as it identifies the Sparkle namespace.
        item = (f'<item>{fields}<enclosure url="{url}" length="{length}" '
                f'key:edSignature="{signature}" {attributes}/></item>')
        self.feed.write_text(
            f'<rss version="2.0" xmlns:s="{NAMESPACE}" xmlns:key="{namespace}">'
            f'<channel>{item * items}{extra}</channel></rss>',
            encoding="utf-8",
        )

    def verify(self, *, pin=PIN, ok=False):
        result = subprocess.run(
            [self.checker, self.feed, self.archive, URL, pin, VERSION, BUILD],
            capture_output=True, text=True, timeout=15,
        )
        self.assertEqual(result.returncode, 0 if ok else 65, result.stderr or result.stdout)
        self.assertNotIn(pin, result.stderr)
        self.assertNotIn(SIGNATURE, result.stderr)

    def test_valid_signature_for_the_expected_bytes(self):
        before = self.feed.read_bytes()
        self.verify(ok=True)
        self.assertEqual(self.feed.read_bytes(), before)
        self.assertEqual(self.archive.read_bytes(), b"x")

    def test_different_bytes_with_the_same_length(self):
        self.archive.write_bytes(b"y")
        self.verify()

    def test_wrong_or_malformed_project_key(self):
        for key in (base64.b64encode(bytes(range(32))).decode(), "missing"):
            with self.subTest(key_length=len(key)):
                self.verify(pin=key)

    def test_nonempty_signature_alone_is_insufficient(self):
        for value in ("present", "YQ==", base64.b64encode(bytes(64)).decode(), SIGNATURE[:-4] + "YQ=="):
            with self.subTest(size=len(value)):
                self.appcast(signature=value)
                self.verify()

    def test_wrong_enclosure_metadata(self):
        for fields in (dict(length="2"), dict(length="01"), dict(url=URL + ".other"),
                       dict(namespace="https://example.invalid/"), dict(items=0), dict(items=2)):
            with self.subTest(fields=fields):
                self.appcast(**fields)
                self.verify()

    def test_release_metadata_must_match_the_publisher(self):
        for fields in (
            "", BUILD_TAG, VERSION_TAG,
            BUILD_TAG + "<s:shortVersionString>1.0.0</s:shortVersionString>",
            "<s:version>124</s:version>" + VERSION_TAG,
            BUILD_TAG * 2 + VERSION_TAG, BUILD_TAG + VERSION_TAG * 2,
            "<version>125</version>" + VERSION_TAG,
            "<s:version><b>125</b></s:version>" + VERSION_TAG,
        ):
            with self.subTest(fields=fields):
                self.appcast(fields=fields)
                self.verify()

    def test_missing_publisher_arguments_fail_closed(self):
        result = subprocess.run(
            [self.checker, self.feed, self.archive, URL, PIN], capture_output=True, text=True, timeout=15
        )
        self.assertEqual(result.returncode, 64, result.stderr or result.stdout)
        self.assertNotIn(PIN, result.stderr)

    def test_legacy_enclosure_versions_must_agree(self):
        legacy = f's:version="{BUILD}" s:shortVersionString="{VERSION}"'
        self.appcast(fields="", attributes=legacy)
        self.verify(ok=True)
        self.appcast(attributes=legacy)
        self.verify(ok=True)
        for attributes in ('s:version="126"', 's:shortVersionString="0.1"'):
            with self.subTest(attributes=attributes):
                self.appcast(attributes=attributes)
                self.verify()

    def test_one_archive_cannot_qualify_another_item_or_channel(self):
        for extra in ("<item><title>Other update</title></item>", "</channel><channel>"):
            with self.subTest(extra=extra):
                self.appcast(extra=extra)
                self.verify()

    def test_unapproved_xml_structure(self):
        for xml in ("<root/>", "<!DOCTYPE rss>" + self.feed.read_text(encoding="utf-8"), "<rss>"):
            with self.subTest(size=len(xml)):
                self.feed.write_text(xml, encoding="utf-8")
                self.verify()

    def test_links_cannot_redirect_the_verified_inputs(self):
        for original in (self.feed, self.archive):
            with self.subTest(name=original.name):
                saved = original.with_suffix(".held")
                original.rename(saved)
                original.symlink_to(saved.name)
                self.verify()
                original.unlink()
                saved.rename(original)


class ReleaseSourceTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="Source check ")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.environment = dict(PATH="/usr/bin:/bin", HOME=str(self.root), GIT_CONFIG_NOSYSTEM="1",
                                GIT_CONFIG_GLOBAL="/dev/null", GIT_TERMINAL_PROMPT="0")
        self.git("init", "--quiet", "--template=")
        self.project = self.root / "project.yml"
        self.project.write_text("build: 125\n", encoding="utf-8")
        self.git("add", "project.yml")
        self.git("commit", "--quiet", "-m", "Test release inputs")
        self.commit = self.git("rev-parse", "HEAD")

    def git(self, *args):
        return subprocess.check_output(
            ["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", *args],
            cwd=self.root, env=self.environment, text=True,
        ).strip()

    def check(self, expected="", valid=False, directory=None):
        result = subprocess.run(
            ["/bin/zsh", "-f", "-c",
             'set -euo pipefail; source "$1"; ipxease_require_release_source "$2" "$3"; print -r -- "$REPLY"',
             "release-check", SCRIPTS / "distribution-config.zsh", directory or self.root, expected],
            cwd=self.root, env=self.environment, capture_output=True, text=True, timeout=15,
        )
        self.assertEqual(result.returncode, 0 if valid else 65, result.stderr or result.stdout)
        if valid:
            self.assertEqual(result.stdout.strip(), self.commit)

    def test_same_clean_commit_at_both_checks(self):
        self.check(valid=True)
        self.check(self.commit, valid=True)

    def test_changed_staged_and_committed_project(self):
        self.project.write_text("build: 126\n", encoding="utf-8")
        self.check(self.commit)
        self.git("add", "project.yml")
        self.check(self.commit)
        self.git("commit", "--quiet", "-m", "New source tip")
        self.check(self.commit)

    def test_untracked_input_and_nested_root(self):
        nested = self.root / "nested"
        nested.mkdir()
        self.check(directory=nested)
        (nested / "unexpected.swift").write_text("// new source\n", encoding="utf-8")
        self.check(self.commit)

    def test_publisher_forces_release_and_stops_on_generated_project_drift(self):
        # The only child scripts in this checkout are inert fixtures. No key,
        # signing tool, real build product or publication command is available.
        scripts = self.root / "Scripts"
        scripts.mkdir()
        for name in ("distribution-config.zsh", "publish-update.sh"):
            shutil.copyfile(SCRIPTS / name, scripts / name)
        (self.root / ".gitignore").write_text("dist/\n", encoding="utf-8")
        (scripts / "release-security.sh").write_text("pxe_require_team_id() { return 0; }\n", encoding="utf-8")
        key = scripts / "setup-sparkle-keys.sh"
        key.write_text(f'#!/bin/zsh\n[[ "$1" == --check ]] || exit 71\nprint -r -- "{PIN}"\n', encoding="utf-8")
        build = scripts / "build-app.sh"
        build.write_text(
            '#!/bin/zsh\n'
            '[[ "$CONFIGURATION" == Release && "$ARCHS" == "arm64 x86_64" && '
            '"$IPXEASE_REQUIRE_UNIVERSAL" == 1 ]] || exit 72\n'
            'print -r -- changed > "${0:A:h:h}/project.yml"\n',
            encoding="utf-8",
        )
        key.chmod(0o700)
        build.chmod(0o700)
        self.git("add", "Scripts", ".gitignore")
        self.git("commit", "--quiet", "-m", "Inert release handoffs")
        result = subprocess.run(
            ["/bin/zsh", "-f", scripts / "publish-update.sh", "--mode", "release",
             "--version", "1.0.0", "--build", "125"],
            cwd=self.root, capture_output=True, text=True, timeout=20,
            env=dict(self.environment, CONFIGURATION="Debug", TEAM_ID="A123456789",
                     SIGN_IDENTITY="fixture", INSTALLER_SIGN_IDENTITY="fixture", NOTARY_PROFILE="fixture",
                     SPARKLE_PRIVATE_KEY_FILE="unused", SPARKLE_FEED_URL="https://example.test/appcast.xml",
                     DOWNLOAD_URL_PREFIX="https://example.test/files/", CASK_HOMEPAGE_URL="https://example.test/"),
        )
        self.assertEqual(self.project.read_text(encoding="utf-8"), "changed\n")
        self.assertEqual(result.returncode, 65, result.stderr)
        self.assertIn("clean, committed Git working tree", result.stderr)


if __name__ == "__main__":
    unittest.main()

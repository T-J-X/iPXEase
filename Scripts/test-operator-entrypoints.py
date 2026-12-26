#!/usr/bin/env python3
"""Run disposable launcher fixtures. Never install, open an app or start PXE."""

import re
import subprocess
import tempfile
import unittest
from pathlib import Path


SCRIPTS = Path(__file__).resolve().parent
HASH = "99b99e41d0ce09ff0c2d1979213d948c9378c79ac7b9e87407ae636cb0d1ac3f"
# Resolve only fixture paths. No privileges are needed, even in a CI container.
STUBS = r"""
fixture_pkgutil() {
  if [[ "$1" == "--pkgs" ]]; then
    [[ "$RECEIPT" != error ]] || return 3
    print -r -- com.example.unrelated
    [[ "$RECEIPT" == absent ]] || print -r -- dev.pxestudio.local-helper.component
  elif [[ "$1" == "--pkg-info" ]]; then
    [[ "$RECEIPT" != absent && "$RECEIPT" != error ]] || return 1
    print -r -- "version: $RECEIPT"
  else
    return 97
  fi
}
fixture_plist() { print -r -- "$BUILD"; }
fixture_shasum() { print -r -- "$DIGEST  fixture"; }
fixture_installer() { print -r -- INSTALL_CALLED; exit 79; }
fixture_open() { print -r -- "OPEN:$#:$1"; return 23; }
"""


class OperatorEntrypoints(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="PXE launcher ")
        self.addCleanup(temp.cleanup)
        self.root = root = Path(temp.name)
        self.app = root / "Applications/PXE Studio.app"
        self.modern = root / "Applications/IPXease.app"
        scripts = root / "Scripts"
        scripts.mkdir()
        # The October launcher has a separate authenticated lookup contract.
        # Its own suite tests that policy. Here only observe the call boundary.
        (scripts / "installed-product.zsh").write_text(
            'ipxease_select_installed_app() { REPLY="$FIXTURE_APP"; [[ -d "$REPLY" ]]; }\n'
        )
        for name in ("install-everything.sh", "run.sh", "run-unattended.sh", "launch-installed-pxease.command"):
            source = (SCRIPTS / name).read_text()
            source = source.replace("EUID", "FIXTURE_UID")
            for prefix in ("/Applications/", "/Library/"):
                source = source.replace(prefix, str(root) + prefix)
            for command, stub in [
                ("/usr/sbin/installer", "fixture_installer"),
                ("/usr/sbin/pkgutil", "fixture_pkgutil"),
                ("/usr/libexec/PlistBuddy", "fixture_plist"),
                ("/usr/bin/shasum", "fixture_shasum"),
                ("/usr/bin/open", "fixture_open"),
            ]:
                source = source.replace(command, stub)
            self.assertNotIn("/usr/sbin/installer", source)
            self.assertNotIn("/usr/bin/open", source)
            target = scripts / name
            target.write_text("#!/bin/zsh -f\n" + STUBS + source)
            target.chmod(0o700)
        for lane in ("attended", "unattended"):
            runner = scripts / f"run-pass10-windows-{lane}-smb-build115.sh"
            runner.write_text('#!/bin/zsh -f\nprint -r -- "RUNNER:${PXE_PASS10_BUILD:-unset}"\n')
            runner.chmod(0o700)
        installer = (SCRIPTS / "install-everything.sh").read_text()
        relative = re.search(r'dist_root="\$project_root/(dist/[^"]+)"', installer).group(1)
        pkg = re.search(r'pkg_path="\$dist_root/([^"/]+\.pkg)"', installer).group(1)
        (root / relative).mkdir(parents=True)
        (root / relative / pkg).write_bytes(b"inert digest fixture")

    def invoke(self, name, *args, uid="0", receipt="absent", build="", digest=HASH):
        env = dict(PATH="/usr/bin:/bin", HOME=str(self.root), FIXTURE_APP=str(self.app),
                   FIXTURE_UID=uid, BUILD=build, RECEIPT=receipt, DIGEST=digest)
        return subprocess.run(["/bin/zsh", "-f", self.root / "Scripts" / name, *args],
                              env=env, cwd=self.root, stdin=subprocess.DEVNULL,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=5)

    def test_normal_launch_only_opens_once_as_current_user(self):
        self.app.mkdir(parents=True)
        result = self.invoke("run.sh", uid="501", receipt="116", build="116")
        self.assertEqual(result.returncode, 23, result.stdout)
        self.assertEqual(result.stdout.count("OPEN:"), 1)
        self.assertIn(f"OPEN:1:{self.app}", result.stdout)
        self.assertNotIn("INSTALL_CALLED", result.stdout)
        self.assertNotIn("RUNNER:", result.stdout)

    def test_missing_bundle_never_opens_an_app(self):
        result = self.invoke("run.sh", uid="501")
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertNotRegex(result.stdout, "OPEN:|INSTALL_CALLED|RUNNER:|Press any key")

    def test_help_and_bad_arguments_never_start_a_transaction(self):
        for name in ("run.sh", "run-unattended.sh", "install-everything.sh"):
            for arg, expected in [("--help", 0), ("--unknown", 64)]:
                with self.subTest(name=name, arg=arg):
                    result = self.invoke(name, arg)
                    self.assertEqual(result.returncode, expected, result.stdout)
                    self.assertNotRegex(result.stdout, "OPEN:|INSTALL_CALLED|RUNNER:")

    def test_root_cannot_launch_the_operator_gui(self):
        self.app.mkdir(parents=True)
        result = self.invoke("run.sh", receipt="115", build="115")
        self.assertEqual(result.returncode, 64, result.stdout)
        self.assertNotRegex(result.stdout, "OPEN:|INSTALL_CALLED|RUNNER:")

    def test_legacy_installer_requires_a_fresh_system_and_exact_bytes(self):
        for receipt in ("115", "116", "125", "error"):
            with self.subTest(receipt=receipt):
                result = self.invoke("install-everything.sh", receipt=receipt)
                self.assertEqual(result.returncode, 65, result.stdout)
                self.assertNotIn("INSTALL_CALLED", result.stdout)
        self.assertEqual(self.invoke("install-everything.sh", digest="0"*64).returncode, 66)
        # The installer stand-in always exits here, before any post-install work.
        self.assertEqual(self.invoke("install-everything.sh").returncode, 79)

    def test_partial_installs_block_legacy_package(self):
        for marker in (self.modern, self.app, self.root / "Library/Application Support/PXEase/peer-pair.plist",
                       self.root / "Library/LaunchDaemons/dev.pxestudio.daemon.plist"):
            marker.parent.mkdir(parents=True, exist_ok=True)
            marker.symlink_to("missing")
            with self.subTest(marker=marker.name):
                result = self.invoke("install-everything.sh")
                self.assertEqual(result.returncode, 65, result.stdout)
                self.assertNotIn("INSTALL_CALLED", result.stdout)
            marker.unlink()

    def test_retained_managed_state_without_receipts_is_not_a_fresh_host(self):
        # Ordinary uninstall forgets the receipts and keeps the managed library.
        # The historical package cannot authenticate its catalog compatibility.
        library = self.root / "Library/Application Support/PXE Studio"
        library.mkdir(parents=True)
        catalog = library / "catalog.sqlite3"
        catalog.write_bytes(b"retained, never opened by the wrapper")
        library.chmod(0)
        try:
            result = self.invoke("install-everything.sh")
            self.assertEqual(result.returncode, 65, result.stdout)
            self.assertIn(str(library), result.stdout)
            self.assertNotIn("INSTALL_CALLED", result.stdout)
        finally:
            library.chmod(0o700)
        self.assertEqual(catalog.read_bytes(), b"retained, never opened by the wrapper")

    def test_broken_support_roots_are_not_a_fresh_host(self):
        for name in ("PXEase", "PXE Studio"):
            marker = self.root / "Library/Application Support" / name
            marker.parent.mkdir(parents=True, exist_ok=True)
            marker.symlink_to("missing")
            with self.subTest(root=name):
                result = self.invoke("install-everything.sh")
                self.assertEqual(result.returncode, 65, result.stdout)
                self.assertIn(str(marker), result.stdout)
                self.assertNotIn("INSTALL_CALLED", result.stdout)
            marker.unlink()

    def test_unattended_never_installs_or_downgrades(self):
        for receipt, build in (("116", "116"), ("115", "125"), ("125", "115"), ("absent", ""), ("error", "")):
            with self.subTest(receipt=receipt, build=build):
                result = self.invoke("run-unattended.sh", receipt=receipt, build=build)
                self.assertEqual(result.returncode, 65, result.stdout)
                self.assertNotRegex(result.stdout, "INSTALL_CALLED|RUNNER:")
        result = self.invoke("run-unattended.sh", receipt="115", build="115")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("RUNNER:115", result.stdout)
        self.assertNotIn("INSTALL_CALLED", result.stdout)
        self.modern.mkdir(parents=True)
        refused = self.invoke("run-unattended.sh", receipt="115", build="115")
        self.assertEqual(refused.returncode, 65, refused.stdout)
        self.assertNotRegex(refused.stdout, "INSTALL_CALLED|RUNNER:")


if __name__ == "__main__":
    unittest.main()

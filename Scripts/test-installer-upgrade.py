#!/usr/bin/env python3
"""Check rendered package admission with inert fixtures, without running Installer."""

import subprocess
import tempfile
import unittest
from pathlib import Path


SCRIPTS = Path(__file__).resolve().parent
TEAM = "ABCDE12345"
STUBS = r"""
fixture_pkgutil() {
  if [[ "$1" == --pkgs ]]; then
    [[ "$RECEIPT" != unavailable ]] || return 1
    print -r -- com.example.unrelated
    [[ "$RECEIPT" == absent ]] || print -r -- dev.pxestudio.app.component
  elif [[ "$1" == --pkg-info && "$2" == dev.pxestudio.app.component ]]; then
    print -r -- "version: $RECEIPT"
    [[ "$RECEIPT" != failure ]]
  else
    return 97
  fi
}
fixture_plutil() {
  [[ "$2" == CFBundleVersion && "$6" == "$REPLY/Contents/Info.plist" ]] || return 97
  print -r -- "$INSTALLED"
}
require_catalog_compatible_install() {
  print -r -- "catalog:$incoming_catalog_reader"
  [[ "$CATALOG" == compatible ]] || return 65
}
"""


class InstallerUpgrade(unittest.TestCase):
    def invoke(self, *, incoming="125", installed=None, receipt="absent", legacy=False,
               catalog="compatible", private=False, trusted=True, both=False):
        with tempfile.TemporaryDirectory(prefix="IPXease installer ") as root:
            env = dict(HOME=root, PATH="/usr/bin:/bin", INSTALLED=installed or "",
                       RECEIPT=receipt, CATALOG=catalog, TRUSTED=str(trusted))
            command = ["/bin/zsh", "-f", "-c",
                       'source "$1"; pxe_render_installer_script "$2" "$3" 27 "$4" "$5"',
                       "fixture", SCRIPTS / "installer-rendering.zsh", SCRIPTS / "Installer/preinstall",
                       "" if private else TEAM, "a" * 64, incoming]
            options = dict(cwd=root, env=env, text=True, capture_output=True, timeout=5,
                           stdin=subprocess.DEVNULL)
            rendered = subprocess.run(command, **options)
            if rendered.returncode:
                return rendered

            # Keep only the pinned variables and the admission calls. The native
            # catalog verifier and installed bundle selector have separate suites.
            prefix, boundary, _ = rendered.stdout.partition("\nrecord_exists() {")
            self.assertTrue(boundary)
            assignments = prefix.split("if (( EUID != 0 )); then", 1)[0]
            checks = prefix.split("require_catalog_compatible_install() {", 1)[1].split("\n}\n", 1)[1]
            source = (assignments + STUBS + checks).replace("/Applications/", "$HOME/Applications/")
            source = source.replace("/usr/sbin/pkgutil", "fixture_pkgutil")
            source = source.replace("/usr/bin/plutil", "fixture_plutil")
            self.assertNotRegex(source, r"/(?:usr/)?s?bin/(?!awk\b|zsh\b)")
            fixture = Path(root) / "admission"
            fixture.write_text(source + '\nprint -r -- admitted\n')
            (Path(root) / "installed-product.zsh").write_text(
                'ipxease_select_installed_app() { [[ "$TRUSTED" == True ]] || return 65; '
                'REPLY="$app_path"; [[ -d "$REPLY" ]] || REPLY="$legacy_app_path"; }\n'
            )
            if installed is not None:
                for name in (("IPXease.app", "PXE Studio.app") if both else
                             ("PXE Studio.app" if legacy else "IPXease.app",)):
                    (Path(root) / "Applications" / name).mkdir(parents=True, exist_ok=True)
            return subprocess.run(["/bin/zsh", "-f", fixture], **options)

    def test_public_downgrade_refuses_either_installed_path_and_receipt(self):
        for case in (dict(installed="126"), dict(installed="126", legacy=True),
                     dict(installed="126", receipt="124"), dict(installed="124", receipt="126"),
                     dict(receipt="126"), dict(installed="1" + "0" * 30)):
            with self.subTest(case=case):
                result = self.invoke(**case)
                self.assertEqual(result.returncode, 65, result)
                self.assertIn("newer build", result.stderr)
                self.assertNotIn("admitted", result.stdout)

    def test_fresh_public_install_upgrade_and_same_build_repair_reach_catalog_gate(self):
        for case in ({}, dict(installed="9"), dict(installed="124", legacy=True),
                     dict(installed="125", receipt="125")):
            with self.subTest(case=case):
                result = self.invoke(**case)
                self.assertEqual(result.returncode, 0, result)
                self.assertEqual(result.stdout, "catalog:27\nadmitted\n")

    def test_invalid_or_untrusted_release_state_refuses_before_admission(self):
        for case in (dict(incoming=""), dict(incoming="125.0"), dict(incoming="0125"),
                     dict(installed=""), dict(installed="0"), dict(installed="12.4"),
                     dict(installed="124", trusted=False), dict(installed="124", both=True),
                     dict(receipt="unavailable"), dict(receipt="failure"), dict(receipt="invalid")):
            with self.subTest(case=case):
                result = self.invoke(**case)
                self.assertEqual(result.returncode, 65, result)
                self.assertNotIn("admitted", result.stdout)

    def test_audited_private_rollback_still_depends_on_catalog_compatibility(self):
        for private, incoming, installed in ((True, "", "126"), (False, "125", "124")):
            with self.subTest(private=private):
                accepted = self.invoke(private=private, incoming=incoming, installed=installed)
                self.assertEqual(accepted.stdout, "catalog:27\nadmitted\n")
                refused = self.invoke(private=private, incoming=incoming, installed=installed, catalog="newer")
                self.assertEqual(refused.returncode, 65, refused)
                self.assertEqual(refused.stdout, "catalog:27\n")


if __name__ == "__main__":
    unittest.main()

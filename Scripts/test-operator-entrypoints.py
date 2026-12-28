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


class InstalledBundleScans(unittest.TestCase):
    """Exercise the full selector with an inert bundle and simulated Developer ID metadata."""

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="IPXease lookup ")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.app = self.root / "Applications/IPXease.app"
        contents = self.app / "Contents"
        for path in ("MacOS/IPXease", "Library/LaunchServices/PXEStudioDaemon"):
            target = contents / path
            target.parent.mkdir(parents=True)
            target.write_bytes(b"inert fixture")
            target.chmod(0o700)
        (contents / "Info.plist").touch()
        (contents / "Current").symlink_to("MacOS")

        source = (SCRIPTS / "installed-product.zsh").read_text()
        source = source.replace("/Applications", "$HOME/Applications")
        source = source.replace('"/Library/', '"$HOME/Library/')
        source = source.replace(" /Library ||", ' "$HOME/Library" ||')
        source = source.replace("'/Library/Application Support'", '"$HOME/Library/Application Support"')
        self.assertNotRegex(source, r"""(?:^|[\s"'])/(?:Library|Applications)\b""")
        for utility in ("bin/launchctl", "bin/ls", "usr/bin/stat", "usr/bin/find",
                        "usr/bin/plutil", "usr/bin/codesign"):
            source = source.replace("/" + utility, "fixture_" + Path(utility).name)
        self.assertNotRegex(source, r"/(?:usr/)?s?bin/(?!awk\b|grep\b|printf\b|zsh\b)")
        stubs = r"""
fixture_launchctl() { print -r -- "program = $APP/Contents/Library/LaunchServices/PXEStudioDaemon"; }
fixture_stat() {
  case "$SCENARIO:$2:$3" in
    stat-directory:%Lp:"$APP") return 74 ;;
    stat-file:%Lp:"$APP/Contents/Info.plist") return 74 ;;
    partial-mode:%Lp:"$APP") print 755; return 74 ;;
    partial-owner:%Su:"$APP") print root; return 74 ;;
    partial-count:%l:*) print 1; return 74 ;;
    empty-mode:%Lp:"$APP") return 0 ;;
    writable-file:%Lp:"$APP/Contents/Info.plist") print 664; return ;;
    admin-parent:%Lp:"$HOME/Applications") print 775; return ;;
    admin-parent:%g:"$HOME/Applications") print 80; return ;;
  esac
  case "$2" in
    %Su) print root ;; %u) print 0 ;; %l) print 1 ;; %Lp) print 755 ;; *) return 97 ;;
  esac
}
fixture_ls() {
  print 'root wheel protected'
  if [[ "$SCENARIO" == entry-acl ]]; then
    /usr/bin/awk 'BEGIN {for (i=0; i<8192; i++) print "root wheel protected"}'
    print ' 0: user:operator allow write,delete'
  fi
  [[ "$SCENARIO" != entry-scan ]] || return 74
}
fixture_find() {
  local scan
  case " $* " in
    *' -user root '*) scan=owner ;;
    *' -perm -020 '*) scan=mode ;;
    *' -type l -print0 '*)
      scan=links
      print -rN -- "$APP/Contents/Current"
      [[ "$SCENARIO" != dangling ]] || print -rN -- "$APP/Contents/Missing"
      ;;
    *' -exec '*)
      scan=acl
      print 'root wheel protected'
      # A long ACL listing must not be passed to printf as one argument.
      if [[ "$SCENARIO" == mutable || "$SCENARIO" == large ]]; then
        /usr/bin/awk 'BEGIN {for (i=0; i<8192; i++) print "root wheel protected"}'
        [[ "$SCENARIO" != mutable ]] || print ' 0: user:operator allow write,delete'
      fi
      ;;
    *) return 97 ;;
  esac
  [[ "$SCENARIO" != "$scan" ]] || return 74
  [[ "$SCENARIO" != "${scan}-hit" ]] || print -r -- "$APP/Contents/Info.plist"
}
fixture_plutil() {
  if [[ "$SCENARIO" == partial-id && "$2" == CFBundleIdentifier ]]; then
    print dev.pxestudio.app
    return 74
  fi
  case "$2" in
    CFBundleExecutable) print IPXease ;; CFBundleIdentifier) print dev.pxestudio.app ;; *) return 97 ;;
  esac
}
fixture_codesign() {
  [[ "$1" != --verify ]] || return 0
  if [[ "$3" == */PXEStudioDaemon ]]; then print Identifier=dev.pxestudio.daemon
  else print Identifier=dev.pxestudio.app; fi
  print 'Authority=Developer ID Application: Fixture'
  print TeamIdentifier=ABCDE12345
}
"""
        self.selector = self.root / "selector.zsh"
        self.selector.write_text("set -eu\nunsetopt pipefail\n" + stubs + source +
                                 '\nif ipxease_select_installed_app; then print -r -- "$REPLY"; else exit $?; fi\n')

    def test_complete_scans_required_before_selecting_bundle(self):
        allowed = ("complete", "large", "admin-parent")
        for scenario in (
            *allowed, "owner", "mode", "links", "acl", "owner-hit", "mode-hit", "dangling", "mutable",
            "stat-directory", "stat-file", "partial-mode", "partial-owner", "partial-count", "empty-mode",
            "writable-file", "entry-scan", "entry-acl", "partial-id",
        ):
            with self.subTest(scenario=scenario):
                env = dict(PATH="/usr/bin:/bin", HOME=str(self.root), APP=str(self.app), SCENARIO=scenario)
                result = subprocess.run(["/bin/zsh", "-f", self.selector], cwd=self.root, env=env,
                                        stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=5)
                self.assertEqual(result.returncode, 0 if scenario in allowed else 65, result)
                self.assertEqual(result.stdout.strip(), str(self.app) if scenario in allowed else "")


if __name__ == "__main__":
    unittest.main()

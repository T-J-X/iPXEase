#!/usr/bin/env python3
"""Check rendered package admission with inert fixtures, without running Installer."""

import hashlib
import os
import plistlib
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


SCRIPTS = Path(__file__).resolve().parent
TEAM = "ABCDE12345"
PAIR = "Library/Application Support/PXEase/peer-pair.plist"
DAEMON = "Library/LaunchDaemons/dev.pxestudio.daemon.plist"
STUBS = r"""
fixture_pkgutil() {
  if [[ "$1" == --pkgs ]]; then
    [[ "$RECEIPT" != unavailable ]] || return 1
    print -r -- com.example.unrelated
    [[ "$PRIVATE_RECEIPT" == False ]] || print -r -- dev.pxestudio.local-helper.component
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


class RuntimeAdmission(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory(prefix="IPXease state ")
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.state = self.root / "Support" / "State"
        self.state.mkdir(parents=True)

    def check(self, expected=65, **probes):
        # Keep only the read-only guards. Never run launchctl or inspect host processes.
        install = (SCRIPTS / "Installer/preinstall").read_text().split(
            "require_offline_and_quiesce_runner() {", 1
        )[1].split("  if launch_output=", 1)[0]
        migration = (SCRIPTS / "product-migration.zsh").read_text()
        guards = {
            "install": "probe() {" + install + "\n}\nprobe",
            "migration": "\n".join(
                name + "() {" + migration.split(name + "() {", 1)[1].split("\n}\n", 1)[0] + "\n}"
                for name in ("assert_no_owned_processes", "assert_no_recovery_ledgers")
            ) + "\nassert_no_owned_processes\nassert_no_recovery_ledgers",
        }
        env = dict(APP="1", SERVICE="1", READ="ok", FIND="ok")
        env.update(probes)
        for name, guard in guards.items():
            with self.subTest(guard=name, probes=probes):
                guard = guard.replace("'/Library/Application Support/PXE Studio'", '"$support_root"')
                for tool in ("pgrep", "stat", "tr", "find"):
                    guard = guard.replace("/usr/bin/" + tool, "fixture_" + tool)
                self.assertNotRegex(guard, r"/(?:usr/)?s?bin/(?!cat\b)|/Library/Application Support/")
                source = r"""
set -euo pipefail
support_root="$PWD/Support" pair_root="$PWD/Pair"
exists() { [[ -e "$1" || -L "$1" ]]; }
trusted_directory() { [[ -d "$1" && ! -L "$1" ]] || exit 97; }
fail() { print -u2 -- "$*"; exit 65; }
fixture_stat() { case "$2" in %Su) print root ;; %Lp) print 755 ;; *) exit 97 ;; esac }
fixture_pgrep() { if [[ "$2" == *MacOS* ]]; then return "$APP"; else return "$SERVICE"; fi }
fixture_find() { [[ "$FIND" == ok ]] && /usr/bin/find "$@"; }
fixture_tr() { /usr/bin/tr "$@" && [[ "$READ" == ok ]]; }
""" + guard + "\nprint ADMITTED\n"
                result = subprocess.run(["/bin/zsh", "-f", "-c", source], cwd=self.root, env=env,
                                        capture_output=True, text=True, timeout=5)
                self.assertEqual(result.returncode, expected, result)
                self.assertEqual("ADMITTED" in result.stdout, expected == 0)

    def test_public_registration_requires_removal_without_automatic_bootout(self):
        # Isolate the read-only registration check. No launchd, real plist or filesystem mutation.
        body = (SCRIPTS / "Installer/preinstall").read_text().split(
            "require_offline_and_quiesce_runner() {", 1
        )[1]
        admission = body[body.index("  if launch_output="):body.index("  local registered_program")]
        admission = admission.replace("/bin/launchctl", "fixture_launchctl").replace("/usr/bin/stat", "fixture_stat")
        for forbidden in ("bootout", "/bin/launchctl", "/Library/", "/usr/bin/stat"):
            self.assertNotIn(forbidden, admission)
        probe = """
set -euo pipefail
legacy_daemon_plist="$PWD/absent"
fixture_launchctl() {
  [[ "$1" == print && "$2" == system/dev.pxestudio.daemon ]] || return 97
  case "$REGISTRATION" in
    active) print -r -- "  program = $PWD/fixture" ;;
    absent) print -r -- 'Could not find service "dev.pxestudio.daemon" in domain for system'; return 113 ;;
    *) return 91 ;;
  esac
}
fixture_stat() { exit 97; }
check_registration() {
  local launch_output query_status actual_program
""" + admission + "\n}\ncheck_registration\n"
        for state, code in [("active", 65), ("absent", 0), ("unknown", 65)]:
            for release in (True, False):
                with self.subTest(state=state, release=release):
                    result = subprocess.run(
                        ["/bin/zsh", "-f", "-c", probe], cwd=self.root,
                        env=dict(HOME=str(self.root), PATH=str(self.root), REGISTRATION=state,
                                 migration_team_identifier=TEAM if release else "",
                                 incoming_release_build="125" if release else ""),
                        capture_output=True, text=True, timeout=5,
                    )
                    self.assertEqual(result.returncode, code, result)
                    self.assertEqual("Remove Privileged Runner" in result.stderr, release and state == "active")

    def test_only_confirmed_process_absence_is_idle(self):
        self.check(expected=0)
        for status in ("0", "2", "3"):
            self.check(APP=status)
            self.check(SERVICE=status)

    def test_unreadable_or_active_state_blocks_replacement(self):
        mounts = self.state / "windows-mounts"
        mounts.mkdir()
        shares = self.state / "smb-shares.json"
        shares.write_text(" [ ]\n")
        self.check(expected=0)
        self.check(FIND="error")
        self.check(READ="partial")
        shares.write_text("[{}]")
        self.check()
        shares.unlink()
        (mounts / "pending").touch()
        self.check()

    def test_dangling_links_and_invalid_state_directories_are_not_absence(self):
        for leaf in ("dnsmasq-process.json", "http-process.json", "smb-shares.json", "windows-mounts"):
            with self.subTest(leaf=leaf):
                path = self.state / leaf
                path.symlink_to("missing")
                self.check()
                self.assertTrue(path.is_symlink())
                path.unlink()
        self.state.rmdir()
        self.state.symlink_to("missing")
        self.check()
        self.state.unlink()
        self.state.touch()
        self.check()


class InstallerUpgrade(unittest.TestCase):
    def invoke(self, *, incoming="125", installed=None, receipt="absent", legacy=False,
               catalog="compatible", private=False, trusted=True, both=False, recovery=False,
               reader="28", private_files=(), dangling=False, private_receipt=False):
        with tempfile.TemporaryDirectory(prefix="IPXease installer ") as root:
            env = dict(HOME=root, PATH="/usr/bin:/bin", INSTALLED=installed or "",
                       RECEIPT=receipt, CATALOG=catalog, TRUSTED=str(trusted),
                       RECOVERY=str(recovery), TEAM="" if private else TEAM,
                       PRIVATE_RECEIPT=str(private_receipt))
            command = ["/bin/zsh", "-f", "-c",
                       'source "$1"; pxe_render_installer_script "$2" "$3" "$6" "$4" "$5"',
                       "fixture", SCRIPTS / "installer-rendering.zsh", SCRIPTS / "Installer/preinstall",
                       "" if private else TEAM, "a" * 64, incoming, reader]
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
            source = source.replace('"/Library/', '"$HOME/Library/')
            self.assertNotRegex(source, r"""['"]/(?:Library|Applications)/""")
            source = source.replace("/usr/sbin/pkgutil", "fixture_pkgutil")
            source = source.replace("/usr/bin/plutil", "fixture_plutil")
            self.assertNotRegex(source, r"/(?:usr/)?s?bin/(?!awk\b|zsh\b)")
            fixture = Path(root) / "admission"
            fixture.write_text(source + '\nprint -r -- admitted\n')
            (Path(root) / "installed-product.zsh").write_text(
                'ipxease_select_installed_app() { [[ "$TRUSTED" == True ]] || return 65; '
                'REPLY="$app_path"; [[ -d "$REPLY" ]] || REPLY="$legacy_app_path"; }\n'
            )
            (Path(root) / "product-migration.zsh").write_text(
                '[[ "$1" == preflight ]] || exit 97\n'
                'if [[ -n "$TEAM" ]]; then [[ $# == 3 && "$2" == --team-id && "$3" == "$TEAM" ]] || exit 97\n'
                'else [[ $# == 1 ]] || exit 97; fi\n'
                '[[ "$RECOVERY" != True ]] || exit 65\n'
            )
            if installed is not None:
                for name in (("IPXease.app", "PXE Studio.app") if both else
                             ("PXE Studio.app" if legacy else "IPXease.app",)):
                    (Path(root) / "Applications" / name).mkdir(parents=True, exist_ok=True)
            markers = [Path(root) / name for name in private_files]
            for marker in markers:
                marker.parent.mkdir(parents=True, exist_ok=True)
                if dangling:
                    marker.symlink_to("missing")
                else:
                    marker.write_bytes(b"retained")
            result = subprocess.run(["/bin/zsh", "-f", fixture], **options)
            for marker in markers:
                if dangling:
                    self.assertEqual(marker.readlink(), Path("missing"))
                else:
                    self.assertEqual(marker.read_bytes(), b"retained")
            return result

    def test_public_package_refuses_private_or_partial_helper_state_before_replacement(self):
        for markers in ((PAIR,), (DAEMON,), (PAIR, DAEMON)):
            for dangling in (False, True):
                for state in ({}, dict(installed="124", private_receipt=True),
                              dict(installed="125", receipt="125", legacy=True)):
                    with self.subTest(markers=markers, dangling=dangling, state=state):
                        result = self.invoke(private_files=markers, dangling=dangling, **state)
                        self.assertEqual(result.returncode, 65, result)
                        self.assertIn("private installer", result.stderr)
                        self.assertIn("README.txt", result.stderr)
                        self.assertIn("retains managed data", result.stderr)
                        self.assertEqual(result.stdout, "")

    def test_private_replacement_and_a_stale_receipt_alone_still_reach_catalog_check(self):
        for state in (dict(private=True, incoming="", installed="126", private_files=(PAIR, DAEMON)),
                      dict(installed="125", receipt="125", private_receipt=True)):
            with self.subTest(state=state):
                result = self.invoke(**state)
                self.assertEqual(result.returncode, 0, result)
                self.assertEqual(result.stdout, "catalog:28\nadmitted\n")
                denied = self.invoke(**state, catalog="newer")
                self.assertEqual(denied.returncode, 65, denied)
                self.assertEqual(denied.stdout, "catalog:28\n")

    def test_pending_migration_refuses_both_lanes_before_identity_changes(self):
        for private in (True, False):
            with self.subTest(private=private):
                result = self.invoke(private=private, incoming="" if private else "125", recovery=True)
                self.assertEqual(result.returncode, 65, result)
                self.assertEqual(result.stdout, "catalog:28\n")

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
                self.assertEqual(result.stdout, "catalog:28\nadmitted\n")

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
            for reader in ("27", "28"):
                with self.subTest(private=private, reader=reader):
                    fields = dict(private=private, incoming=incoming, installed=installed, reader=reader)
                    accepted = self.invoke(**fields)
                    self.assertEqual(accepted.returncode, 0, accepted)
                    self.assertEqual(accepted.stdout, f"catalog:{reader}\nadmitted\n")
                    refused = self.invoke(**fields, catalog="newer")
                    self.assertEqual(refused.returncode, 65, refused)
                    self.assertEqual(refused.stdout, f"catalog:{reader}\n")


class QualificationBundle(unittest.TestCase):
    def test_private_bundle_covers_the_committed_sources(self):
        # Exercise only the read-only guard. Simulate a commit, never a checkout or an installer.
        builder = (SCRIPTS / "build-local-helper-installer.sh").read_text()
        guard, boundary, _ = builder.split("\nqualification_root=", 1)[1].partition("\narchived_marketing_version=")
        self.assertTrue(boundary)
        guard = guard.replace("/usr/bin/git", "fixture_git")
        guard = guard.replace("/usr/bin/python3 -I -", '"$1" -I -')
        self.assertNotRegex(guard, r"/(?:usr/)?s?bin/(?!awk\b|cmp\b|shasum\b)")
        source = r"""
set -euo pipefail
archived_app="$PWD" project_root="$PWD/Source tree"
require_file() { [[ -f "$1" ]] || exit 66; }
fixture_git() {
  [[ "$1" == -C && "$2" == "$project_root" ]] || return 97
  case "$3 $4" in
    "rev-parse HEAD") print -r -- "$COMMIT" ;;
    "rev-parse HEAD^{tree}"|"rev-parse $COMMIT^{tree}") print -r -- "$TREE" ;;
    "cat-file blob")
      [[ "$5" == "$COMMIT:"* ]] || return 97
      print -r -- "source ${5#*:}"
      [[ "$CASE" != interrupted ]] ;;
    *) return 97 ;;
  esac
}
qualification_root=""" + guard + '\nprint -r -- admitted\n'
        commit, tree = "a" * 40, "b" * 40
        # Derive the fixture from XcodeGen's producer independently of the verifier.
        project = (SCRIPTS.parent / "project.yml").read_text()
        phase = project.split('qualification_root="', 1)[1].split('done > SHA256SUMS', 1)[0]
        launchers = phase.split("for qualification_script in", 1)[1].split("; do", 1)[0]
        names = ["Scripts/" + name for name in re.findall(r"[\w.-]+\.(?:sh|swift)", launchers)]
        names.extend(re.findall(r'ditto "\$SRCROOT/(Sources/[^"]+)"', phase))
        self.assertIn('ditto "$SRCROOT/Resources/App/QualificationBundle/README.md"', phase)
        self.assertCountEqual(names, re.findall(r"^  ((?:Scripts|Sources)/[\w./-]+)", guard, re.M))
        launcher = "Scripts/run-q0-product-transaction.sh"
        self.assertIn(launcher, names)
        files = {name: f"source {name}\n" for name in names}
        files["README.md"] = "source Resources/App/QualificationBundle/README.md\n"
        files["SOURCE_IDENTITY"] = f"schema=1\ncommit={commit}\ntree={tree}\n"
        cases = ("current", "writable staging", "omitted", "duplicate", "stale", "conflicting identity",
                 "interrupted", "changed bytes", "hidden file", "extra directory", "manifest link",
                 "launcher link", "folder link", "bundle link", "resources link", "hard link",
                 "nonexecutable", "writable by group")
        for case in cases:
            with self.subTest(case=case), tempfile.TemporaryDirectory(prefix="IPXease qualification ") as root:
                bundle = Path(root) / "Contents/Resources/QualificationBundle"
                contents = files.copy()
                if case == "stale":
                    contents[launcher] = "earlier source\n"
                if case == "conflicting identity":
                    contents["SOURCE_IDENTITY"] += "commit=" + "c" * 40 + "\n"
                rows = [f"{hashlib.sha256(data.encode()).hexdigest()}  ./{name}\n"
                        for name, data in sorted(contents.items()) if case != "omitted" or name != launcher]
                if case == "duplicate":
                    rows.append(rows[-1])
                if case == "changed bytes":
                    contents[launcher] = "changed after sealing\n"
                contents["SHA256SUMS"] = "".join(rows)
                for name, data in contents.items():
                    item = bundle / name
                    item.parent.mkdir(parents=True, exist_ok=True)
                    item.write_text(data)
                    mode = 0o555 if name.endswith(".sh") else 0o444
                    item.chmod(mode | 0o200 if case == "writable staging" else mode)
                links = {"launcher link": bundle / launcher, "manifest link": bundle / "SHA256SUMS",
                         "folder link": bundle / "Scripts", "bundle link": bundle, "resources link": bundle.parent}
                if case in links:
                    target = links[case]
                    target.symlink_to(target.rename(Path(root) / "outside"))
                elif case == "hidden file":
                    (bundle / ".extra").touch()
                elif case == "extra directory":
                    (bundle / "Sources/extra").mkdir()
                elif case == "hard link":
                    os.link(bundle / launcher, Path(root) / "outside")
                elif case == "nonexecutable":
                    (bundle / launcher).chmod(0o444)
                elif case == "writable by group":
                    (bundle / launcher).chmod(0o775)
                result = subprocess.run(["/bin/zsh", "-f", "-c", source, "fixture", sys.executable],
                                        cwd=root,
                                        env=dict(HOME=root, PATH=root, COMMIT=commit, TREE=tree, CASE=case),
                                        capture_output=True, text=True, timeout=15, stdin=subprocess.DEVNULL)
                valid = case in ("current", "writable staging")
                if case == "changed bytes":
                    self.assertNotEqual(result.returncode, 0, result.stderr)
                else:
                    self.assertEqual(result.returncode, 0 if valid else 65, result.stderr)
                self.assertEqual("admitted" in result.stdout, valid)

    def test_permission_normalization_skips_links(self):
        builder = (SCRIPTS / "build-local-helper-installer.sh").read_text()
        for variable in ("archived_app", "payload_root"):
            with self.subTest(variable=variable), tempfile.TemporaryDirectory() as root:
                base = Path(root) / "Staging"
                base.mkdir()
                (base / "file").touch()
                (base / "link").symlink_to(base / "file")
                # Exercise the actual selection without executing chmod.
                command = next(line for line in builder.splitlines() if line.startswith(
                    f'/usr/bin/find -P "${variable}" '))
                selection, split, action = command.partition(" -exec ")
                self.assertTrue(split)
                self.assertEqual(action, "/bin/chmod u+rwX {} +")
                self.assertIn(selection, (f'/usr/bin/find -P "${variable}" ! -type l',
                                          f'/usr/bin/find -P "${variable}"'))
                paths = subprocess.check_output(["/bin/zsh", "-f", "-c", selection + " -print0"],
                                                env={variable: str(base)}, timeout=5)
                self.assertCountEqual(paths.decode().rstrip("\0").split("\0"), [str(base), str(base / "file")])


class PrivateArchive(unittest.TestCase):
    def setUp(self):
        builder = (SCRIPTS / "build-local-helper-installer.sh").read_text()
        archive = builder.split('"$xcodebuild_bin" archive ', 1)[1]
        self.arguments, _, after_archive = archive.partition("\n\n")
        self.guard, boundary, _ = after_archive.partition("for artifact in ")
        self.assertTrue(boundary)

    def test_private_archive_pins_an_empty_feed(self):
        setting = "PXE_STUDIO_SPARKLE_FEED_URL="
        self.assertEqual([arg for arg in self.arguments.split() if arg.startswith(setting)], [setting])

    def test_private_archive_requires_an_explicit_empty_feed(self):
        # Run only the archive guard against synthetic metadata, never Xcode or the builder.
        launcher = '/usr/bin/env -i DEVELOPER_DIR="$toolchain_root" /usr/bin/python3'
        guard = self.guard.replace(launcher, '"$2"')
        self.assertNotRegex(guard, r"/(?:usr/)?s?bin/")
        source = 'set -euo pipefail\narchived_app="$1"\n' + guard + '\nprint -r -- accepted\n'
        duplicate = plistlib.dumps({"SUFeedURL": ""}).replace(
            b"<dict>", b"<dict><key>SUFeedURL</key><string>fixture</string>"
        )
        cases = [("missing", None, 65), ("malformed", b"invalid", 65), ("duplicate", duplicate, 65)]
        for fmt in (plistlib.FMT_XML, plistlib.FMT_BINARY):
            for value in ("", "fixture", " ", "\n", False, b""):
                data = plistlib.dumps({"SUFeedURL": value}, fmt=fmt)
                cases.append((f"{fmt.name} {value!r}", data, 0 if value == "" else 65))
            cases.append((f"{fmt.name} missing key", plistlib.dumps({}, fmt=fmt), 65))
        with tempfile.TemporaryDirectory(prefix="IPXease archive ") as root:
            info = Path(root) / "Contents" / "Info.plist"
            info.parent.mkdir()
            for name, data, expected in cases:
                with self.subTest(case=name):
                    if data is not None:
                        info.write_bytes(data)
                    result = subprocess.run(["/bin/zsh", "-f", "-c", source, "fixture", root, sys.executable],
                                            cwd=root, env=dict(HOME=root, PATH=root), capture_output=True,
                                            text=True, timeout=5, stdin=subprocess.DEVNULL)
                    self.assertEqual(result.returncode, expected, result)
                    self.assertEqual(result.stdout, "accepted\n" if expected == 0 else "")
                    self.assertNotIn("fixture", result.stderr)


if __name__ == "__main__":
    unittest.main()

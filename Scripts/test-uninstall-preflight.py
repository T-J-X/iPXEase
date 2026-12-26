#!/usr/bin/env python3
"""Exercise only the read-only uninstall guards with inert host probes."""

from pathlib import Path
import re
import subprocess
import tempfile
import unittest


# No installer, launchctl, process scan or disk-image tool runs in this suite.
# Extract the two guard functions. Never source the privileged script.
SOURCE = Path(__file__).with_name("uninstall.sh").read_text(encoding="utf-8")
STUBS = r"""
set -euo pipefail
support_root="$PWD/Managed Library"
legacy_daemon_plist="$PWD/legacy.plist"
fixture_launchctl() {
    case "$LAUNCH" in
        active) return 0 ;;
        missing) print -u2 'Could not find service "dev.pxestudio.daemon" in domain for system' ;;
        other) print -u2 'Could not find service "other" in domain for system' ;;
        error) print -u2 'query failed' ;;
    esac
    return 113
}
fixture_pgrep() { return "$PROCESSES" }
fixture_hdiutil() {
    case "$IMAGES" in
        clear) print "framework: fixture" ;;
        mounted) print "$support_root/media" ;;
        error) return 1 ;;
        empty) return 0 ;;
    esac
}
fixture_find() {
    if [[ "$FIND" != ok ]]; then return 1; fi
    /usr/bin/find "$@"
}
fixture_mount() {
    case "$MOUNTS" in
        clear) print '/dev/fixture on / (apfs)' ;;
        active) print "/dev/fixture on $support_root (apfs)" ;;
        nested) print "/dev/fixture on $support_root/A B (apfs)" ;;
        sibling) print "/dev/fixture on $support_root-old (apfs)" ;;
        malformed) print "invalid mount report" ;;
        error) return 1 ;;
        empty) return 0 ;;
    esac
}
"""


def guard(name):
    body = re.search(rf"^{name}\(\) \{{\n.*?^\}}$", SOURCE, re.M | re.S).group()
    for path in ("/bin/launchctl", "/usr/bin/pgrep", "/usr/bin/hdiutil", "/sbin/mount", "/usr/bin/find"):
        body = body.replace(path, "fixture_" + Path(path).name)
    if any(path in body for path in ("/bin/rm", "/usr/sbin/", "bootout", "/usr/bin/sudo")):
        raise ValueError("guard contains more than a read-only probe")
    return body


class UninstallPreflightTests(unittest.TestCase):
    def test_guards_run_before_any_mutation(self):
        preflight, boundary, _ = SOURCE.partition("# Every refusal above is read-only.")
        self.assertTrue(boundary)
        self.assertRegex(preflight, r"(?m)^require_idle_runtime$")
        self.assertRegex(preflight, r"(?m)^ +refuse_managed_mounts$")
        self.assertNotIn("/bin/rm ", preflight)

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = Path(temporary.name)
        self.library = self.directory / "Managed Library"
        self.state = self.library / "State"
        self.state.mkdir(parents=True)
        self.marker = self.library / "retained-media"
        self.marker.write_bytes(b"retained")

    def check(self, name="require_idle_runtime", *, code=65, message="", **probes):
        script = STUBS + guard(name) + "\n" + name + "\n"
        env = dict(LAUNCH="missing", PROCESSES="1", IMAGES="clear", MOUNTS="clear", FIND="ok")
        env.update(probes)
        result = subprocess.run(["/bin/zsh", "-f", "-c", script], env=env, cwd=self.directory,
                                capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, code, result.stderr)
        self.assertIn(message, result.stderr)
        self.assertEqual(self.marker.read_bytes(), b"retained")

    def test_only_conclusive_absence_is_idle(self):
        self.check(code=0)
        for launch in ("active", "other", "error"):
            with self.subTest(launch=launch):
                self.check(LAUNCH=launch)
        for status in ("0", "2", "3"):
            with self.subTest(processes=status):
                self.check(PROCESSES=status)
        for images in ("mounted", "error", "empty"):
            with self.subTest(images=images):
                self.check(IMAGES=images)

    def test_installer_managed_helper_does_not_suggest_inapp_removal(self):
        (self.directory / "legacy.plist").write_bytes(b"fixture")
        self.check(LAUNCH="active", message="installer-managed")

    def test_active_or_unreadable_recovery_state(self):
        mounts = self.state / "windows-mounts"
        mounts.mkdir()
        shares = self.state / "smb-shares.json"
        shares.write_bytes(b" [ ] \n")
        self.check(code=0)
        self.check(FIND="error")
        shares.write_bytes(b"[{}]")
        self.check()
        shares.unlink()
        (mounts / "record").write_bytes(b"pending")
        self.check()

    def test_dangling_ledgers_prevent_uninstall(self):
        for leaf in ("dnsmasq-process.json", "http-process.json", "smb-shares.json", "windows-mounts"):
            with self.subTest(ledger=leaf):
                marker = self.state / leaf
                marker.symlink_to("missing")
                self.check()
                self.assertTrue(marker.is_symlink())
                marker.unlink()

    def test_purge_requires_complete_mount_inventory(self):
        for mounts in ("active", "nested", "error", "empty", "malformed", "sibling", "clear"):
            with self.subTest(mounts=mounts):
                self.check("refuse_managed_mounts", MOUNTS=mounts,
                           code=0 if mounts in ("sibling", "clear") else 65)


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
"""Exercise migration trap lifetime without root, bundles, journals or launchd."""

from pathlib import Path
import re
import subprocess
import unittest


SOURCE = (Path(__file__).resolve().parent / "product-migration.zsh").read_text()
INITIALIZER = "initialize_journal_root() {" + SOURCE.split(
    "initialize_journal_root() {", 1
)[1].split("\n}\n", 1)[0] + "\n}\n"
SCRIPT_TRAPS = "\n".join(re.findall(r"^trap .+$", SOURCE, re.MULTILINE))
DISPATCH = SOURCE.split('\ncase "$script_action" in\n', 1)[1]
DISPATCH = 'case "$script_action" in\n' + DISPATCH


def run_fixture(action="prepare", failure="", initializer=INITIALIZER,
                traps=SCRIPT_TRAPS):
    # Use the production initializer and dispatch. Host inspection and journal
    # mutation are inert stand-ins; the zsh trap lifetime remains real.
    initializer = initializer.replace("/usr/bin/stat", "fixture_stat")
    script = """set -euo pipefail
journal_root=/fixture/BrandingMigration
lock_identity=''
trusted_parents() { print -- TRUSTED_PARENTS; }
exists() { return 0; }
trusted_directory() { print -- TRUSTED_JOURNAL; }
fixture_stat() { print -- 700; }
fail() { print -u2 -- "$*"; exit 65; }
acquire_lock() { lock_identity=fixture; print -- LOCK_ACQUIRED; }
cleanup() {
  local exit_status=$?
  trap - EXIT HUP INT TERM
  print -- "CLEANUP:$exit_status:$lock_identity"
  exit "$exit_status"
}
""" + initializer + """
prepare_migration() {
  initialize_journal_root
  print -- PREPARE_AFTER_INITIALIZATION
""" + failure + """
  print -- PREPARED_RECORD_PUBLISHED
}
retire_migration() {
  initialize_journal_root
  print -- RETIRED_RECORD_PUBLISHED
}
rollback_migration() {
  initialize_journal_root
  print -- ROLLBACK_RECORD_PUBLISHED
}
""" + traps + '\nscript_action=' + action + "\n" + DISPATCH + "\nprint -- SCRIPT_ACTION_FINISHED\n"
    return subprocess.run(
        ["/bin/zsh", "-f"], input=script, text=True, capture_output=True,
        timeout=3, env={"PATH": "/usr/bin:/bin:/usr/sbin:/sbin"},
    )


class MigrationTrapScopeTests(unittest.TestCase):
    def test_prepare_publishes_record_before_script_cleanup(self):
        result = run_fixture()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines(), [
            "TRUSTED_PARENTS", "TRUSTED_JOURNAL", "LOCK_ACQUIRED",
            "PREPARE_AFTER_INITIALIZATION", "PREPARED_RECORD_PUBLISHED",
            "SCRIPT_ACTION_FINISHED", "CLEANUP:0:fixture",
        ])

    def test_other_actions_finish_before_script_cleanup(self):
        for action, marker in (("retire", "RETIRED_RECORD_PUBLISHED"),
                               ("rollback", "ROLLBACK_RECORD_PUBLISHED")):
            with self.subTest(action=action):
                result = run_fixture(action)
                self.assertEqual(result.returncode, 0, result.stderr)
                lines = result.stdout.splitlines()
                self.assertIn(marker, lines)
                self.assertEqual(lines[-2:], ["SCRIPT_ACTION_FINISHED", "CLEANUP:0:fixture"])

    def test_explicit_refusal_retains_failure_status_and_cleans_once(self):
        result = run_fixture(failure="  fail fixture-refusal")
        self.assertEqual(result.returncode, 65, result.stderr)
        self.assertIn("PREPARE_AFTER_INITIALIZATION", result.stdout)
        self.assertNotIn("PREPARED_RECORD_PUBLISHED", result.stdout)
        self.assertNotIn("SCRIPT_ACTION_FINISHED", result.stdout)
        self.assertEqual(result.stdout.splitlines()[-1], "CLEANUP:65:fixture")
        self.assertEqual(result.stdout.count("CLEANUP:"), 1)

    def test_signals_keep_existing_exit_status_and_cleanup(self):
        for signal_name, expected in (("HUP", 129), ("INT", 130), ("TERM", 143)):
            with self.subTest(signal_name=signal_name):
                result = run_fixture(failure="  kill -" + signal_name + " $$")
                self.assertEqual(result.returncode, expected, result.stderr)
                self.assertNotIn("PREPARED_RECORD_PUBLISHED", result.stdout)
                self.assertEqual(result.stdout.splitlines()[-1], "CLEANUP:" + str(expected) + ":fixture")
                self.assertEqual(result.stdout.count("CLEANUP:"), 1)

    def test_prior_function_scope_trap_reproduces_false_success(self):
        historical = INITIALIZER.replace("  acquire_lock\n", "  trap cleanup EXIT\n  acquire_lock\n", 1)
        result = run_fixture(initializer=historical, traps="")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("LOCK_ACQUIRED", result.stdout)
        self.assertNotIn("PREPARE_AFTER_INITIALIZATION", result.stdout)
        self.assertNotIn("PREPARED_RECORD_PUBLISHED", result.stdout)
        self.assertEqual(result.stdout.splitlines()[-1], "CLEANUP:0:fixture")


if __name__ == "__main__":
    unittest.main(verbosity=2)

#!/usr/bin/env python3
"""Test the builder's exact publication/EXIT lifecycle with owned small files."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

PAYLOAD = bytes(range(256)) * 128  # 32 KiB; deliberately not an installer.
MAXIMUM_OBSERVATION_BYTES = 65_536
BUILDER = Path(__file__).resolve().with_name("build-local-helper-installer.sh")
SOURCE = ""
SOURCE_SHA256 = ""
PUBLICATION = ""
CLEANUP = ""
CALLER = ""
TRAP = ""
OPTIONS = ""
OBSERVATIONS = []


def digest(data):
    return hashlib.sha256(data).hexdigest()


def extract_function(source, name):
    start = re.search(r"(?m)^" + re.escape(name) + r"\(\) \{\n", source)
    if start is None:
        raise ValueError("Missing production function: " + name)
    end = source.find("\n}\n", start.end())
    if end == -1:
        raise ValueError("Missing exact top-level function terminator: " + name)
    return source[start.start():end + 3]


def one_line(source, pattern):
    matches = re.findall(pattern, source, flags=re.M)
    if len(matches) != 1:
        raise ValueError("Expected exactly one production line: " + pattern)
    return matches[0]


def identity(path):
    value = path.lstat()
    return value.st_dev, value.st_ino, value.st_uid, stat.S_IMODE(value.st_mode)


def remove_owned_directory(path, expected):
    if not os.path.lexists(path):
        return
    if path.is_symlink() or not path.is_dir() or identity(path) != expected:
        raise RuntimeError("Refusing changed fixture cleanup binding: " + str(path))
    shutil.rmtree(path)


def bounded_bytes(path):
    value = path.lstat()
    if not stat.S_ISREG(value.st_mode) or value.st_size > MAXIMUM_OBSERVATION_BYTES:
        raise RuntimeError("Unexpected synthetic fixture file: " + str(path))
    return path.read_bytes()


class OwnedProcessNotDrained(RuntimeError):
    pass


def process_group_drained(process, signal_group):
    try:
        if process.poll() is None:
            return False
    except BaseException:
        return False
    try:
        signal_group(process.pid, 0)
    except ProcessLookupError:
        return True
    except BaseException:
        return False
    return False


def run_owned_process(command, ownership, launcher=subprocess.Popen, signal_group=os.killpg):
    process = None
    timed_out = False
    stdout, stderr = "", ""
    failure = None
    # Install the conservative launch intent before requesting a child. If a
    # constructor is interrupted without returning its handle, retain fixtures.
    ownership.update(drained=False, pid=None)
    try:
        process = launcher(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           text=True, start_new_session=True)
        ownership["pid"] = process.pid
        stdout, stderr = process.communicate(timeout=10)
    except subprocess.TimeoutExpired:
        timed_out = True
    except BaseException as error:
        failure = error
    finally:
        # Every exceptional exit gets the same bounded physical drain. Repeated
        # interruption, signal errors or communicate failures cannot fall through
        # to fixture deletion with unproven worker/group lifetime.
        if process is not None:
            for requested_signal in (signal.SIGTERM, signal.SIGKILL):
                if process_group_drained(process, signal_group):
                    break
                try:
                    signal_group(process.pid, requested_signal)
                except ProcessLookupError:
                    pass
                except BaseException:
                    pass
                try:
                    stdout, stderr = process.communicate(timeout=2)
                except BaseException:
                    pass
            ownership["drained"] = process_group_drained(process, signal_group)
    if not ownership["drained"]:
        raise OwnedProcessNotDrained("Owned fixture worker/group completion is unproven; retain fixture roots") from failure
    if failure is not None:
        raise failure
    return process.returncode, stdout, stderr, timed_out


def cleanup_fixture_roots(roots, ownership):
    if not ownership["drained"]:
        print(json.dumps({"status": "FIXTURE_ROOTS_QUARANTINED",
                          "ownedProcessPID": ownership["pid"],
                          "rootPaths": [str(path) for path, expected in roots],
                          "requiredAction": "Prove owned fixture worker/group absence before removing exact retained roots."}),
              file=sys.stderr)
        return False
    for path, expected in roots:
        remove_owned_directory(path, expected)
    return True


DRIVER_SETUP = r"""
staged_package_path="$1"
package_path="$2"
staging_root="$3"
fixture_mode="$4"
fixture_cmp_proof="$5"
staging_identity="$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$staging_root")"
package_publish_root=""
package_publish_identity=""
if [[ "$fixture_mode" == cmp_mismatch ]]; then
  # Interpose only this fixture's comparison boundary. The real cmp receives
  # actual unequal files; neither production function is edited or simulated.
  function /usr/bin/cmp() {
    [[ "$1" == -s && "$2" == "$staged_package_path" &&
       "$3" == "$package_publish_root/completed.pkg" ]] || return 91
    /usr/bin/printf '%s' 'fixture-copy-mismatch' >> "$3"
    local fixture_cmp_exit
    if command /usr/bin/cmp "$@"; then
      fixture_cmp_exit=0
    else
      fixture_cmp_exit=$?
    fi
    /usr/bin/python3 - "$fixture_cmp_proof" "$2" "$3" "$fixture_cmp_exit" <<'FIXTURE_CMP_PROOF'
import hashlib, json, os, sys
def observed(path):
    size = os.stat(path).st_size
    if size > 65536:
        raise RuntimeError("fixture comparison exceeded its small-file bound")
    with open(path, "rb") as source:
        return dict(byteCount=size, sha256=hashlib.sha256(source.read()).hexdigest())
with open(sys.argv[1], "x") as output:
    json.dump(dict(realCmpExitCode=int(sys.argv[4]), source=observed(sys.argv[2]),
                   stagedCopy=observed(sys.argv[3])), output)
FIXTURE_CMP_PROOF
    return "$fixture_cmp_exit"
  }
fi
"""


@unittest.skipUnless(sys.platform == "darwin", "The production zsh/Darwin rename lane is macOS only.")
class PackagePublicationExitCleanupTests(unittest.TestCase):
    def run_case(self, mode):
        self.assertEqual(digest(BUILDER.read_bytes()), SOURCE_SHA256)
        case_root = Path(tempfile.mkdtemp(prefix="ipxease-publication-exit-fixture.", dir="/private/tmp"))
        case_identity = identity(case_root)
        staging = Path(tempfile.mkdtemp(prefix="pxease-local-helper.fixture.", dir="/private/tmp"))
        staging_identity = identity(staging)
        observation = {"case": mode}
        ownership = {"drained": True, "pid": None}
        try:
            source = staging / "synthetic-source.pkg"
            source.write_bytes(PAYLOAD)
            destination = case_root / "synthetic-final.pkg"
            unrelated = case_root / ".ipxease-package-publish.unrelated"
            unrelated.mkdir(mode=0o700)
            unrelated_marker = unrelated / "marker"
            unrelated_marker.write_bytes(b"unrelated-owned-fixture")
            unrelated_identity = identity(unrelated)
            source_target = case_root / "source-link-target"
            if mode == "source_missing":
                source.unlink()
            elif mode == "source_directory":
                source.unlink()
                source.mkdir()
            elif mode == "source_symlink":
                source.unlink()
                source_target.write_bytes(PAYLOAD)
                source.symlink_to(source_target)
            elif mode == "copy_denied":
                source.chmod(0o000)
            previous_destination = b"existing-destination-must-survive"
            if mode == "existing_destination":
                destination.write_bytes(previous_destination)
            proof = case_root / "cmp-proof.json"
            driver = case_root / "driver.zsh"
            # Options, functions, trap and caller are taken verbatim from the
            # reviewed builder. No set +e/status-capture wrapper masks caller
            # errexit behavior. Successful EOF also exercises ordinary EXIT.
            driver.write_text("#!/bin/zsh\n" + OPTIONS + "\n" + PUBLICATION + "\n" +
                              CLEANUP + "\n" + DRIVER_SETUP + "\n" + TRAP + "\n" +
                              CALLER + "\nprint -r -- publication-finished\n")
            code, stdout, stderr, timed_out = run_owned_process(
                ["/bin/zsh", "-f", str(driver), str(source), str(destination),
                 str(staging), mode, str(proof)], ownership)
            publication_stages = sorted(path.name for path in case_root.iterdir()
                                        if path.name.startswith(".ipxease-package-publish.")
                                        and path != unrelated)
            observation.update(exitCode=code, stdout=stdout, stderr=stderr,
                               timedOut=timed_out, ownedInternalStageExists=os.path.lexists(staging),
                               residualPublicationStages=publication_stages,
                               unrelatedIdentityPreserved=identity(unrelated) == unrelated_identity,
                               unrelatedMarkerPreserved=bounded_bytes(unrelated_marker) == b"unrelated-owned-fixture",
                               destinationExists=os.path.lexists(destination))
            if destination.exists() and destination.is_file() and not destination.is_symlink():
                observation["destinationSHA256"] = digest(bounded_bytes(destination))
            if source_target.exists():
                observation["sourceLinkTargetPreserved"] = bounded_bytes(source_target) == PAYLOAD
            if proof.exists():
                observation["realComparison"] = json.loads(bounded_bytes(proof))
            self.assertFalse(timed_out, "Owned fixture process exceeded its bound")
            self.assertTrue(observation["unrelatedIdentityPreserved"])
            self.assertTrue(observation["unrelatedMarkerPreserved"])
            self.assertFalse(observation["ownedInternalStageExists"], "Actual caller skipped EXIT cleanup")
            self.assertEqual(publication_stages, [], "Owned publication stage leaked")
            if mode == "success":
                self.assertEqual(code, 0)
                self.assertEqual(bounded_bytes(destination), PAYLOAD)
                self.assertIn("publication-finished", stdout)
            else:
                self.assertNotEqual(code, 0)
                self.assertNotIn("publication-finished", stdout)
                if mode == "existing_destination":
                    self.assertEqual(code, 1, "Preserve the final publication Python failure status")
                    self.assertEqual(bounded_bytes(destination), previous_destination)
                else:
                    self.assertFalse(os.path.lexists(destination))
                    expected_code = 1 if mode == "copy_denied" else 65
                    self.assertEqual(code, expected_code)
                if mode == "source_symlink":
                    self.assertTrue(observation["sourceLinkTargetPreserved"])
                if mode == "cmp_mismatch":
                    compared = observation["realComparison"]
                    self.assertEqual(compared["realCmpExitCode"], 1)
                    self.assertNotEqual(compared["source"]["sha256"], compared["stagedCopy"]["sha256"])
                    self.assertEqual(compared["source"]["byteCount"], len(PAYLOAD))
                    self.assertGreater(compared["stagedCopy"]["byteCount"], len(PAYLOAD))
            observation["status"] = "PASS"
        except BaseException:
            observation["status"] = "FAIL"
            raise
        finally:
            # Teardown owns only these two newly created, identity-bound roots;
            # it never sweeps or reconciles real builder staging directories.
            observation["ownedProcessDrainProven"] = ownership["drained"]
            observation["ownedProcessPID"] = ownership["pid"]
            if not cleanup_fixture_roots([(staging, staging_identity), (case_root, case_identity)], ownership):
                observation["quarantineRequiresReview"] = [
                    {"path": str(staging), "identity": staging_identity},
                    {"path": str(case_root), "identity": case_identity}
                ]
            observation["fixtureRootsAbsentAfterTeardown"] = not os.path.lexists(staging) and not os.path.lexists(case_root)
            OBSERVATIONS.append(observation)
        self.assertEqual(digest(BUILDER.read_bytes()), SOURCE_SHA256)

    def test_successful_publication_cleans_both_owned_stages(self):
        self.run_case("success")

    def test_missing_source_runs_exit_cleanup(self):
        self.run_case("source_missing")

    def test_directory_source_runs_exit_cleanup(self):
        self.run_case("source_directory")

    def test_linked_source_preserves_target_and_runs_exit_cleanup(self):
        self.run_case("source_symlink")

    def test_existing_destination_survives_with_exact_python_failure_status(self):
        self.run_case("existing_destination")

    def test_real_cmp_mismatch_fails_closed_and_runs_exit_cleanup(self):
        self.run_case("cmp_mismatch")

    @unittest.skipIf(os.geteuid() == 0, "Root can read mode000; run the unprivileged builder fixture.")
    def test_actual_copy_failure_runs_exit_cleanup(self):
        self.run_case("copy_denied")


class PortablePublicationLifecycleTests(unittest.TestCase):
    def test_cleanup_requires_verified_identity_and_checks_both_stages(self):
        # Use the exact EXIT function with inert probes and a removal recorder.
        # The intentionally invalid second path makes the second check visible
        # without touching /private/tmp or emulating Darwin's rename primitive.
        setup = r"""
package_publish_root="$1"
package_publish_identity="$2"
staging_root="no-internal-stage"
observed="$3"
probe_status="$4"
removal_status="$5"
function /usr/bin/stat() {
  [[ "$3" == "$package_publish_root" ]] || return 90
  print -rn -- "$observed"
  return "$probe_status"
}
function /bin/rm() {
  [[ "$1" == -rf && "$2" == -- && "$3" == "$package_publish_root" ]] || return 91
  print -r -- removal-requested
  return "$removal_status"
}
"""
        root = Path(tempfile.mkdtemp(prefix="ipxease-cleanup-guard."))
        binding = identity(root)
        ownership = {"drained": True, "pid": None}
        driver = "\n".join((OPTIONS, CLEANUP, setup, TRAP, "exit 73"))
        pin = "5:77:1000:700"
        try:
            for captured, observed, probe, removal, expected in (
                (pin, pin, 0, 0, True),
                (pin, pin, 0, 1, True),
                (pin, "5:78:1000:700", 0, 0, False),
                ("", "", 0, 0, False),
                ("", "", 71, 0, False),
                (pin, pin, 71, 0, False),
            ):
                # An undrained child must abort the loop before ownership can be reset.
                code, out, err, timed_out = run_owned_process(
                    ["/bin/zsh", "-f", "-c", driver, "fixture", str(root), captured, observed,
                     str(probe), str(removal)], ownership)
                with self.subTest(captured=captured, observed=observed, probe=probe, removal=removal):
                    self.assertFalse(timed_out)
                    self.assertEqual(code, 73, err)
                    self.assertEqual("removal-requested" in out, expected)
                    self.assertIn("unexpected staging path", err)
        finally:
            cleanup_fixture_roots([(root, binding)], ownership)

    def test_interrupted_wait_terminates_and_reaps_actual_owned_worker(self):
        original_communicate = subprocess.Popen.communicate
        calls = []

        def interrupted_once(process, *args, **kwargs):
            calls.append(True)
            if len(calls) == 1:
                raise KeyboardInterrupt("controlled fixture interruption")
            return original_communicate(process, *args, **kwargs)

        ownership = {"drained": True, "pid": None}
        with mock.patch.object(subprocess.Popen, "communicate", interrupted_once):
            with self.assertRaises(KeyboardInterrupt):
                run_owned_process(["/bin/sleep", "30"], ownership)
        self.assertTrue(ownership["drained"])
        self.assertIsNotNone(ownership["pid"])

    def test_unproven_worker_completion_quarantines_roots(self):
        class UndrainedWorker:
            pid = 999999999  # Never sent to the OS; all signals are injected.
            returncode = None

            def poll(self):
                return None

            def communicate(self, timeout):
                raise RuntimeError("controlled fixture wait failure")

        def denied_signal(pid, requested_signal):
            raise PermissionError("controlled fixture signal failure")

        ownership = {"drained": True, "pid": None}
        with self.assertRaises(OwnedProcessNotDrained):
            run_owned_process(["never-launched"], ownership,
                              launcher=lambda *args, **kwargs: UndrainedWorker(),
                              signal_group=denied_signal)
        self.assertFalse(ownership["drained"])
        with mock.patch(__name__ + ".remove_owned_directory") as removed, \
             mock.patch("sys.stderr", new_callable=io.StringIO) as diagnostic:
            self.assertFalse(cleanup_fixture_roots([(Path("never-delete"), ())], ownership))
            removed.assert_not_called()
            receipt = json.loads(diagnostic.getvalue())
            self.assertEqual(receipt["status"], "FIXTURE_ROOTS_QUARANTINED")
            self.assertEqual(receipt["rootPaths"], ["never-delete"])


def publication_verdict(result, source_unchanged, require_complete):
    if not source_unchanged or not result.wasSuccessful() or result.testsRun <= len(result.skipped):
        return "FAIL", 1
    if result.skipped:
        return "PARTIAL", 1 if require_complete else 0
    return "PASS", 0


def main():
    global BUILDER, SOURCE, SOURCE_SHA256, PUBLICATION, CLEANUP, CALLER, TRAP, OPTIONS
    arguments = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    arguments.add_argument("--builder", type=Path, default=BUILDER,
                           help="Source-only fixture input; never invokes the complete builder.")
    arguments.add_argument("--result-json", type=Path,
                           help="Optional exclusive diagnostic output, outside fixture cleanup.")
    arguments.add_argument("--require-complete", action="store_true",
                           help="Fail the native gate when any publication case is skipped.")
    options = arguments.parse_args()
    BUILDER = options.builder
    original = BUILDER.read_bytes()
    SOURCE = original.decode("utf-8")
    SOURCE_SHA256 = digest(original)
    PUBLICATION = extract_function(SOURCE, "publish_completed_package")
    CLEANUP = extract_function(SOURCE, "cleanup")
    OPTIONS = one_line(SOURCE, r"^set -euo pipefail$")
    TRAP = one_line(SOURCE, r"^trap cleanup EXIT$")
    CALLER = one_line(SOURCE, r'^publish_completed_package "\$staged_package_path" "\$package_path"(?: \|\| exit \$\?)?$')
    suite = unittest.TestSuite(unittest.defaultTestLoader.loadTestsFromTestCase(case)
                               for case in (PortablePublicationLifecycleTests, PackagePublicationExitCleanupTests))
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    executed = result.testsRun - len(result.skipped)
    unchanged = BUILDER.read_bytes() == original
    status, exit_code = publication_verdict(result, unchanged, options.require_complete)
    print(f"Publication cleanup {status} ({executed} executed, {len(result.skipped)} skipped).",
          file=sys.stderr)
    if not unchanged:
        print("Builder source changed during the fixture run.", file=sys.stderr)
    if options.result_json is not None:
        with options.result_json.open("x") as output:
            json.dump({"status": status,
                       "sourceSHA256": SOURCE_SHA256,
                       "extractedPublicationSHA256": digest(PUBLICATION.encode()),
                       "extractedCleanupSHA256": digest(CLEANUP.encode()),
                       "extractedCaller": CALLER, "extractedTrap": TRAP, "extractedOptions": OPTIONS,
                       "testsRun": result.testsRun, "executedCount": executed, "skippedCount": len(result.skipped),
                       "observations": OBSERVATIONS,
                       "sourceUnchanged": unchanged,
                       "scope": "Synthetic small internal-storage files; no build/package/install/USB action."},
                      output, indent=2)
            output.write("\n")
    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())

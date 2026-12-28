#!/usr/bin/env python3
"""Regression checks for source review versus full payload verification."""

from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET

from runtime_test_fixture import WINPE, write_runtime_fixture


class PortableGateTests(unittest.TestCase):
    def setUp(self):
        sandbox = tempfile.TemporaryDirectory(prefix="IPXease gate ")
        self.addCleanup(sandbox.cleanup)
        self.root = Path(sandbox.name)
        scripts = self.root / "Scripts"
        scripts.mkdir()
        for name in ("check-portable.py", "verify-runtime-inputs.py"):
            shutil.copyfile(Path(__file__).with_name(name), scripts / name)
        self.gate = scripts / "check-portable.py"
        # Stop at the first test process. No Swift build or nested suite starts.
        (scripts / "test-runtime-inputs.py").write_text(
            "import sys\nprint('runtime test arguments', sys.argv[1:])\nsys.exit(78)\n",
            encoding="utf-8",
        )
        self.inputs = self.root / "Resources/App/ThirdParty"
        self.inputs.parent.mkdir(parents=True)
        manifest = write_runtime_fixture(self.inputs)
        self.bootstrap = self.inputs / manifest["components"][WINPE]["binaryPath"]

    def gate_result(self, *arguments, status):
        result = subprocess.run(
            [sys.executable, "-B", self.gate, *arguments], cwd=self.root,
            text=True, capture_output=True, timeout=20,
        )
        self.assertEqual(result.returncode, status, result.stderr or result.stdout)
        self.assertNotIn("Source checks passed", result.stdout)
        return result

    def test_default_checks_real_root_and_never_selects_fixture_mode(self):
        result = self.gate_result(status=78)
        self.assertIn("Verified 9 source runtime payloads.", result.stdout)
        self.assertIn("runtime test arguments []", result.stdout)
        self.bootstrap.write_bytes(b"changed")
        self.assertIn("SHA-256 mismatch", self.gate_result(status=65).stderr)
        self.bootstrap.unlink()
        self.assertIn("missing or irregular", self.gate_result(status=65).stderr)

    def test_source_mode_is_explicit_and_does_not_mask_failure(self):
        self.bootstrap.unlink()
        result = self.gate_result("--source-only", status=78)
        self.assertIn("Boot payloads remain unverified", result.stdout)
        self.assertIn("runtime test arguments ['--source-only']", result.stdout)
        self.assertNotIn("Verified 9 source runtime payloads.", result.stdout)
        self.assertFalse(self.bootstrap.exists())

    def test_abbreviated_or_unknown_arguments_never_select_source_mode(self):
        for flag in ("--source", "--source-on", "--ignore-missing", "--source-only=0"):
            with self.subTest(flag=flag):
                self.gate_result(flag, status=2)

    def test_fixture_requires_a_new_directory_and_plain_inert_data(self):
        files = [p for p in self.inputs.rglob("*") if p.is_file() and p.name != "manifest.json"]
        self.assertEqual(len(files), 9)
        for file in files:
            self.assertTrue(file.read_bytes().startswith(b"inert fixture: "))
            self.assertFalse(file.stat().st_mode & 0o111)
        self.bootstrap.write_bytes(b"preserve existing input")
        with self.assertRaises(FileExistsError):
            write_runtime_fixture(self.inputs)
        self.assertEqual(self.bootstrap.read_bytes(), b"preserve existing input")


class PublicationVerdictTests(unittest.TestCase):
    def test_native_requires_every_case_and_stable_builder_source(self):
        fixture = runpy.run_path(str(Path(__file__).with_name("test-package-publication-exit-cleanup.py")))
        verdict = fixture["publication_verdict"]
        result = unittest.TestResult()
        self.assertEqual(verdict(result, True, False), ("FAIL", 1))
        result.testsRun = 2
        self.assertEqual(verdict(result, True, True), ("PASS", 0))
        self.assertEqual(verdict(result, False, False), ("FAIL", 1))
        result.skipped = [(self, "Darwin only")]
        self.assertEqual(verdict(result, True, False), ("PARTIAL", 0))
        self.assertEqual(verdict(result, True, True), ("PARTIAL", 1))
        result.skipped.append((self, "requires unprivileged execution"))
        self.assertEqual(verdict(result, True, False), ("FAIL", 1))
        result.skipped.clear()
        result.failures.append((self, "fixture failure"))
        self.assertEqual(verdict(result, True, False), ("FAIL", 1))


class PortableCoverageTests(unittest.TestCase):
    def setUp(self):
        sandbox = tempfile.TemporaryDirectory(prefix="IPXease reports ")
        self.addCleanup(sandbox.cleanup)
        self.directory = Path(sandbox.name)
        self.gate = runpy.run_path(str(Path(__file__).with_name("check-portable.py")))

    def run_report(self, label, executed, skipped=(), *, runner="<testsuites/>"):
        def produce(command, **kwargs):
            report = Path(command[command.index("--xunit-output") + 1])
            # SwiftPM can write separate XCTest and Swift Testing reports.
            report.write_text(runner, encoding="utf-8")
            suite = ET.Element("testsuite")
            for name, method in executed:
                ET.SubElement(suite, "testcase", classname=name, name=method)
            for name, method in skipped:
                case = ET.SubElement(suite, "testcase", classname=name, name=method)
                ET.SubElement(case, "skipped")
            ET.ElementTree(suite).write(report.with_name(f"{label}-swift-testing.xml"))

        with patch("subprocess.run", side_effect=produce):
            return self.gate["check_suite"](["swift", "test"], self.directory, label, "selected")

    def test_retry_must_produce_new_reports(self):
        expected = self.gate["REQUIRED_CASES"]["service"]
        self.assertEqual(self.run_report("service", expected), expected)
        with patch("subprocess.run"), self.assertRaisesRegex(SystemExit, "No service tests"):
            self.gate["check_suite"](["swift", "test"], self.directory, "service", "selected")

    def test_malformed_runner_report_has_a_clear_error(self):
        expected = self.gate["REQUIRED_CASES"]["service"]
        with self.assertRaisesRegex(SystemExit, "Cannot read service report"):
            self.run_report("service", expected, runner="<testsuite")

    def test_linked_report_cannot_supply_coverage(self):
        borrowed = self.directory / "other-run.xml"
        suite = ET.Element("testsuite")
        for name, method in self.gate["REQUIRED_CASES"]["service"]:
            ET.SubElement(suite, "testcase", classname=name, name=method)
        ET.ElementTree(suite).write(borrowed)

        def link_report(command, **kwargs):
            report = Path(command[command.index("--xunit-output") + 1])
            report.symlink_to(borrowed)

        with patch("subprocess.run", side_effect=link_report):
            with self.assertRaisesRegex(SystemExit, "regular service"):
                self.gate["check_suite"](["swift", "test"], self.directory, "service", "selected")

    def test_split_reports_count_only_executed_parameterized_tests(self):
        expected = self.gate["REQUIRED_CASES"]["service"]
        method = ("PXEServiceKitTests.RuntimeOutputTests", "reservedWirePrefix(suffix:)")
        wrapper = ('<testsuite skipped="1"><testcase classname="Wrapper" name="placeholder">'
                   '<skipped/></testcase></testsuite>')
        self.assertIn(method, expected)
        self.assertEqual(self.run_report("service", expected, runner=wrapper), expected)
        with self.assertRaisesRegex(SystemExit, "reservedWirePrefix"):
            self.run_report("service", expected - {method}, [method], runner=wrapper)
        with self.assertRaisesRegex(SystemExit, "No service tests"):
            self.run_report("service", [], runner=wrapper)

    def test_passing_overloads_cannot_hide_a_skipped_required_method(self):
        expected = self.gate["REQUIRED_CASES"]["service"]
        method = ("PXEServiceKitTests.RuntimeOutputTests", "reservedWirePrefix(suffix:)")
        self.assertIn(method, expected)
        self.assertEqual(self.run_report("service", [*expected, method]), expected)
        with self.assertRaisesRegex(SystemExit, "reservedWirePrefix"):
            self.run_report("service", expected, [method])

    def test_unsuccessful_reports_override_zero_runner_status(self):
        expected = self.gate["REQUIRED_CASES"]["service"]
        for runner in (
            '<testsuites errors="1"/>', '<testsuite failures="1"/>',
            '<testsuite><testcase classname="Other" name="check"><failure/></testcase></testsuite>',
            '<testsuite><testcase classname="Other" name="check"><error/></testcase></testsuite>',
        ):
            with self.subTest(runner=runner), self.assertRaisesRegex(SystemExit, "failure or error"):
                self.run_report("service", expected, runner=runner)

    def test_a_journal_test_cannot_stand_in_for_native_runtime_validation(self):
        journal = ("PXEServiceKitTests.ServiceEventJournalTests", "monotonicReplayAndRetentionGap()")
        bindings = ("PXEServiceKitTests.BundledRuntimeManifestTests", "recordedBindings()")
        with self.assertRaisesRegex(SystemExit, "recordedBindings"):
            self.run_report("service", [journal], [bindings])

    def test_wrong_target_or_method_does_not_count_as_a_required_regression(self):
        with self.assertRaisesRegex(SystemExit, "wholeTransferRates"):
            self.run_report("core", [("OtherTests", "wholeTransferRates()")])
        with self.assertRaisesRegex(SystemExit, "StudioSupportSummaryTests"):
            self.run_report("studio", [("PXEStudioAppTests.StudioSupportSummaryTests", "unrelated()")])

    def test_required_cases_and_additional_executed_cases_are_accepted(self):
        for label, expected in self.gate["REQUIRED_CASES"].items():
            with self.subTest(label=label):
                cases = expected | {("AdditionalTests", "addedLater()")}
                self.assertEqual(self.run_report(label, cases), cases)
                for missing in expected:
                    with self.assertRaises(SystemExit):
                        self.run_report(label, cases - {missing}, [missing])


if __name__ == "__main__":
    unittest.main()

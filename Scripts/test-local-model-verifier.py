#!/usr/bin/python3
"""Tiny packaging refusal regressions; no weights, framework, or inference."""

import copy
import hashlib
import importlib.util
import json
import os
import pathlib
import shutil
import sys
import tempfile
import unittest
from unittest import mock

spec = importlib.util.spec_from_file_location("local_model_verifier",
                                           pathlib.Path(__file__).with_name("verify-local-model.py"))
verifier = importlib.util.module_from_spec(spec)
spec.loader.exec_module(verifier)
stage_spec = importlib.util.spec_from_file_location("production_runtime_stage",
                                                 pathlib.Path(__file__).with_name("stage-production-third-party.py"))
stage = importlib.util.module_from_spec(stage_spec)
stage_spec.loader.exec_module(stage)
fixture_spec = importlib.util.spec_from_file_location("test_resource_stage",
                                                   pathlib.Path(__file__).with_name("stage-test-resources.py"))
fixture = importlib.util.module_from_spec(fixture_spec)
fixture_spec.loader.exec_module(fixture)


class LocalModelVerifierTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="pxease-model-validator-test-")
        self.addCleanup(self.temporary.cleanup)
        self.root = pathlib.Path(self.temporary.name)
        self.payload = b"GGUFtiny packaging fixture, never an inference model"
        self.manifest = {
            "schemaVersion": 1, "protocolVersion": 1, "promptVersion": 2,
            "framingVersion": 1, "policyVersion": 1, "groundingPolicyVersion": 2,
            **{key: "a" * 64 for key in ("providerIdentitySHA256", "classificationInstructionSHA256",
                                       "framingSHA256", "outputGrammarSHA256", "samplingPolicySHA256", "groundingPolicySHA256")},
            "model": {"source": "Qwen/Qwen3-0.6B-GGUF", "revision": "b" * 40,
                      "path": "fixture.gguf", "byteCount": len(self.payload),
                      "sha256": hashlib.sha256(self.payload).hexdigest()},
            "runtime": {"version": "b11146", "sourceURL": "https://github.com/ggml-org/llama.cpp",
                        "sourceRevision": "c" * 40,
                        "archiveURL": "https://github.com/ggml-org/llama.cpp/releases/download/b11146/llama-b11146-xcframework.zip",
                        "archiveByteCount": 20, "archiveSHA256": "d" * 64,
                        "universalBinarySHA256": "e" * 64,
                        "xcframeworkTreeHashVersion": 1, "xcframeworkTreeSHA256": "f" * 64,
                        "runnerFilename": "PXELocalModelRunner",
                        "runnerSigningIdentifier": "dev.pxestudio.localmodelrunner"},
        }

    def write_manifest(self, value=None):
        path = self.root / "model-manifest.json"
        path.write_text(json.dumps(value if value is not None else self.manifest))
        return path

    def write_model(self, root=None):
        root = root or self.root
        root.mkdir(parents=True, exist_ok=True)
        path = root / self.manifest["model"]["path"]
        path.write_bytes(self.payload)
        return path

    def test_valid_tiny_inventory(self):
        manifest = verifier.load_manifest(self.write_manifest())
        self.write_model()
        verifier.verify_model(self.root, manifest)

    def test_universal_architecture_validation_accepts_either_slice_order(self):
        binary = self.root / "llama"
        for output in ("arm64 x86_64\n", "x86_64 arm64\n"):
            with self.subTest(output=output), mock.patch.object(verifier, "run", return_value=output) as command:
                verifier.verify_universal_architectures(binary)
                command.assert_called_once_with(["/usr/bin/lipo", "-archs", str(binary)])

    def test_universal_architecture_validation_refuses_missing_or_unexpected_slices(self):
        for output in ("arm64\n", "x86_64\n", "arm64 arm64\n", "arm64 x86_64 arm64e\n", "arm64 unknown\n", ""):
            with self.subTest(output=output), mock.patch.object(verifier, "run", return_value=output):
                with self.assertRaisesRegex(ValueError, "exactly arm64 and x86_64"):
                    verifier.verify_universal_architectures(self.root / "llama")

    def test_file_traversal_refused_before_open(self):
        for name in ("../outside.gguf", "/tmp/model.gguf", "folder/model.gguf", "model\\outside.gguf"):
            with self.subTest(name=name):
                value = copy.deepcopy(self.manifest)
                value["model"]["path"] = name
                with self.assertRaisesRegex(ValueError, "unsafe model filename"):
                    verifier.load_manifest(self.write_manifest(value))

    def test_foreign_archive_and_model_sources_refused(self):
        for section, key, value in (("runtime", "archiveURL", "https://example.com/llama.zip"),
                                    ("model", "source", "unreviewed/Qwen3-0.6B-GGUF")):
            with self.subTest(section=section):
                manifest = copy.deepcopy(self.manifest)
                manifest[section][key] = value
                with self.assertRaises(ValueError):
                    verifier.load_manifest(self.write_manifest(manifest))

    def test_bool_and_unknown_protocol_versions_refused(self):
        for version in (True, 2):
            value = copy.deepcopy(self.manifest)
            value["protocolVersion"] = version
            with self.assertRaisesRegex(ValueError, "unsupported protocolVersion"):
                verifier.load_manifest(self.write_manifest(value))

    def test_old_or_unreviewed_evidence_policy_versions_refused(self):
        for key in ("promptVersion", "groundingPolicyVersion"):
            for version in (True, 1, 3):
                with self.subTest(key=key, version=version):
                    value = copy.deepcopy(self.manifest)
                    value[key] = version
                    with self.assertRaisesRegex(ValueError, "unsupported " + key):
                        verifier.load_manifest(self.write_manifest(value))

    def test_unsupported_manifest_shape_and_oversized_input_refused(self):
        with self.assertRaisesRegex(ValueError, "invalid model manifest structure"):
            verifier.load_manifest(self.write_manifest([]))
        path = self.write_manifest()
        path.write_bytes(b" " * (64 * 1024 + 1))
        with self.assertRaisesRegex(ValueError, "too large"):
            verifier.load_manifest(path)

    def test_manifest_size_matches_native_admission_limit(self):
        path = self.write_manifest()
        data = path.read_bytes()
        # Whitespace is valid JSON; reject at the native byte limit even if
        # all required metadata remains well-formed.
        path.write_bytes(data + b" " * (16 * 1024 - len(data)))
        self.assertEqual(verifier.load_manifest(path), self.manifest)
        path.write_bytes(path.read_bytes() + b" ")
        with self.assertRaisesRegex(ValueError, "model manifest is too large"):
            verifier.load_manifest(path)

    def test_ambiguous_manifest_fields_are_refused(self):
        path = self.write_manifest()
        for field, conflicting in (("schemaVersion", 999), ("path", "../outside.gguf"),
                                   ("archiveURL", "https://example.com/foreign.zip")):
            with self.subTest(field=field):
                original = json.dumps(self.manifest)
                token = json.dumps(field) + ": "
                self.assertIn(token, original)
                path.write_text(original.replace(token, token + json.dumps(conflicting) + ", " + token, 1),
                                encoding="utf-8")
                with self.assertRaisesRegex(ValueError, "duplicate model manifest field: " + field):
                    verifier.load_manifest(path)

    def test_missing_model_and_mismatched_bytes_refused(self):
        with self.assertRaisesRegex(ValueError, "missing or unsafe file"):
            verifier.verify_model(self.root, self.manifest)
        path = self.write_model()
        path.write_bytes(self.payload[:-1])
        with self.assertRaisesRegex(ValueError, "byte count"):
            verifier.verify_model(self.root, self.manifest)
        path.write_bytes(b"X" + self.payload[1:])
        with self.assertRaisesRegex(ValueError, "SHA-256"):
            verifier.verify_model(self.root, self.manifest)

    def test_extra_weights_refused(self):
        self.write_model()
        (self.root / "second.gguf").write_bytes(self.payload)
        with self.assertRaisesRegex(ValueError, "additional local model"):
            verifier.verify_model(self.root, self.manifest)

    def test_partial_hidden_download_cannot_enter_bundle(self):
        self.write_model()
        (self.root / ".qwen-partial").write_bytes(b"unpublished weights")
        with self.assertRaisesRegex(ValueError, "additional local model resource"):
            verifier.verify_model(self.root, self.manifest)

    def test_symbolic_link_model_and_parent_refused(self):
        outside = self.root / "retained-source"
        outside.mkdir()
        target = self.write_model(outside)
        link = self.root / self.manifest["model"]["path"]
        link.symlink_to(target)
        with self.assertRaisesRegex(ValueError, "missing or unsafe file"):
            verifier.verify_model(self.root, self.manifest)
        linked_root = self.root / "linked-input"
        linked_root.symlink_to(outside, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, "symbolic link"):
            verifier.verify_model(linked_root, self.manifest)
        with self.assertRaisesRegex(ValueError, "symbolic-link parent"):
            verifier.regular_file(linked_root / target.name, self.root)

    def app_fixture(self):
        app = self.root / "IPXease.app"
        contents = app / "Contents"
        model_root = contents / "Resources/ThirdParty/local-model"
        self.write_model(model_root)
        self.write_manifest().rename(model_root / "model-manifest.json")
        runner = contents / "Library/LaunchServices/PXELocalModelRunner"
        runner.parent.mkdir(parents=True)
        runner.write_bytes(b"tiny fixture")
        runner.chmod(0o755)
        framework_binary = contents / "Frameworks/llama.framework/Versions/A/llama"
        framework_binary.parent.mkdir(parents=True)
        framework_binary.write_bytes(b"tiny fixture")
        return app, model_root, runner

    def check_app_layout(self, app):
        # Exercise --app with inert otool responses. No signing or smoke launch.
        with mock.patch.object(sys, "argv", ["verify-local-model.py", "--app", str(app)]), \
                mock.patch("builtins.print"), mock.patch.object(verifier, "run", side_effect=[
                    "path @executable_path/../../Frameworks", "@rpath/llama.framework/Versions/A/llama", "", "",
                ]):
            verifier.main()

    def test_native_inputs_with_multiple_hard_links_are_refused(self):
        app, model_root, runner = self.app_fixture()
        for path in (model_root / "model-manifest.json", model_root / self.manifest["model"]["path"], runner):
            with self.subTest(name=path.name):
                alias = self.root / path.name
                os.link(path, alias)
                try:
                    with self.assertRaisesRegex(ValueError, "single link"):
                        self.check_app_layout(app)
                    self.assertTrue(path.samefile(alias))
                finally:
                    alias.unlink()
                self.check_app_layout(app)

    def test_linked_app_or_contents_refused_before_manifest_read(self):
        app, _, _ = self.app_fixture()
        for path in (app, app / "Contents"):
            with self.subTest(name=path.name):
                saved = path.rename(self.root / "retained-directory")
                path.symlink_to(saved, target_is_directory=True)
                try:
                    with mock.patch.object(verifier, "load_manifest", wraps=verifier.load_manifest) as read:
                        with self.assertRaisesRegex(ValueError, "symbolic[- ]link|escapes its root"):
                            self.check_app_layout(app)
                        read.assert_not_called()
                finally:
                    path.unlink()
                    saved.rename(path)
                self.check_app_layout(app)

    def test_runner_layout_matches_native_executable_and_size_limits(self):
        app, _, runner = self.app_fixture()
        maximum = 128 * 1024**2
        for size, mode in ((1, 0o644), (0, 0o755), (maximum + 1, 0o755)):
            with self.subTest(size=size, mode=oct(mode)):
                with runner.open("wb") as stream:
                    stream.truncate(size)
                runner.chmod(mode)
                with self.assertRaisesRegex(ValueError, "runner"):
                    self.check_app_layout(app)
        for size in (1, maximum):
            with runner.open("wb") as stream:
                stream.truncate(size)
            self.check_app_layout(app)

    def test_old_coreml_and_duplicate_framework_inventory_refused(self):
        app, _, _ = self.app_fixture()
        contents = app / "Contents"
        old = contents / "Resources/ThirdParty/gemma-classifier"
        old.mkdir()
        with self.assertRaisesRegex(ValueError, "legacy Core ML"):
            verifier.verify_app(app, self.manifest, False, False)
        old.rmdir()
        duplicate = contents / "Resources/llama.framework"
        duplicate.mkdir()
        with self.assertRaisesRegex(ValueError, "embedded exactly once"):
            verifier.verify_app(app, self.manifest, False, False)

    def test_staging_source_cannot_be_deleted_through_linked_ancestor(self):
        source = self.root / "retained-source/ThirdParty"
        source.mkdir(parents=True)
        sentinel = source / "retained-media"
        sentinel.write_bytes(b"preserve source")
        app = self.root / "PXEase.app"
        (app / "Contents").mkdir(parents=True)
        (app / "Contents/Resources").symlink_to(source.parent, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, "symbolic-link ancestor"):
            stage.validated_destination(app, source)
        self.assertEqual(sentinel.read_bytes(), b"preserve source")

    def test_staging_overlapping_source_refused(self):
        app = self.root / "PXEase.app"
        source = app / "Contents/Resources/ThirdParty"
        source.mkdir(parents=True)
        with self.assertRaisesRegex(ValueError, "overlaps its source"):
            stage.validated_destination(app, source)

    def staging_fixture(self, name):
        root = self.root / name
        source = root / "source/ThirdParty"
        source.mkdir(parents=True)
        directories = {"ipxeboot", "winpe", "licenses", "local-model"}
        for item in stage.PRODUCTION_NAMES:
            path = source / item
            if item in directories:
                path.mkdir()
            else:
                path.write_bytes(b"tiny approved runtime fixture")
        ipxe = source / "ipxeboot"
        for relative, target in stage.IPXE_ALIASES.items():
            alias = ipxe / relative
            alias.parent.mkdir(parents=True, exist_ok=True)
            physical_target = alias.parent / target
            if relative == "sb":
                physical_target.mkdir(exist_ok=True)
            else:
                physical_target.parent.mkdir(parents=True, exist_ok=True)
                physical_target.write_bytes(b"tiny pinned-target fixture")
            alias.symlink_to(target, target_is_directory=relative == "sb")
        retained = source / "gemma-classifier"
        retained.mkdir()
        (retained / "retained.bin").write_bytes(b"historical source stays present")
        notices = root / "THIRD_PARTY_NOTICES.md"
        notices.write_text("tiny notices fixture")
        app = root / "IPXease.app"
        destination = app / "Contents/Resources/ThirdParty"
        destination.mkdir(parents=True)
        (destination / "previous-stage.bin").write_bytes(b"previous staging stays on failure")
        return app, source, notices, destination

    @staticmethod
    def fixture_copy(command, *, check):
        tool, option, source, target = command
        if (tool, option, check) != ("/usr/bin/ditto", "--noextattr", True):
            raise AssertionError(command)
        if pathlib.Path(source).is_dir():
            shutil.copytree(source, target, symlinks=True)
        else:
            shutil.copyfile(source, target)

    def test_production_staging_selects_only_current_inputs(self):
        app, source, notices, destination = self.staging_fixture("current-runtime-only")
        with mock.patch.object(stage.subprocess, "run", side_effect=self.fixture_copy) as copy_payload:
            stage.stage_resources(app, source, notices)
        self.assertEqual(
            [call.args[0][2] for call in copy_payload.call_args_list],
            [str(source / name) for name in stage.PRODUCTION_NAMES] + [str(notices)],
        )
        self.assertEqual(
            {entry.name for entry in destination.iterdir()},
            {*stage.PRODUCTION_NAMES, "THIRD_PARTY_NOTICES.md"},
        )
        self.assertFalse((destination / "gemma-classifier").exists())
        stage.validated_runtime_source(destination)

    def test_interrupted_copy_preserves_previous_runtime(self):
        app, source, notices, destination = self.staging_fixture("interrupted-copy")
        before = set(app.parent.iterdir())

        def fail_at_notices(command, *, check):
            if command[2] == str(notices):
                raise OSError("copy interrupted")
            self.fixture_copy(command, check=check)

        with mock.patch.object(stage.subprocess, "run", side_effect=fail_at_notices):
            with self.assertRaisesRegex(OSError, "copy interrupted"):
                stage.stage_resources(app, source, notices)
        self.assertEqual(set(app.parent.iterdir()), before)
        self.assertEqual({entry.name for entry in destination.iterdir()}, {"previous-stage.bin"})
        self.assertEqual((destination / "previous-stage.bin").read_bytes(),
                         b"previous staging stays on failure")
        self.assertEqual((source / "gemma-classifier/retained.bin").read_bytes(),
                         b"historical source stays present")

    def test_failed_publication_restores_the_previous_runtime(self):
        app, source, notices, destination = self.staging_fixture("publication-failed")
        before = set(app.parent.iterdir())
        rename = pathlib.Path.rename

        def fail_publication(path, other):
            if path.name == "candidate":
                raise OSError("publication failed")
            return rename(path, other)

        with mock.patch.object(stage.subprocess, "run", side_effect=self.fixture_copy), \
                mock.patch.object(pathlib.Path, "rename", fail_publication):
            with self.assertRaisesRegex(OSError, "publication failed"):
                stage.stage_resources(app, source, notices)
        self.assertEqual(set(app.parent.iterdir()), before)
        self.assertEqual((destination / "previous-stage.bin").read_bytes(),
                         b"previous staging stays on failure")

    def test_existing_file_at_runtime_path_is_never_replaced(self):
        app, source, notices, destination = self.staging_fixture("occupied-runtime-path")
        destination.rename(app.parent / "saved-stage")
        destination.write_bytes(b"existing file")
        with mock.patch.object(stage.subprocess, "run") as copier:
            with self.assertRaisesRegex(ValueError, "existing production runtime"):
                stage.stage_resources(app, source, notices)
        copier.assert_not_called()
        self.assertEqual(destination.read_bytes(), b"existing file")

    def test_concurrent_stage_is_preserved_along_with_previous_bytes(self):
        app, source, notices, destination = self.staging_fixture("destination-changed")
        rename = pathlib.Path.rename

        def concurrent_publish(path, other):
            if path.name == "candidate":
                other.mkdir()
                (other / "concurrent").write_bytes(b"new stage")
                raise OSError("destination already exists")
            return rename(path, other)

        with mock.patch.object(stage.subprocess, "run", side_effect=self.fixture_copy), \
                mock.patch.object(pathlib.Path, "rename", concurrent_publish):
            with self.assertRaisesRegex(OSError, "previous stage retained"):
                stage.stage_resources(app, source, notices)
        self.assertEqual((destination / "concurrent").read_bytes(), b"new stage")
        previous, = app.parent.glob(".ipxease-runtime-*/previous/previous-stage.bin")
        self.assertEqual(previous.read_bytes(), b"previous staging stays on failure")

    def test_missing_staged_alias_refuses_replacement(self):
        app, source, notices, destination = self.staging_fixture("incomplete-copy")

        def omit_alias(command, *, check):
            self.fixture_copy(command, check=check)
            if pathlib.Path(command[2]).name == "ipxeboot":
                (pathlib.Path(command[3]) / "sb").unlink()

        with mock.patch.object(stage.subprocess, "run", side_effect=omit_alias):
            with self.assertRaisesRegex(ValueError, "required pinned iPXE alias is missing"):
                stage.stage_resources(app, source, notices)
        self.assertEqual((destination / "previous-stage.bin").read_bytes(),
                         b"previous staging stays on failure")

    @unittest.skipUnless(sys.platform == "darwin", "macOS ditto copy contract")
    def test_production_staging_preserves_exact_pinned_ipxe_aliases(self):
        app, source, notices, destination = self.staging_fixture("approved-ipxe-aliases")
        stage.stage_resources(app, source, notices)
        for relative, target in stage.IPXE_ALIASES.items():
            copied = destination / "ipxeboot" / relative
            self.assertTrue(copied.is_symlink(), str(copied))
            self.assertEqual(copied.readlink().as_posix(), target)
            self.assertTrue(copied.resolve(strict=True).is_relative_to(destination.resolve()))
        self.assertFalse((destination / "previous-stage.bin").exists())
        self.assertFalse((destination / "gemma-classifier").exists())
        self.assertEqual((source / "gemma-classifier/retained.bin").read_bytes(),
                         b"historical source stays present")

    def test_production_alias_refusals_preserve_source_and_previous_stage(self):
        for mutation in ("unexpected", "unexpected-ipxe", "retargeted", "absolute",
                         "dangling", "target-link", "missing", "wrong-type"):
            with self.subTest(mutation=mutation):
                app, source, notices, destination = self.staging_fixture(mutation)
                ipxe = source / "ipxeboot"
                if mutation == "unexpected":
                    (source / "licenses/unreviewed").symlink_to("../README.md")
                elif mutation == "unexpected-ipxe":
                    (ipxe / "unreviewed").symlink_to("../README.md")
                elif mutation == "target-link":
                    target = ipxe / "x86_64-sb"
                    # Both targets are owned fixture bytes; refuse the link
                    # before following it or replacing prior staged output.
                    target.rename(source.parent / "external-target")
                    target.symlink_to(source.parent / "external-target", target_is_directory=True)
                elif mutation == "wrong-type":
                    target = ipxe / "x86_64-sb"
                    target.rename(source.parent / "retained-target")
                    target.write_bytes(b"directory alias cannot select a regular file")
                elif mutation == "dangling":
                    (ipxe / "x86_64/ipxe.pxe").unlink()
                else:
                    alias = ipxe / "sb"
                    alias.unlink()
                    if mutation == "retargeted":
                        alias.symlink_to("./x86_64-sb", target_is_directory=True)
                    elif mutation == "absolute":
                        alias.symlink_to(ipxe / "x86_64-sb", target_is_directory=True)
                with self.assertRaises(ValueError):
                    stage.stage_resources(app, source, notices)
                self.assertEqual((destination / "previous-stage.bin").read_bytes(),
                                 b"previous staging stays on failure")
                self.assertEqual((source / "gemma-classifier/retained.bin").read_bytes(),
                                 b"historical source stays present")

    def test_source_preparation_refuses_linked_ancestor_before_publication(self):
        outside = self.root / "retained-source"
        outside.mkdir()
        packages = self.root / "Packages"
        packages.symlink_to(outside, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, "symbolic-link ancestor"):
            verifier.rooted_path(packages / "PXELlama/Artifacts/llama.xcframework", self.root)
        self.assertEqual(list(outside.iterdir()), [])

    def test_tree_hash_detects_header_and_link_changes(self):
        tree = self.root / "runtime"
        tree.mkdir()
        header = tree / "llama.h"
        header.write_bytes(b"retained header")
        link = tree / "current-header"
        link.symlink_to("llama.h")
        original = verifier.tree_digest(tree)
        header.write_bytes(b"changed header")
        self.assertNotEqual(original, verifier.tree_digest(tree))
        link.unlink()
        link.symlink_to("../outside")
        with self.assertRaises((OSError, ValueError)):
            verifier.tree_digest(tree)

    @unittest.skipUnless(sys.platform == "darwin", "macOS exclusive rename contract")
    def test_exclusive_publication_preserves_a_concurrent_result(self):
        staged = self.root / "new-input"
        existing = self.root / "existing-input"
        staged.write_bytes(b"new bytes")
        existing.write_bytes(b"concurrent result")
        with self.assertRaises(FileExistsError):
            verifier.publish_exclusively(staged, existing)
        self.assertEqual(existing.read_bytes(), b"concurrent result")
        self.assertEqual(staged.read_bytes(), b"new bytes")

    def test_test_fixture_staging_omits_weights_and_retains_manifest_and_history(self):
        source = self.root / "SourceResources"
        model = source / "App/ThirdParty/local-model"
        model.mkdir(parents=True)
        (model / "model-manifest.json").write_text("tracked metadata")
        (model / "selected.gguf").write_bytes(b"weights must stay in the shared payload")
        historical = source / "App/ThirdParty/gemma-classifier/model-manifest.json"
        historical.parent.mkdir()
        historical.write_text("historical metadata")
        bundle = self.root / "PXEaseTests.xctest"
        destination = bundle / "Contents/Resources/SourceFixtures/Resources"
        bundle.mkdir()
        fixture.copy_test_resources(source, destination)
        self.assertEqual((destination / "App/ThirdParty/local-model/model-manifest.json").read_text(), "tracked metadata")
        self.assertFalse((destination / "App/ThirdParty/local-model/selected.gguf").exists())
        self.assertEqual((destination / "App/ThirdParty/gemma-classifier/model-manifest.json").read_text(), "historical metadata")

    def test_test_fixture_staging_refuses_linked_destination(self):
        source = self.root / "SourceResources"
        source.mkdir()
        bundle = self.root / "PXEaseTests.xctest"
        (bundle / "Contents").mkdir(parents=True)
        (bundle / "Contents/Resources").symlink_to(source, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, "symbolic-link ancestor"):
            fixture.copy_test_resources(source, bundle / "Contents/Resources/SourceFixtures/Resources")
        self.assertEqual(list(source.iterdir()), [])


if __name__ == "__main__":
    unittest.main(verbosity=2)

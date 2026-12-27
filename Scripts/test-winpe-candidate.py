"""Test the WinPE candidate decision using text in place of Cargo and its output."""
import hashlib
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).with_name("build-winpe-bootstrap.sh")
CANDIDATE = "--candidate-only"
TEXT = b"inert candidate\n"
STUBS = r"""
cargo() { exit 90 }
rustup() { print -r -- x86_64-pc-windows-gnu }
rustc() {
  print -r -- 'rustc 1.96.1 (31fca3adb 2026-06-26)'
  [[ "$CASE" != failed-rustc ]]
}
brew() {
  print -r -- 'mingw-w64 14.0.0_3'
  [[ "$CASE" != failed-brew ]]
}
x86_64-w64-mingw32-gcc() {
  if [[ "$CASE" == toolchain ]]; then print wrong
  else print -r -- 'x86_64-w64-mingw32-gcc (GCC) 16.2.0'; fi
  print -r -- 'Additional compiler version information'
  [[ "$CASE" != failed-gcc ]]
}
fixture_format() {
  if [[ "$CASE" == wrong-format ]]; then print other
  else print -r -- 'PE32+ executable (console) x86-64'; fi
}
fixture_build() {
  [[ "$1" == "CARGO_TARGET_DIR=$target_root" && "$3" == cargo && "$4" == build ]] || exit 91
  [[ "$target_root" == "$project_root/build/"* ]] || exit 92
  print -r -- "BUILD $* offline=${CARGO_NET_OFFLINE:-unset}"
  [[ "$CASE" != missing ]] || return 0
  [[ "$CASE" != failed ]] || return 73
  case "$CASE" in
    edit-source) print changed > "$crate_root/src/main.rs" ;;
    edit-lock) print changed > "$crate_root/Cargo.lock" ;;
    add-source) print added > "$crate_root/src/extra.rs" ;;
    remove-source) /bin/mv "$crate_root/src/main.rs" "$crate_root/saved.txt" ;;
  esac
  local folder="$target_root/$target/release"
  if [[ "$CASE" == linked-parent ]]; then
    /bin/ln -s "$project_root" "$target_root/$target"
  fi
  /bin/mkdir -p "$folder"
  case "$CASE" in
    linked) /bin/ln -s "$crate_root/Cargo.toml" "$folder/candidate.txt" ;;
    empty) : > "$folder/candidate.txt" ;;
    *) print -r -- 'inert candidate' > "$folder/candidate.txt" ;;
  esac
}
"""


class CandidateTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="WinPE review ")
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.crate = self.root / "Tools/WinPEBootstrap"
        (self.crate / "src").mkdir(parents=True)
        self.inputs = [self.crate / name for name in ("Cargo.toml", "Cargo.lock", "src/main.rs")]
        for path in self.inputs:
            path.write_text("fixture " + path.name)
        # Never invoke the builder or its staging tools. Run only the decision
        # prefix with inert tool stand-ins, text filenames and an empty PATH.
        prefix, boundary, _ = SCRIPT.read_text().partition('/bin/mkdir -p "${destination:h}"')
        self.assertTrue(boundary)
        prefix = prefix.replace("pxease-winpe-bootstrap.exe", "candidate.txt")
        prefix = prefix.replace("/usr/bin/file ", "fixture_format ")
        prefix = prefix.replace("env CARGO_TARGET_DIR=", "fixture_build CARGO_TARGET_DIR=")
        self.assertNotRegex(prefix, r"(/usr/bin/(?:file|swift|ditto)|--update|\.exe\b)")
        self.script = self.root / "Scripts/policy.txt"
        self.script.parent.mkdir()
        self.script.write_text(STUBS + prefix + '\nprint STAGING_REACHED\nexit 72\n')

    def invoke(self, *flags, scenario="ok"):
        result = subprocess.run(
            ["/bin/zsh", "-f", self.script, *flags], cwd=self.root, timeout=10,
            env={"PATH": str(self.root / "empty"), "HOME": str(self.root), "CASE": scenario},
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        )
        if flags:
            self.assertFalse((self.root / "Resources").exists())
            self.assertNotIn("STAGING_REACHED", result.stdout)
        return result

    def test_unique_offline_candidates_with_verifiable_output(self):
        build_script = self.crate / "build.rs"
        build_script.write_text("inert build input")
        for count in (1, 2):
            reply = self.invoke(CANDIDATE)
            self.assertEqual(reply.returncode, 0, reply.stdout)
            self.assertIn("--locked --offline --release --target x86_64-pc-windows-gnu", reply.stdout)
            self.assertIn("offline=true", reply.stdout)
            self.assertIn("target=x86_64-pc-windows-gnu profile=release", reply.stdout)
            self.assertIn("hash=SHA256", reply.stdout)
            self.assertIn(f"bytes={len(TEXT)}", reply.stdout)
            paths = list(self.root.glob("build/WinPEBootstrap-review.*/**/candidate.txt"))
            self.assertEqual(len(paths), count)
            current = next(path for path in paths if str(path) in reply.stdout)
            self.assertEqual(current.read_bytes(), TEXT)
            for path in (current, *self.inputs, build_script):
                self.assertIn(f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path}", reply.stdout)

    def test_failures_do_not_stage_or_reuse_prior_output(self):
        self.assertEqual(self.invoke(CANDIDATE).returncode, 0)
        for case, code in (("failed", 73), ("missing", 66), ("linked", 66),
                           ("linked-parent", 66), ("empty", 66), ("wrong-format", 1)):
            with self.subTest(case=case):
                reply = self.invoke(CANDIDATE, scenario=case)
                self.assertEqual(reply.returncode, code, reply.stdout)
                self.assertNotIn("Candidate only.", reply.stdout)

    def test_incomplete_evidence_is_not_reported_as_success(self):
        (self.crate / "Cargo.lock").unlink()
        reply = self.invoke(CANDIDATE)
        self.assertNotEqual(reply.returncode, 0, reply.stdout)
        self.assertNotIn("Candidate only.", reply.stdout)

    def test_input_changes_withhold_candidate_evidence(self):
        for case in ("edit-source", "edit-lock", "add-source", "remove-source"):
            with self.subTest(case=case):
                reply = self.invoke(CANDIDATE, scenario=case)
                self.assertEqual(reply.returncode, 65, reply.stdout)
                self.assertIn("BUILD ", reply.stdout)
                self.assertNotIn("Candidate only.", reply.stdout)

    def test_linked_inputs_stop_before_build(self):
        nested = self.crate / "src/module"
        nested.mkdir()
        for path in (*self.inputs, nested, self.crate / "src"):
            with self.subTest(path=path.name):
                held = path.rename(self.root / "held")
                path.symlink_to(held)
                try:
                    reply = self.invoke(CANDIDATE)
                    self.assertEqual(reply.returncode, 66, reply.stdout)
                    self.assertNotIn("BUILD ", reply.stdout)
                finally:
                    path.unlink()
                    held.rename(path)

    def test_arguments_fail_before_build(self):
        for args in ((CANDIDATE, CANDIDATE), ("--candidate",), ("--update",), ("",)):
            with self.subTest(args=args):
                reply = self.invoke(*args)
                self.assertEqual(reply.returncode, 64, reply.stdout)
                self.assertNotIn("BUILD ", reply.stdout)

    def test_toolchain_pin_is_preserved(self):
        reply = self.invoke(CANDIDATE, scenario="toolchain")
        self.assertEqual(reply.returncode, 69, reply.stdout)
        self.assertNotIn("BUILD ", reply.stdout)

    def test_pinned_text_from_a_failed_tool_does_not_qualify(self):
        for flags in ((), (CANDIDATE,)):
            for case in ("failed-rustc", "failed-gcc", "failed-brew"):
                with self.subTest(flags=flags, case=case):
                    reply = self.invoke(*flags, scenario=case)
                    self.assertEqual(reply.returncode, 69, reply.stdout)
                    self.assertNotIn("BUILD ", reply.stdout)

    def test_linked_build_directory_is_refused(self):
        (self.root / "build").symlink_to(self.crate)
        reply = self.invoke(CANDIDATE)
        self.assertEqual(reply.returncode, 66, reply.stdout)
        self.assertNotIn("BUILD ", reply.stdout)

    def test_no_arguments_still_reject_a_linked_destination(self):
        destination = self.root / "Resources/App/ThirdParty/winpe/candidate.txt"
        destination.parent.mkdir(parents=True)
        destination.symlink_to(self.inputs[0])
        reply = self.invoke()
        self.assertEqual(reply.returncode, 66, reply.stdout)
        self.assertNotIn("STAGING_REACHED", reply.stdout)

    def test_no_arguments_keep_existing_staging_path(self):
        reply = self.invoke()
        self.assertEqual(reply.returncode, 72, reply.stdout)
        self.assertIn("--locked --release --target x86_64-pc-windows-gnu", reply.stdout)
        self.assertIn("STAGING_REACHED", reply.stdout)


if __name__ == "__main__":
    unittest.main()

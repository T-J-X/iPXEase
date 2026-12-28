#!/usr/bin/python3
"""Verify pinned inference inputs or their exact production bundle layout.

No inference occurs. --smoke checks only a bounded, inert runner --help launch.
The upstream framework digest applies before signing, never to signed bytes.
"""

import argparse
import ctypes
import hashlib
import json
import os
import pathlib
import plistlib
import re
import subprocess
import sys
import urllib.parse


def require(condition, message):
    if not condition:
        raise ValueError(message)


def regular_file(path, root):
    require(path.is_file() and not path.is_symlink(), f"missing or unsafe file: {path}")
    require(path.resolve().is_relative_to(root.resolve()), f"file escapes its root: {path}")
    relative = path.relative_to(root)
    require(not any((root / pathlib.Path(*relative.parts[:i])).is_symlink()
                    for i in range(1, len(relative.parts))), f"symbolic-link parent: {path}")


def bundled_model_file(path, app):
    # LocalModelBundleAccess.openRegularFile checks the installed files.
    # Keep this single-link constraint local to the final app layout.
    regular_file(path, app)
    metadata = path.stat()
    require(metadata.st_nlink == 1, f"bundled model input requires a single link: {path}")
    return metadata


def rooted_path(path, root):
    """Validate complete checkout ancestry before any read or publication."""
    path = path.absolute()
    root = root.absolute()
    require(path.is_relative_to(root), "inference input escapes its checkout")
    relative = path.relative_to(root)
    require(".." not in relative.parts, "inference input has traversal components")
    for index in range(1, len(relative.parts) + 1):
        entry = root / pathlib.Path(*relative.parts[:index])
        require(not entry.is_symlink(), f"inference input has a symbolic-link ancestor: {entry}")
        if index < len(relative.parts) and entry.exists():
            require(entry.is_dir(), f"inference input parent is not a directory: {entry}")


def publish_exclusively(source, destination):
    """macOS same-volume atomic publication; existing work is never replaced."""
    require(sys.platform == "darwin", "local runtime preparation requires macOS")
    libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib", use_errno=True)
    rename = libc.renamex_np
    rename.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint)
    rename.restype = ctypes.c_int
    # RENAME_EXCL, documented in Darwin sys/stdio.h. No unsafe replacement
    # fallback is used on a volume that cannot provide exclusive renaming.
    if rename(os.fsencode(source), os.fsencode(destination), 0x00000004):
        code = ctypes.get_errno()
        raise OSError(code, os.strerror(code), str(destination))


def digest(path):
    result = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            result.update(block)
    return result.hexdigest()


def tree_digest(root):
    """Version 1: SHA-256 of sorted ASCII JSON records, one UTF-8 line each.

    Records are ["D", relativePath], ["F", relativePath, byteCount, SHA256],
    or ["L", relativePath, exactRelativeTarget]. Modes/timestamps are excluded.
    """
    require(root.is_dir() and not root.is_symlink(), "runtime tree root is unsafe")
    result = hashlib.sha256()
    for entry in sorted(root.rglob("*"), key=lambda item: item.relative_to(root).as_posix()):
        relative = entry.relative_to(root).as_posix()
        if entry.is_symlink():
            target = os.readlink(entry)
            require(not pathlib.PurePosixPath(target).is_absolute() and
                    entry.resolve(strict=True).is_relative_to(root.resolve()),
                    "runtime tree symbolic link escapes its root")
            record = ["L", relative, target]
        elif entry.is_file():
            record = ["F", relative, entry.stat().st_size, digest(entry)]
        elif entry.is_dir():
            record = ["D", relative]
        else:
            raise ValueError("runtime tree contains an unsupported entry")
        result.update((json.dumps(record, ensure_ascii=True, separators=(",", ":")) + "\n").encode("utf-8"))
    return result.hexdigest()


def unique_manifest_fields(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, f"duplicate model manifest field: {key}")
        result[key] = value
    return result


def load_manifest(path):
    regular_file(path, path.parent)
    # Match LocalGGUFModelLocator.maximumManifestBytes; a manifest that
    # cannot be admitted by the bundled service must not qualify a release.
    limit = 16 * 1024
    with path.open("rb") as stream:
        data = stream.read(limit + 1)
    require(len(data) <= limit, "model manifest is too large")
    manifest = json.loads(data.decode("utf-8"), object_pairs_hook=unique_manifest_fields)
    require(isinstance(manifest, dict) and isinstance(manifest.get("model"), dict) and
            isinstance(manifest.get("runtime"), dict), "invalid model manifest structure")
    versions = {"schemaVersion": 1, "protocolVersion": 1, "promptVersion": 2,
                "framingVersion": 1, "policyVersion": 1, "groundingPolicyVersion": 2}
    for name, expected in versions.items():
        require(type(manifest.get(name)) is int and manifest[name] == expected,
                f"unsupported {name}")
    for value in (manifest["providerIdentitySHA256"], manifest["classificationInstructionSHA256"],
                  manifest["framingSHA256"], manifest["outputGrammarSHA256"],
                  manifest["samplingPolicySHA256"], manifest["groundingPolicySHA256"], manifest["model"]["sha256"],
                  manifest["runtime"]["archiveSHA256"], manifest["runtime"]["universalBinarySHA256"],
                  manifest["runtime"]["xcframeworkTreeSHA256"]):
        require(isinstance(value, str) and re.fullmatch(r"[0-9a-f]{64}", value),
                "invalid SHA-256 pin")
    model = manifest["model"]
    require(isinstance(model["path"], str) and
            re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*\.gguf", model["path"]), "unsafe model filename")
    require(type(model["byteCount"]) is int and 0 < model["byteCount"] <= 4 * 1024**3,
            "invalid model byte count")
    require(re.fullmatch(r"[0-9a-f]{40}", model["revision"]), "invalid model revision")
    runtime = manifest["runtime"]
    require(runtime["sourceURL"] == "https://github.com/ggml-org/llama.cpp", "unexpected official runtime source")
    require(type(runtime["xcframeworkTreeHashVersion"]) is int and
            runtime["xcframeworkTreeHashVersion"] == 1, "unsupported runtime tree hash version")
    require(runtime["runnerFilename"] == "PXELocalModelRunner" and
            runtime["runnerSigningIdentifier"] == "dev.pxestudio.localmodelrunner",
            "unexpected runner identity")
    require(re.fullmatch(r"[0-9a-f]{40}", runtime["sourceRevision"]), "invalid runtime revision")
    require(type(runtime["archiveByteCount"]) is int and
            0 < runtime["archiveByteCount"] <= 128 * 1024**2, "invalid runtime archive size")
    url = urllib.parse.urlparse(runtime["archiveURL"])
    require(url.scheme == "https" and url.netloc == "github.com" and
            url.path == f"/ggml-org/llama.cpp/releases/download/{runtime['version']}/llama-{runtime['version']}-xcframework.zip" and
            not url.query and not url.fragment, "unexpected official runtime archive URL")
    source = model["source"].removeprefix("https://huggingface.co/")
    require(re.fullmatch(r"Qwen/Qwen3-[0-9]+(?:\.[0-9]+)?B-GGUF", source),
            "unexpected official model source")
    return manifest


def verify_model(root, manifest):
    require(root.is_dir() and not root.is_symlink(), "model root is missing or a symbolic link")
    model = root / manifest["model"]["path"]
    regular_file(model, root)
    require(model.stat().st_size == manifest["model"]["byteCount"], "model byte count differs from its pin")
    require(digest(model) == manifest["model"]["sha256"], "model SHA-256 differs from its pin")
    with model.open("rb") as stream:
        require(stream.read(4) == b"GGUF", "model does not have a GGUF header")
    require({entry.name for entry in root.iterdir()} <= {model.name, "model-manifest.json"},
            "unexpected additional local model resource")


def run(command):
    return subprocess.run(command, check=True, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, text=True).stdout


def verify_universal_architectures(binary):
    # This host's lipo rejects multiple -verify_arch arguments. Query the real
    # Mach-O slices and preserve the exact two-architecture requirement.
    architectures = run(["/usr/bin/lipo", "-archs", str(binary)]).split()
    require(len(architectures) == 2 and set(architectures) == {"arm64", "x86_64"},
            "runtime binary must contain exactly arm64 and x86_64 slices")


def verify_source(project, manifest, model_root):
    verify_model(model_root, manifest)
    artifact = project / "Packages/PXELlama/Artifacts/llama.xcframework"
    rooted_path(artifact, project)
    regular_file(artifact / "Info.plist", project)
    info = plistlib.loads((artifact / "Info.plist").read_bytes())
    selected = [entry for entry in info.get("AvailableLibraries", [])
                if entry.get("SupportedPlatform") == "macos"]
    require(len(selected) == 1 and selected[0].get("LibraryIdentifier") == "macos-arm64_x86_64" and
            set(selected[0].get("SupportedArchitectures", [])) == {"arm64", "x86_64"},
            "runtime must provide one universal macOS slice")
    framework = artifact / "macos-arm64_x86_64/llama.framework"
    for entry in framework.rglob("*"):
        if entry.is_symlink():
            require(entry.resolve().is_relative_to(framework.resolve()), "framework symbolic link escapes its root")
    binary = framework / "Versions/A/llama"
    regular_file(binary, project)
    require(digest(binary) == manifest["runtime"]["universalBinarySHA256"],
            "unsigned framework binary differs from the official pin")
    require(tree_digest(artifact) == manifest["runtime"]["xcframeworkTreeSHA256"],
            "unsigned framework tree differs from the official pin")
    verify_universal_architectures(binary)


def verify_signature(path, expected_identifier=None):
    run(["/usr/bin/codesign", "--verify", "--strict", "--all-architectures", str(path)])
    details = subprocess.run(["/usr/bin/codesign", "-dv", "--verbose=4", str(path)],
                             check=True, capture_output=True, text=True).stderr
    if expected_identifier:
        require(f"Identifier={expected_identifier}\n" in details, "runner signing identifier differs from manifest")
    require("linker-signed" not in details, "upstream linker-only signature remains")
    return details


def verify_app(app, manifest, signed, smoke):
    contents = app / "Contents"
    model_root = contents / "Resources/ThirdParty/local-model"
    bundled_model_file(model_root / manifest["model"]["path"], app)
    verify_model(model_root, manifest)
    runner = contents / "Library/LaunchServices" / manifest["runtime"]["runnerFilename"]
    metadata = bundled_model_file(runner, app)
    require(0 < metadata.st_size <= 128 * 1024**2, "local model runner must be 1 byte to 128 MiB")
    require(metadata.st_mode & 0o111, "local model runner has no execute permission")
    framework = contents / "Frameworks/llama.framework"
    binary = framework / "Versions/A/llama"
    regular_file(binary, contents)
    require([p.relative_to(contents).as_posix() for p in contents.rglob("llama.framework")] ==
            ["Frameworks/llama.framework"], "llama framework must be embedded exactly once")
    require([p.relative_to(contents).as_posix() for p in contents.rglob("*.gguf")] ==
            ["Resources/ThirdParty/local-model/" + manifest["model"]["path"]],
            "production app must contain exactly the selected GGUF model")
    require(not any(contents.rglob("gemma-classifier")) and not any(contents.rglob("*.mlmodelc")),
            "legacy Core ML weights were accidentally bundled")
    for entry in framework.rglob("*"):
        if entry.is_symlink():
            require(entry.resolve().is_relative_to(framework.resolve()), "embedded framework link escapes its root")
    commands = run(["/usr/bin/otool", "-l", str(runner)])
    require("path @executable_path/../../Frameworks" in commands, "runner is missing its app-relative framework rpath")
    links = run(["/usr/bin/otool", "-L", str(runner)])
    require("@rpath/llama.framework/" in links, "runner does not link its bundled llama framework")
    require("PXEServiceKit.framework" not in links, "runner must not link the privileged service implementation")
    for path in (contents / "MacOS/IPXease", contents / "Frameworks/PXEServiceKit.framework/Versions/A/PXEServiceKit"):
        require("llama.framework" not in run(["/usr/bin/otool", "-L", str(path)]),
                "llama must only be linked to the inference runner")
    require("/opt/homebrew/" not in links and "/usr/local/" not in links, "runner links external development libraries")
    if signed:
        runner_identity = verify_signature(runner, manifest["runtime"]["runnerSigningIdentifier"])
        framework_identity = verify_signature(framework)
        entitlements = subprocess.run(["/usr/bin/codesign", "-d", "--entitlements", ":-", str(runner)],
                                     check=True, capture_output=True).stdout
        rights = plistlib.loads(entitlements) if entitlements.strip() else {}
        require(rights in ({}, {"com.apple.security.cs.disable-library-validation": True}),
                "runner has unexpected privileges or a false sandbox-inheritance claim")
        runner_team = re.search(r"^TeamIdentifier=(.*)$", runner_identity, re.MULTILINE)
        framework_team = re.search(r"^TeamIdentifier=(.*)$", framework_identity, re.MULTILINE)
        require(runner_team and framework_team and runner_team.group(1) == framework_team.group(1),
                "runner and framework signing teams differ")
        if runner_team.group(1) != "not set":
            require(not rights, "distribution runner must not receive the private library-validation exception")
    if smoke:
        process = subprocess.Popen([str(runner), "--help"], stdin=subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        try:
            output, _ = process.communicate(timeout=30)
        except (subprocess.TimeoutExpired, KeyboardInterrupt):
            process.terminate()
            try:
                process.communicate(timeout=2)
            except subprocess.TimeoutExpired:
                process.kill()
                try:
                    process.communicate(timeout=2)
                except subprocess.TimeoutExpired as error:
                    raise ValueError(f"runner cleanup still pending for owned PID {process.pid}") from error
            raise ValueError("runner --help did not finish within its bounded wait")
        require(process.returncode == 0 and len(output) <= 64 * 1024, "runner --help failed or emitted oversized output")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--source-root", type=pathlib.Path)
    mode.add_argument("--app", type=pathlib.Path)
    parser.add_argument("--signed", action="store_true")
    parser.add_argument("--smoke", action="store_true")
    args = parser.parse_args()
    if args.source_root:
        root = args.source_root.resolve()
        model_root = root / "Resources/App/ThirdParty/local-model"
        rooted_path(model_root, root)
        regular_file(model_root / "model-manifest.json", root)
        manifest = load_manifest(model_root / "model-manifest.json")
        verify_source(root, manifest, model_root)
        print("Pinned local model and unsigned universal runtime verified.")
    else:
        require(not args.app.is_symlink(), "application bundle is a symbolic link")
        manifest_path = args.app / "Contents/Resources/ThirdParty/local-model/model-manifest.json"
        bundled_model_file(manifest_path, args.app)
        manifest = load_manifest(manifest_path)
        verify_app(args.app, manifest, args.signed, args.smoke)
        print("Production local-model layout verified; inference was not run.")


if __name__ == "__main__":
    try:
        main()
    except (KeyError, OSError, ValueError, TypeError, subprocess.CalledProcessError) as error:
        print(f"Local model verification failed: {error}", file=sys.stderr)
        sys.exit(65)

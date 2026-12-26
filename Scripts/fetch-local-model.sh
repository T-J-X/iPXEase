#!/bin/zsh -f
set -euo pipefail

# Explicit contributor preparation only. App launch and passive status never
# invoke this script, download weights, or initialize inference.
project_root="${0:A:h:h}"
if (( $# == 1 )) && [[ "$1" == --check ]]; then
  exec /usr/bin/python3 "$project_root/Scripts/verify-local-model.py" --source-root "$project_root"
fi
if (( $# != 0 )); then
  print -u2 "usage: $0 [--check]"
  exit 64
fi

/usr/bin/python3 - "$project_root" <<'PY'
import importlib.util
import os
import pathlib
import posixpath
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile

project = pathlib.Path(sys.argv[1]).resolve()
spec = importlib.util.spec_from_file_location("local_model_verifier", project / "Scripts/verify-local-model.py")
verifier = importlib.util.module_from_spec(spec)
spec.loader.exec_module(verifier)
model_root = project / "Resources/App/ThirdParty/local-model"
verifier.rooted_path(model_root, project)
verifier.regular_file(model_root / "model-manifest.json", project)
manifest = verifier.load_manifest(model_root / "model-manifest.json")
model = model_root / manifest["model"]["path"]
artifact = project / "Packages/PXELlama/Artifacts/llama.xcframework"
verifier.rooted_path(artifact, project)


def download(url, target, size, sha256):
    subprocess.run(["/usr/bin/curl", "--fail", "--location", "--silent", "--show-error",
                    "--proto", "=https", "--proto-redir", "=https",
                    "--connect-timeout", "30", "--max-time", "1800",
                    "--output", str(target), url], check=True)
    verifier.require(target.stat().st_size == size, "download byte count differs from manifest")
    verifier.require(verifier.digest(target) == sha256, "download SHA-256 differs from manifest")


def extract_verified_archive(archive, output):
    prefix = "build-apple/llama.xcframework/"
    links = []
    with zipfile.ZipFile(archive) as contents:
        members = contents.infolist()
        verifier.require(len(members) <= 512 and sum(item.file_size for item in members) <= 512 * 1024**2,
                         "runtime archive exceeds extraction bounds")
        seen = set()
        for entry in members:
            if entry.filename == prefix.rstrip("/") + "/":
                continue
            verifier.require(entry.filename.startswith(prefix), "unexpected runtime archive root")
            relative = entry.filename[len(prefix):]
            path = pathlib.PurePosixPath(relative)
            verifier.require(relative and not path.is_absolute() and ".." not in path.parts and
                             "\\" not in relative and relative not in seen, "unsafe or duplicate runtime archive member")
            seen.add(relative)
            destination = output.joinpath(*path.parts)
            mode = entry.external_attr >> 16
            kind = stat.S_IFMT(mode)
            verifier.require(kind in (0, stat.S_IFREG, stat.S_IFDIR, stat.S_IFLNK), "unsupported runtime archive member")
            destination.parent.mkdir(parents=True, exist_ok=True)
            if entry.is_dir():
                destination.mkdir(exist_ok=True)
            elif kind == stat.S_IFLNK:
                target = contents.read(entry).decode("utf-8")
                normalized = posixpath.normpath(posixpath.join(path.parent.as_posix(), target))
                verifier.require(not target.startswith("/") and normalized != ".." and
                                 not normalized.startswith("../") and "\\" not in target,
                                 "runtime symbolic link escapes its archive root")
                links.append((destination, target))
            else:
                with contents.open(entry) as source, destination.open("xb") as target:
                    shutil.copyfileobj(source, target)
                destination.chmod(mode & 0o777 if mode & 0o777 else 0o644)
        # Create only contained relative links after all regular files. No
        # archive member can redirect a later write through a symbolic link.
        for destination, target in links:
            verifier.require(not destination.exists() and not destination.is_symlink(), "duplicate symbolic-link destination")
            destination.symlink_to(target)


try:
    verifier.require(not model_root.is_symlink() and not artifact.is_symlink(), "local inference input root is a symbolic link")
    if model.exists():
        verifier.verify_model(model_root, manifest)
    if artifact.exists():
        binary = artifact / "macos-arm64_x86_64/llama.framework/Versions/A/llama"
        verifier.regular_file(binary, artifact)
        verifier.require(verifier.digest(binary) == manifest["runtime"]["universalBinarySHA256"],
                         "existing runtime differs from its pin; preserve and review it before replacement")
        verifier.require(verifier.tree_digest(artifact) == manifest["runtime"]["xcframeworkTreeSHA256"],
                         "existing runtime tree differs from its pin; preserve and review it before replacement")
    if model.exists() and artifact.exists():
        verifier.verify_source(project, manifest, model_root)
        print("Verified existing local inference inputs; no download needed.")
        sys.exit(0)
    with tempfile.TemporaryDirectory(prefix="pxease-local-model-", dir="/private/tmp") as staging:
        temporary = pathlib.Path(staging)
        if not artifact.exists():
            archive = temporary / "llama.xcframework.zip"
            download(manifest["runtime"]["archiveURL"], archive,
                     manifest["runtime"]["archiveByteCount"], manifest["runtime"]["archiveSHA256"])
            extracted = temporary / "llama.xcframework"
            extracted.mkdir()
            extract_verified_archive(archive, extracted)
            binary = extracted / "macos-arm64_x86_64/llama.framework/Versions/A/llama"
            verifier.regular_file(binary, extracted)
            verifier.require(verifier.digest(binary) == manifest["runtime"]["universalBinarySHA256"], "extracted runtime differs from pin")
            verifier.require(verifier.tree_digest(extracted) == manifest["runtime"]["xcframeworkTreeSHA256"], "extracted runtime tree differs from pin")
            verifier.verify_universal_architectures(binary)
            artifact.parent.mkdir(parents=True, exist_ok=True)
            verifier.require(not artifact.parent.is_symlink(), "runtime artifact parent is unsafe")
            publication = pathlib.Path(tempfile.mkdtemp(prefix=".llama-", dir=artifact.parent))
            try:
                shutil.copytree(extracted, publication / "llama.xcframework", symlinks=True)
                verifier.require(not artifact.exists() and not artifact.is_symlink(), "runtime appeared during preparation")
                verifier.rooted_path(artifact, project)
                verifier.publish_exclusively(publication / "llama.xcframework", artifact)
            finally:
                shutil.rmtree(publication)
        if not model.exists():
            downloaded = temporary / manifest["model"]["path"]
            source = manifest["model"]["source"].removeprefix("https://huggingface.co/")
            url = f"https://huggingface.co/{source}/resolve/{manifest['model']['revision']}/{manifest['model']['path']}"
            download(url, downloaded, manifest["model"]["byteCount"], manifest["model"]["sha256"])
            descriptor, path = tempfile.mkstemp(prefix=".qwen-", dir=model_root)
            publication = pathlib.Path(path)
            try:
                with os.fdopen(descriptor, "wb") as target, downloaded.open("rb") as source:
                    shutil.copyfileobj(source, target)
                    target.flush()
                    os.fsync(target.fileno())
                publication.chmod(0o644)
                verifier.require(not model.exists() and not model.is_symlink(), "model appeared during preparation")
                verifier.rooted_path(model, project)
                verifier.publish_exclusively(publication, model)
            finally:
                publication.unlink(missing_ok=True)
    verifier.verify_source(project, manifest, model_root)
    print("Official pinned model and universal llama runtime prepared; inference was not run.")
except (KeyError, OSError, ValueError, subprocess.CalledProcessError, zipfile.BadZipFile) as error:
    print(f"Local model preparation failed: {error}", file=sys.stderr)
    sys.exit(65)
PY

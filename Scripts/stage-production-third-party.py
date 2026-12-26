#!/usr/bin/python3
"""Copy the production runtime allowlist, preserving historical local inputs."""

import os
import pathlib
import shutil
import subprocess
import sys
import tempfile


PRODUCTION_NAMES = ("dnsmasq", "manifest.json", "README.md", "wimboot", "ipxeboot",
                    "winpe", "licenses", "gemma-NOTICE.txt", "local-model")

# These exact aliases belong to the pinned iPXE 2.0.0 release. A component update
# must review this inventory; other resource links remain prohibited.
IPXE_ALIASES = {
    "sb": "x86_64-sb",
    "ipxe-legacy.efi": "x86_64/ipxe-legacy.efi",
    "ipxe-legacy.pxe": "x86_64/ipxe-legacy.pxe",
    "ipxe.pxe": "x86_64/ipxe.pxe",
    "ipxe.efi": "x86_64/ipxe.efi",
    "snponly.efi": "x86_64/snponly.efi",
    "undionly.kpxe": "x86_64/undionly.kpxe",
    "x86_64-sb/ipxe-shim.efi": "shimx64.efi",
    "x86_64-sb/snponly-shim.efi": "shimx64.efi",
    "arm64-sb/ipxe-shim.efi": "shimaa64.efi",
    "arm64-sb/snponly-shim.efi": "shimaa64.efi",
}


def validated_ipxe_alias(entry, ipxe_root):
    relative = entry.relative_to(ipxe_root).as_posix()
    expected = IPXE_ALIASES.get(relative)
    if expected is None or os.readlink(entry) != expected:
        raise ValueError(f"unexpected iPXE resource alias: {entry}")
    target = entry.parent / expected
    # The approved target spelling contains no traversal. Require each target
    # component to be physical before resolution; an alias cannot authorize
    # another link, even when its final resolved target appears contained.
    parts = target.relative_to(ipxe_root).parts
    for index in range(1, len(parts) + 1):
        if ipxe_root.joinpath(*parts[:index]).is_symlink():
            raise ValueError(f"iPXE alias target contains a symbolic link: {entry}")
    try:
        resolved = target.resolve(strict=True)
    except (OSError, RuntimeError) as error:
        raise ValueError(f"iPXE alias target is missing or unsafe: {entry}") from error
    if not resolved.is_relative_to(ipxe_root.resolve()):
        raise ValueError(f"iPXE alias target escapes its payload: {entry}")
    if not (target.is_dir() if relative == "sb" else target.is_file()):
        raise ValueError(f"iPXE alias target has the wrong resource type: {entry}")


def validated_runtime_source(source):
    if not source.is_dir() or source.is_symlink():
        raise ValueError("production runtime source must be a physical directory")
    ipxe_root = source / "ipxeboot"
    for name in PRODUCTION_NAMES:
        item = source / name
        if not item.exists() or item.is_symlink() or not (item.is_file() or item.is_dir()):
            raise ValueError(f"required production runtime input is missing or unsafe: {name}")
        for entry in item.rglob("*"):
            if entry.is_symlink():
                if name != "ipxeboot":
                    raise ValueError(f"production resource contains an unexpected symbolic link: {entry}")
                validated_ipxe_alias(entry, ipxe_root)
            elif not (entry.is_file() or entry.is_dir()):
                raise ValueError(f"production resource contains an unsupported entry: {entry}")
    for relative in IPXE_ALIASES:
        if not (ipxe_root / relative).is_symlink():
            raise ValueError(f"required pinned iPXE alias is missing: {relative}")


def validated_destination(app, source):
    if app.suffix != ".app" or app.is_symlink() or not (app / "Contents").is_dir():
        raise ValueError("destination must be an existing application build without a linked app root")
    root = app.resolve()
    for relative in ("Contents", "Contents/Resources", "Contents/Resources/ThirdParty"):
        path = root / relative
        if path.is_symlink():
            raise ValueError("runtime staging destination has a symbolic-link ancestor")
    destination = root / "Contents/Resources/ThirdParty"
    resolved = destination.resolve()
    source = source.resolve()
    if not resolved.is_relative_to(root) or resolved == source or \
            resolved.is_relative_to(source) or source.is_relative_to(resolved):
        raise ValueError("runtime staging destination overlaps its source or escapes the app")
    return destination


def stage_resources(app, source, notices):
    destination = validated_destination(app, source)
    # Validate every resource before replacing any previously staged output.
    validated_runtime_source(source)
    if not notices.is_file() or notices.is_symlink():
        raise ValueError("production notices must be a physical regular file")
    if destination.exists() and not destination.is_dir():
        raise ValueError("existing production runtime must be a directory")

    # Build beside the app. A failed copy must neither destroy the previous
    # runtime nor leave partially copied resources inside the signed bundle.
    work = pathlib.Path(tempfile.mkdtemp(prefix=".ipxease-runtime-", dir=app.resolve().parent))
    candidate, previous = work / "candidate", work / "previous"
    published = False
    try:
        candidate.mkdir()
        for name in PRODUCTION_NAMES:
            subprocess.run(["/usr/bin/ditto", "--noextattr", str(source / name),
                            str(candidate / name)], check=True)
        staged_notices = candidate / "THIRD_PARTY_NOTICES.md"
        subprocess.run(["/usr/bin/ditto", "--noextattr", str(notices), str(staged_notices)], check=True)
        validated_runtime_source(candidate)
        if staged_notices.is_symlink() or not staged_notices.is_file():
            raise ValueError("required production notices were not staged")

        destination.parent.mkdir(parents=True, exist_ok=True)
        if destination.exists():
            destination.rename(previous)
        try:
            candidate.rename(destination)
            published = True
        except BaseException:
            if previous.exists():
                if os.path.lexists(destination):
                    raise OSError(f"runtime destination changed, previous stage retained at {previous}")
                previous.rename(destination)
            raise
    finally:
        # Preserve the previous tree for recovery if rollback itself failed.
        if published or not previous.exists():
            shutil.rmtree(work)


def main():
    if len(sys.argv) != 2:
        raise ValueError("usage: stage-production-third-party.py /path/to/app.app")
    project = pathlib.Path(__file__).resolve().parent.parent
    app = pathlib.Path(sys.argv[1]).absolute()
    source = project / "Resources/App/ThirdParty"
    validated_destination(app, source)
    subprocess.run(
        [sys.executable, str(project / "Scripts/verify-local-model.py"),
         "--source-root", str(project)], check=True,
    )
    # A folder reference copies ignored weights too. This explicit allowlist
    # keeps the old Gemma payload on disk without doubling the shipped model.
    stage_resources(app, source, project / "THIRD_PARTY_NOTICES.md")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Production runtime staging failed: {error}", file=sys.stderr)
        sys.exit(65)

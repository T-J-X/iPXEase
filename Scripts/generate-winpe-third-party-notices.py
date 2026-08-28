#!/usr/bin/env python3
"""Generate deterministic license notices for the shipped WinPE helper."""

import argparse
import hashlib
import json
import subprocess
import sys
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parent.parent
CRATE_ROOT = PROJECT_ROOT / "Tools" / "WinPEBootstrap"
DEFAULT_OUTPUT = (
    PROJECT_ROOT
    / "Resources"
    / "App"
    / "ThirdParty"
    / "licenses"
    / "winpe-bootstrap-rust-crates-NOTICES.md"
)
TARGET = "x86_64-pc-windows-gnu"


def cargo_metadata():
    command = [
        "cargo",
        "metadata",
        "--format-version",
        "1",
        "--locked",
        "--offline",
        "--manifest-path",
        str(CRATE_ROOT / "Cargo.toml"),
        "--filter-platform",
        TARGET,
    ]
    try:
        result = subprocess.run(
            command,
            check=True,
            capture_output=True,
            text=True,
        )
    except (OSError, subprocess.CalledProcessError) as error:
        details = getattr(error, "stderr", "") or str(error)
        raise RuntimeError("cargo metadata failed: {}".format(details.strip()))
    return json.loads(result.stdout)


def reachable_packages(metadata):
    packages = {package["id"]: package for package in metadata["packages"]}
    nodes = {node["id"]: node for node in metadata["resolve"]["nodes"]}
    roots = [
        package
        for package in packages.values()
        if package["name"] == "pxease-winpe-bootstrap"
        and Path(package["manifest_path"]).resolve() == (CRATE_ROOT / "Cargo.toml").resolve()
    ]
    if len(roots) != 1:
        raise RuntimeError("the WinPE bootstrap root package is ambiguous")

    reachable = set()
    pending = [roots[0]["id"]]
    while pending:
        package_id = pending.pop()
        if package_id in reachable:
            continue
        reachable.add(package_id)
        pending.extend(dependency["pkg"] for dependency in nodes[package_id]["deps"])

    return [
        packages[package_id]
        for package_id in reachable
        if package_id != roots[0]["id"]
    ]


def license_files(package):
    package_root = Path(package["manifest_path"]).parent
    candidates = []
    for path in package_root.iterdir():
        lowered = path.name.lower()
        if path.is_file() and lowered.startswith(("license", "copying", "notice")):
            candidates.append(path)
    if not candidates:
        raise RuntimeError(
            "{} {} has no distributable license text".format(
                package["name"], package["version"]
            )
        )
    return sorted(candidates, key=lambda path: path.name.lower())


def markdown_cell(value):
    return str(value).replace("|", "\\|").replace("\n", " ")


def render_notice():
    metadata = cargo_metadata()
    packages = sorted(
        reachable_packages(metadata),
        key=lambda package: (package["name"].lower(), package["version"]),
    )
    lock_bytes = (CRATE_ROOT / "Cargo.lock").read_bytes()
    lock_digest = hashlib.sha256(lock_bytes).hexdigest()

    texts = {}
    package_texts = {}
    for package in packages:
        expression = package.get("license")
        if not expression:
            raise RuntimeError(
                "{} {} has no declared license".format(
                    package["name"], package["version"]
                )
            )
        keys = []
        for path in license_files(package):
            raw = path.read_bytes().replace(b"\r\n", b"\n")
            digest = hashlib.sha256(raw).hexdigest()
            try:
                content = raw.decode("utf-8")
            except UnicodeDecodeError as error:
                raise RuntimeError("{} is not UTF-8: {}".format(path, error))
            record = texts.setdefault(
                digest,
                {"content": content.rstrip() + "\n", "uses": []},
            )
            record["uses"].append(
                "{} {} ({})".format(package["name"], package["version"], path.name)
            )
            keys.append(digest)
        package_texts[package["id"]] = keys

    lines = [
        "# PXEase WinPE bootstrap third-party notices",
        "",
        "This file is generated from `Tools/WinPEBootstrap/Cargo.lock` by",
        "`Scripts/generate-winpe-third-party-notices.py`. It covers the exact",
        "Rust packages reachable for the shipped `x86_64-pc-windows-gnu` helper.",
        "",
        "Cargo.lock SHA-256: `{}`".format(lock_digest),
        "",
        "| Package | Version | Declared license | Upstream |",
        "| --- | ---: | --- | --- |",
    ]
    for package in packages:
        upstream = (
            package.get("repository")
            or package.get("homepage")
            or "https://crates.io/crates/{}/{}".format(
                package["name"], package["version"]
            )
        )
        lines.append(
            "| `{}` | `{}` | `{}` | {} |".format(
                markdown_cell(package["name"]),
                markdown_cell(package["version"]),
                markdown_cell(package["license"]),
                markdown_cell(upstream),
            )
        )

    lines.extend(["", "## Exact license texts", ""])
    for digest in sorted(texts):
        record = texts[digest]
        lines.extend(
            [
                "### `{}`".format(digest),
                "",
                "Applies to: {}".format(", ".join(sorted(record["uses"]))),
                "",
                "```text",
                record["content"].rstrip(),
                "```",
                "",
            ]
        )
    return "\n".join(lines).rstrip() + "\n"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--check", action="store_true")
    arguments = parser.parse_args()

    try:
        rendered = render_notice()
    except (RuntimeError, OSError, KeyError, ValueError) as error:
        print("notice generation failed: {}".format(error), file=sys.stderr)
        return 1

    output = arguments.output.resolve()
    if arguments.check:
        try:
            existing = output.read_text(encoding="utf-8")
        except OSError as error:
            print("notice check failed: {}".format(error), file=sys.stderr)
            return 1
        if existing != rendered:
            print(
                "WinPE third-party notices are stale; regenerate with {}".format(
                    Path(__file__).name
                ),
                file=sys.stderr,
            )
            return 1
        print("WinPE third-party notices are current.")
        return 0

    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(rendered, encoding="utf-8")
    print("Generated {}".format(output))
    return 0


if __name__ == "__main__":
    sys.exit(main())

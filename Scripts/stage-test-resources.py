#!/usr/bin/python3
"""Stage source fixtures without duplicating multi-gigabyte GGUF weights."""

import pathlib
import shutil
import sys


def copy_test_resources(source, destination):
    source = source.resolve()
    destination = destination.absolute()
    bundles = [parent for parent in destination.parents if parent.suffix == ".xctest"]
    if len(bundles) != 1 or bundles[0].is_symlink() or not bundles[0].is_dir():
        raise ValueError("fixture destination must be inside an existing test bundle")
    root = bundles[0]
    relative = destination.relative_to(root)
    for index in range(1, len(relative.parts) + 1):
        if (root / pathlib.Path(*relative.parts[:index])).is_symlink():
            raise ValueError("fixture destination contains a symbolic-link ancestor")
    destination = root.resolve() / relative
    if destination.exists() or destination == source or \
            destination.is_relative_to(source) or source.is_relative_to(destination):
        raise ValueError("fixture destination already exists or overlaps its source")
    shutil.copytree(source, destination, symlinks=True,
                    ignore=lambda _directory, names: [name for name in names if name.lower().endswith(".gguf")])


def main():
    if len(sys.argv) != 2:
        raise ValueError("usage: stage-test-resources.py /path/to/tests.xctest/.../Resources")
    source = pathlib.Path(__file__).resolve().parent.parent / "Resources"
    copy_test_resources(source, pathlib.Path(sys.argv[1]))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as error:
        print(f"Test resource staging failed: {error}", file=sys.stderr)
        sys.exit(65)

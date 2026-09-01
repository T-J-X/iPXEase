#!/usr/bin/env python3
"""Fail-closed repair for a Core ML 8.2 dynamic-expand MIL defect.

Core ML tools 8.2 can lower PyTorch ``expand(batch, -1, sequence, sequence)``
into a ``tile`` repeat vector that retains the PyTorch ``-1`` sentinel. macOS
27 rejects that invalid repeat before prediction. This tool recognizes only
the verified four-dimensional lowering, replaces the preserved-dimension
sentinel with the already-declared scalar one, and refuses ambiguous input.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import pathlib
import re
import stat
import sys


SCALAR_INT32_CONST = re.compile(
    r"tensor<int32,\s*\[\]>\s+(?P<name>[A-Za-z_][A-Za-z0-9_]*)\s*=\s*"
    r"const\(\).*?val\s*=\s*tensor<int32,\s*\[\]>\((?P<value>-?[0-9]+)\)"
)
CONCAT_INT32_4 = re.compile(
    r"tensor<int32,\s*\[4\]>\s+(?P<name>[A-Za-z_][A-Za-z0-9_]*)\s*=\s*"
    r"concat\(.*?values\s*=\s*\((?P<values>[^)]*)\)"
)
REAL_DIV_INT32_4 = re.compile(
    r"tensor<int32,\s*\[4\]>\s+(?P<name>[A-Za-z_][A-Za-z0-9_]*)\s*=\s*"
    r"real_div\(\s*x\s*=\s*(?P<x>[A-Za-z_][A-Za-z0-9_]*)\s*,"
)
TILE_REPETITIONS = re.compile(
    r"\btile\(\s*reps\s*=\s*(?P<reps>[A-Za-z_][A-Za-z0-9_]*)\s*,"
)
HARDENING_REVISION = "negative-one-expand-sentinel-v1"


class HardeningError(RuntimeError):
    pass


def _symbols(raw_values: str) -> list[str]:
    return [value.strip() for value in raw_values.split(",")]


def _unsafe_broadcasts(text: str) -> list[tuple[int, re.Match[str], int]]:
    lines = text.splitlines(keepends=True)
    scalar_values: dict[str, int] = {}
    real_div_sources: dict[str, str] = {}
    tile_repetitions: list[str] = []

    for line in lines:
        if match := SCALAR_INT32_CONST.search(line):
            name = match.group("name")
            value = int(match.group("value"))
            previous = scalar_values.setdefault(name, value)
            if previous != value:
                raise HardeningError(f"conflicting scalar definitions for {name}")
        if match := REAL_DIV_INT32_4.search(line):
            name = match.group("name")
            source = match.group("x")
            previous = real_div_sources.setdefault(name, source)
            if previous != source:
                raise HardeningError(f"conflicting real_div definitions for {name}")
        if match := TILE_REPETITIONS.search(line):
            tile_repetitions.append(match.group("reps"))

    unsafe: list[tuple[int, re.Match[str], int]] = []
    for line_index, line in enumerate(lines):
        match = CONCAT_INT32_4.search(line)
        if match is None:
            continue
        values = _symbols(match.group("values"))
        if len(values) != 4:
            continue
        first, preserved, sequence_a, sequence_b = values
        if not (
            scalar_values.get(first) == 1
            and scalar_values.get(preserved) == -1
            and sequence_a == sequence_b
        ):
            continue
        repeat_symbols = {
            name for name, source in real_div_sources.items() if source == match.group("name")
        }
        consumer_count = sum(repetition in repeat_symbols for repetition in tile_repetitions)
        if consumer_count == 2:
            unsafe.append((line_index, match, consumer_count))
    return unsafe


def _write_atomic(path: pathlib.Path, text: str, mode: int) -> None:
    temporary = path.with_name(f".{path.name}.pxe-hardening-{os.getpid()}")
    try:
        with temporary.open("x", encoding="utf-8", newline="") as handle:
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(temporary, stat.S_IMODE(mode))
        os.replace(temporary, path)
    finally:
        try:
            temporary.unlink()
        except FileNotFoundError:
            pass


def repair(path: pathlib.Path) -> int:
    text = path.read_text(encoding="utf-8")
    unsafe = _unsafe_broadcasts(text)
    if len(unsafe) != 1:
        raise HardeningError(
            f"expected exactly one unsafe broadcast; observed {len(unsafe)}"
        )

    line_index, match, consumer_count = unsafe[0]
    lines = text.splitlines(keepends=True)
    values = _symbols(match.group("values"))
    values[1] = values[0]
    line = lines[line_index]
    lines[line_index] = (
        line[: match.start("values")]
        + ", ".join(values)
        + line[match.end("values") :]
    )
    repaired = "".join(lines)
    if _unsafe_broadcasts(repaired):
        raise HardeningError("unsafe broadcast remains after the bounded repair")
    _write_atomic(path, repaired, path.stat().st_mode)
    return consumer_count


def check(path: pathlib.Path) -> None:
    unsafe_count = len(_unsafe_broadcasts(path.read_text(encoding="utf-8")))
    if unsafe_count:
        raise HardeningError(f"unsafe-broadcasts={unsafe_count}")
    print("unsafe-broadcasts=0")


def check_manifest(path: pathlib.Path) -> None:
    if path.is_symlink() or not path.is_file():
        raise HardeningError("model manifest must be a regular non-symbolic-link file")
    try:
        manifest = json.loads(path.read_text(encoding="utf-8"))
        hardening = manifest["provenance"]["conversion"]["milBroadcastHardening"]
        revision = hardening["revision"]
        script_digest = hardening["scriptSHA256"]
    except (KeyError, TypeError, json.JSONDecodeError) as error:
        raise HardeningError("model manifest has no valid MIL hardening provenance") from error
    actual_digest = hashlib.sha256(pathlib.Path(__file__).read_bytes()).hexdigest()
    if revision != HARDENING_REVISION or script_digest != actual_digest:
        raise HardeningError("model manifest MIL hardening provenance does not match this script")
    print(f"manifest-hardening={HARDENING_REVISION} script-sha256={actual_digest}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--manifest", type=pathlib.Path)
    parser.add_argument("model_mil", type=pathlib.Path)
    arguments = parser.parse_args()
    path = arguments.model_mil
    if path.is_symlink() or not path.is_file():
        raise HardeningError("model.mil must be a regular non-symbolic-link file")
    if arguments.check:
        check(path)
        if arguments.manifest is not None:
            check_manifest(arguments.manifest)
        return 0
    if arguments.manifest is not None:
        raise HardeningError("--manifest is valid only with --check")
    consumer_count = repair(path)
    print(f"repaired=1 tile-consumers={consumer_count}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (HardeningError, OSError, UnicodeError) as error:
        print(f"Gemma MIL hardening failed: {error}", file=sys.stderr)
        raise SystemExit(65)

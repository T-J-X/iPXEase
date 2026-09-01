#!/bin/bash
set -euo pipefail

die() {
  echo "ERROR: $*" >&2
  exit 1
}

usage() {
  echo "Usage: bash CODEX_LUNA_R0_RUNBOOK_V14/finalize_v14.sh --output-dir /absolute/existing/directory"
}

if [[ $# -ne 2 || "$1" != "--output-dir" ]]; then
  usage
  exit 2
fi

OUT_DIR=$2
[[ "$OUT_DIR" == /* ]] || die "output directory must be an explicit absolute path"
[[ -d "$OUT_DIR" ]] || die "output directory does not exist: $OUT_DIR"
[[ ! -L "$OUT_DIR" ]] || die "output directory may not be a symlink"
[[ -w "$OUT_DIR" ]] || die "output directory is not writable"

RUNBOOK_DIR=$(cd "$(dirname "$0")" && pwd -P)
RUNBOOK_REAL=$RUNBOOK_DIR
REPO_ROOT=$(cd "$RUNBOOK_DIR/.." && pwd -P)
RUNBOOK_REL=${RUNBOOK_DIR#"$REPO_ROOT"/}
OUT_REAL=$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$OUT_DIR")

case "$OUT_REAL/" in
  "$RUNBOOK_REAL/"*) die "output directory must be outside the source runbook" ;;
esac

HASH_NAME=V14_PACKAGE_SHA256SUMS.txt
ZIP_NAME=CODEX_LUNA_R0_RUNBOOK_V14.zip
ZIP_HASH_NAME=CODEX_LUNA_R0_RUNBOOK_V14.zip.sha256

for name in "$HASH_NAME" "$ZIP_NAME" "$ZIP_HASH_NAME"; do
  [[ ! -e "$OUT_REAL/$name" ]] || die "refusing to overwrite existing output: $OUT_REAL/$name"
done

bash "$RUNBOOK_DIR/validate_v14.sh" --require-final
PACKET_COMMIT=$(git -C "$REPO_ROOT" rev-parse HEAD)

TEMP_DIR=$(mktemp -d "$OUT_REAL/.v14-finalize.XXXXXX")
cleanup() {
  if [[ -n "$TEMP_DIR" && -d "$TEMP_DIR" ]]; then
    case "$TEMP_DIR" in
      "$OUT_REAL"/.v14-finalize.*) rm -rf -- "$TEMP_DIR" ;;
      *) echo "WARNING: refusing unexpected temporary cleanup path: $TEMP_DIR" >&2 ;;
    esac
  fi
}
trap cleanup EXIT HUP INT TERM

python3 - "$REPO_ROOT" "$PACKET_COMMIT" "$RUNBOOK_REL" "$TEMP_DIR" <<'PY'
import csv
import hashlib
import io
import pathlib
import stat
import subprocess
import sys
import zipfile

repository = pathlib.Path(sys.argv[1])
commit = sys.argv[2]
prefix = sys.argv[3]
output = pathlib.Path(sys.argv[4])
hash_name = "V14_PACKAGE_SHA256SUMS.txt"
zip_name = "CODEX_LUNA_R0_RUNBOOK_V14.zip"
zip_hash_name = "CODEX_LUNA_R0_RUNBOOK_V14.zip.sha256"

def committed_blob(relative):
    repository_path = f"{prefix}/{relative}"
    listing = subprocess.check_output(
        ["git", "-C", str(repository), "ls-tree", commit, "--", repository_path],
        text=True,
    ).rstrip("\n")
    if not listing or "\t" not in listing:
        raise SystemExit(f"committed packet file is missing: {relative}")
    metadata, listed_path = listing.split("\t", 1)
    fields = metadata.split()
    if len(fields) != 3 or listed_path != repository_path:
        raise SystemExit(f"unexpected Git tree record for packet file: {relative}")
    mode, object_type, _ = fields
    if object_type != "blob" or mode not in {"100644", "100755"}:
        raise SystemExit(f"unsafe committed packet object: {relative}")
    return subprocess.check_output(
        ["git", "-C", str(repository), "cat-file", "blob", f"{commit}:{repository_path}"]
    )

manifest_bytes = committed_blob("V14_MANIFEST.tsv")
with io.StringIO(manifest_bytes.decode("utf-8"), newline="") as stream:
    rows = list(csv.DictReader(stream, delimiter="\t"))

required = sorted(row["path"] for row in rows if row["class"] == "required")
generated = sorted(row["path"] for row in rows if row["class"] == "generated")
if generated != [hash_name]:
    raise SystemExit("unexpected generated-file inventory")

hash_lines = []
payloads = {}
for rel in required:
    data = committed_blob(rel)
    payloads[rel] = data
    digest = hashlib.sha256(data).hexdigest()
    hash_lines.append(f"{digest}  {prefix}/{rel}\n")

hash_bytes = "".join(hash_lines).encode("utf-8")
(output / hash_name).write_bytes(hash_bytes)

archive_path = output / zip_name
with zipfile.ZipFile(
    archive_path,
    mode="x",
    compression=zipfile.ZIP_STORED,
    strict_timestamps=True,
) as archive:
    members = dict(payloads)
    members[hash_name] = hash_bytes
    for rel in sorted(members):
        info = zipfile.ZipInfo(f"{prefix}/{rel}", date_time=(1980, 1, 1, 0, 0, 0))
        info.compress_type = zipfile.ZIP_STORED
        info.create_system = 3
        mode = 0o755 if rel.endswith(".sh") else 0o644
        info.external_attr = (stat.S_IFREG | mode) << 16
        info.flag_bits |= 0x800
        archive.writestr(info, members[rel], compress_type=zipfile.ZIP_STORED)

with zipfile.ZipFile(archive_path, "r") as archive:
    names = archive.namelist()
    expected = [f"{prefix}/{rel}" for rel in sorted(required + [hash_name])]
    if names != expected:
        raise SystemExit("archive member inventory or ordering mismatch")
    for info in archive.infolist():
        parts = pathlib.PurePosixPath(info.filename).parts
        if info.filename.startswith("/") or ".." in parts or info.is_dir():
            raise SystemExit(f"unsafe archive member: {info.filename}")
        if info.date_time != (1980, 1, 1, 0, 0, 0):
            raise SystemExit(f"non-deterministic member timestamp: {info.filename}")
    bad = archive.testzip()
    if bad is not None:
        raise SystemExit(f"archive CRC failure: {bad}")

archive_hash = hashlib.sha256(archive_path.read_bytes()).hexdigest()
(output / zip_hash_name).write_text(f"{archive_hash}  {zip_name}\n", encoding="utf-8")
PY

CURRENT_HEAD=$(git -C "$REPO_ROOT" rev-parse HEAD)
[[ "$CURRENT_HEAD" == "$PACKET_COMMIT" ]] || die "repository HEAD changed during finalization"
bash "$RUNBOOK_DIR/validate_v14.sh" --require-final
PUBLISH_HEAD=$(git -C "$REPO_ROOT" rev-parse HEAD)
[[ "$PUBLISH_HEAD" == "$PACKET_COMMIT" ]] || die "repository HEAD changed during final validation"

mv "$TEMP_DIR/$HASH_NAME" "$OUT_REAL/$HASH_NAME"
mv "$TEMP_DIR/$ZIP_NAME" "$OUT_REAL/$ZIP_NAME"
mv "$TEMP_DIR/$ZIP_HASH_NAME" "$OUT_REAL/$ZIP_HASH_NAME"
rmdir "$TEMP_DIR"
TEMP_DIR=
trap - EXIT HUP INT TERM

echo "V14 deterministic finalization complete:"
echo "  committed packet: $PACKET_COMMIT"
echo "  $OUT_REAL/$HASH_NAME"
echo "  $OUT_REAL/$ZIP_NAME"
echo "  $OUT_REAL/$ZIP_HASH_NAME"

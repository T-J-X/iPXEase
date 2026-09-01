#!/bin/bash
set -u
set -o pipefail

ERRORS=0
NOTES=0
REQUIRE_FINAL=0

usage() {
  echo "Usage: bash CODEX_LUNA_R0_RUNBOOK_V14/validate_v14.sh [--require-final]"
}

fail() {
  echo "ERROR: $*" >&2
  ERRORS=$((ERRORS + 1))
}

note() {
  echo "NOTE: $*"
  NOTES=$((NOTES + 1))
}

if [[ $# -gt 1 ]]; then
  usage
  exit 2
fi
if [[ $# -eq 1 ]]; then
  if [[ "$1" == "--require-final" ]]; then
    REQUIRE_FINAL=1
  else
    usage
    exit 2
  fi
fi

RUNBOOK_DIR=$(cd "$(dirname "$0")" && pwd -P)
REPO_ROOT=$(cd "$RUNBOOK_DIR/.." && pwd -P)
RUNBOOK_REL=${RUNBOOK_DIR#"$REPO_ROOT"/}
MANIFEST="$RUNBOOK_DIR/V14_MANIFEST.tsv"
IDENTITY="$RUNBOOK_DIR/PASS09_FINAL_IDENTITY.env"
IDENTITY_REL=${IDENTITY#"$REPO_ROOT"/}
PLACEHOLDER_PREFIX="__""FILL_"

for tool in python3 git shasum grep awk find; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    fail "required tool is unavailable: $tool"
  fi
done

[[ -f "$MANIFEST" ]] || fail "missing V14_MANIFEST.tsv"
[[ -f "$IDENTITY" ]] || fail "missing PASS09_FINAL_IDENTITY.env"

if [[ -f "$MANIFEST" ]] && command -v python3 >/dev/null 2>&1; then
  if ! python3 - "$RUNBOOK_DIR" "$MANIFEST" <<'PY'
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
manifest = pathlib.Path(sys.argv[2])
issues = []
lines = manifest.read_text(encoding="utf-8").splitlines()
if not lines or lines[0] != "path\tclass\tpurpose":
    issues.append("manifest header must be path<TAB>class<TAB>purpose")

entries = {}
for number, line in enumerate(lines[1:], 2):
    fields = line.split("\t")
    if len(fields) != 3:
        issues.append(f"manifest line {number} does not have three tab-separated fields")
        continue
    rel, kind, purpose = fields
    path = pathlib.PurePosixPath(rel)
    if not rel or path.is_absolute() or ".." in path.parts or "\\" in rel:
        issues.append(f"manifest line {number} has unsafe path: {rel!r}")
    if rel in entries:
        issues.append(f"manifest duplicate path: {rel}")
    if kind not in {"required", "generated"}:
        issues.append(f"manifest line {number} has invalid class: {kind}")
    if not purpose.strip():
        issues.append(f"manifest line {number} has empty purpose")
    entries[rel] = kind

for rel, kind in entries.items():
    target = root / rel
    if target.is_symlink():
        issues.append(f"symlinks are forbidden in packet: {rel}")
    elif kind == "required" and not target.is_file():
        issues.append(f"required packet file is missing: {rel}")
    elif kind == "generated" and target.exists() and not target.is_file():
        issues.append(f"generated packet path is not a file: {rel}")

actual = {
    path.relative_to(root).as_posix()
    for path in root.rglob("*")
    if path.is_file() or path.is_symlink()
}
unknown = sorted(actual - set(entries))
if unknown:
    issues.append("unmanifested packet files: " + ", ".join(unknown))

required_in_manifest = {rel for rel, kind in entries.items() if kind == "required"}
missing_actual = sorted(required_in_manifest - actual)
if missing_actual:
    issues.append("required manifest files absent: " + ", ".join(missing_actual))

generated = sorted(rel for rel, kind in entries.items() if kind == "generated")
if generated != ["V14_PACKAGE_SHA256SUMS.txt"]:
    issues.append("generated inventory must contain only V14_PACKAGE_SHA256SUMS.txt")

if issues:
    for issue in issues:
        print("MANIFEST:", issue, file=sys.stderr)
    raise SystemExit(1)
PY
  then
    fail "manifest inventory validation failed"
  fi
fi

PROMPT_COUNT=$(find "$RUNBOOK_DIR/FIRST_PROMPTS" -maxdepth 1 -type f -name 'PASS_*_FIRST_PROMPT.md' 2>/dev/null | wc -l | tr -d ' ')
if [[ "$PROMPT_COUNT" != "7" ]]; then
  fail "expected exactly seven Pass 10-16 first prompts; found $PROMPT_COUNT"
fi

require_text() {
  local file=$1
  local pattern=$2
  local description=$3
  if ! grep -Eqi "$pattern" "$file"; then
    fail "$(basename "$file") lacks required contract: $description"
  fi
}

for prompt_name in \
  PASS_10_FIRST_PROMPT.md \
  PASS_11_FIRST_PROMPT.md \
  PASS_12_FIRST_PROMPT.md \
  PASS_13_FIRST_PROMPT.md \
  PASS_14_FIRST_PROMPT.md \
  PASS_15_FIRST_PROMPT.md \
  PASS_16_FIRST_PROMPT.md; do
  prompt="$RUNBOOK_DIR/FIRST_PROMPTS/$prompt_name"
  if [[ ! -f "$prompt" ]]; then
    fail "missing first prompt: $prompt_name"
    continue
  fi
  require_text "$prompt" '/Users/terry/Documents/PXE' 'direct saved checkout'
  require_text "$prompt" 'master only' 'master-only branch policy'
  require_text "$prompt" 'worktree' 'no-worktree policy'
  require_text "$prompt" 'preserve.*(pre-existing|concurrent)|pre-existing.*preserve|concurrent.*preserve' 'concurrent-change preservation'
  require_text "$prompt" 'fresh evidence root' 'fresh evidence-root discipline'
  require_text "$prompt" 'preflight' 'preflight-before-Start discipline'
  require_text "$prompt" 'find-defect' 'defect-fix-restart loop'
  require_text "$prompt" 'No false claims' 'truthful claim boundary'
  require_text "$prompt" 'commit' 'coherent commit checkpoint'
  require_text "$prompt" 'push' 'gated normal push checkpoint'
  require_text "$prompt" 'Never force|never force' 'no-force remote policy'
  require_text "$prompt" 'gpt-5\.6-sol' 'Sol model selection'
  require_text "$prompt" 'ultra' 'ultra reasoning selection'
  require_text "$prompt" 'Fast mode' 'Fast-mode selection'
done

require_text "$RUNBOOK_DIR/FIRST_PROMPTS/PASS_10_FIRST_PROMPT.md" 'Build 98' 'fresh Build 98'
require_text "$RUNBOOK_DIR/FIRST_PROMPTS/PASS_10_FIRST_PROMPT.md" 'unattended first' 'unattended-SMB-first route'
require_text "$RUNBOOK_DIR/FIRST_PROMPTS/PASS_10_FIRST_PROMPT.md" 'old unattended Windows image' 'old image retention'
require_text "$RUNBOOK_DIR/FIRST_PROMPTS/PASS_10_FIRST_PROMPT.md" 'Test Boot stays disabled' 'disabled Test Boot'
require_text "$RUNBOOK_DIR/FIRST_PROMPTS/PASS_11_FIRST_PROMPT.md" 'confirmation, not a second redesign' 'installed confirmation only'
require_text "$RUNBOOK_DIR/FIRST_PROMPTS/PASS_12_FIRST_PROMPT.md" 'condition-based' 'condition-based latency'
require_text "$RUNBOOK_DIR/FIRST_PROMPTS/PASS_13_FIRST_PROMPT.md" 'clean current-tip' 'clean current-tip qualification'
require_text "$RUNBOOK_DIR/FIRST_PROMPTS/PASS_14_FIRST_PROMPT.md" 'activation/sign-in/licensing|sign-in/activation/licensing' 'deferred account integration'
require_text "$RUNBOOK_DIR/FIRST_PROMPTS/PASS_14_FIRST_PROMPT.md" 'physical laptop|physical-laptop' 'physical client before soak'
require_text "$RUNBOOK_DIR/FIRST_PROMPTS/PASS_15_FIRST_PROMPT.md" '24 accountable hours' '24-hour accountable soak'
require_text "$RUNBOOK_DIR/FIRST_PROMPTS/PASS_16_FIRST_PROMPT.md" 'fresh clone' 'fresh-clone audit'
require_text "$RUNBOOK_DIR/FIRST_PROMPTS/PASS_16_FIRST_PROMPT.md" 'no patch-after-soak|no-patch-after-soak|There is no patch-after-soak' 'no patch-after-soak lane'

LEAKED=$(grep -RIl --exclude='PASS09_FINAL_IDENTITY.env' "$PLACEHOLDER_PREFIX" "$RUNBOOK_DIR" 2>/dev/null || true)
if [[ -n "$LEAKED" ]]; then
  while IFS= read -r leaked; do
    fail "integration placeholder leaked outside central identity file: $leaked"
  done <<< "$LEAKED"
fi

STALE_PATTERN='CODEX_LUNA_R0_RUNBOOK_V1''3|V1''3_AUTHORITY|V1''3_SOURCE'
STALE=$(grep -REn "$STALE_PATTERN" "$RUNBOOK_DIR" 2>/dev/null || true)
if [[ -n "$STALE" ]]; then
  echo "$STALE" >&2
  fail "stale predecessor package references found"
fi

if find "$RUNBOOK_DIR" -type f \( -name '*.zip' -o -name '*.zip.sha256' \) | grep -q .; then
  fail "final archive material must not exist inside the source runbook"
fi
if [[ -e "$RUNBOOK_DIR/V14_PACKAGE_SHA256SUMS.txt" ]]; then
  fail "generated package hash list belongs in the explicit finalization output, not the source runbook"
fi

if command -v python3 >/dev/null 2>&1; then
  if ! python3 - "$RUNBOOK_DIR" <<'PY'
import pathlib
import re
import sys
import urllib.parse

root = pathlib.Path(sys.argv[1])
issues = []
pattern = re.compile(r"\[[^\]]*\]\(([^)]+)\)")
for document in sorted(root.rglob("*.md")):
    text = document.read_text(encoding="utf-8")
    for raw in pattern.findall(text):
        target = raw.strip()
        if target.startswith("<") and target.endswith(">"):
            target = target[1:-1]
        if not target or target.startswith(("#", "http://", "https://", "mailto:")):
            continue
        target = urllib.parse.unquote(target.split("#", 1)[0])
        resolved = pathlib.Path(target) if target.startswith("/") else document.parent / target
        if not resolved.exists():
            issues.append(f"{document.relative_to(root)} -> {target}")
if issues:
    for issue in issues:
        print("LINK:", issue, file=sys.stderr)
    raise SystemExit(1)
PY
  then
    fail "local Markdown link validation failed"
  fi
fi

for script in "$RUNBOOK_DIR/validate_v14.sh" "$RUNBOOK_DIR/finalize_v14.sh"; do
  if [[ -f "$script" ]] && ! bash -n "$script"; then
    fail "shell syntax failed: $(basename "$script")"
  fi
done

if [[ -f "$REPO_ROOT/README.md" ]]; then
  require_text "$REPO_ROOT/README.md" 'CODEX_LUNA_R0_RUNBOOK_V14/README_FIRST.md' 'root README V14 route'
  require_text "$REPO_ROOT/README.md" 'PXEase-Website' 'root README separate website product'
else
  fail "root README.md is missing"
fi

env_value() {
  awk -F= -v wanted="$1" '$1 == wanted {sub(/^[^=]*=/, ""); print}' "$IDENTITY"
}

if [[ -f "$IDENTITY" ]] && command -v python3 >/dev/null 2>&1; then
  if ! python3 - "$IDENTITY" \
    PASS09_FINAL_STATE \
    PASS09_FINAL_SOURCE_COMMIT \
    PASS09_FINAL_SOURCE_TREE \
    PASS09_FINAL_DOCUMENTATION_COMMIT \
    PASS09_FINAL_DOCUMENTATION_TREE \
    PASS09_FINAL_ORIGIN_MASTER_COMMIT \
    PASS09_FINAL_EVIDENCE_ROOT \
    PASS09_FINAL_EVIDENCE_MANIFEST_SHA256 \
    PASS09_FINAL_RESULT_SHA256 \
    PASS09_FINAL_EVIDENCE_INDEX_SHA256 \
    PASS09_FINAL_LIMITATIONS_SHA256 \
    PASS09_FINAL_CONTROL_LEDGER_SHA256 \
    PASS09_FINALIZED_UTC \
    PASS09_FINALIZED_BY <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
required = sys.argv[2:]
seen = {}
issues = []
for number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
    line = raw.strip()
    if not line or line.startswith("#"):
        continue
    if "=" not in line:
        issues.append(f"line {number} is not KEY=VALUE")
        continue
    key, value = line.split("=", 1)
    if key in seen:
        issues.append(f"duplicate key: {key}")
    if not key or not value:
        issues.append(f"empty key/value on line {number}")
    seen[key] = value
missing = [key for key in required if key not in seen]
extra = [key for key in seen if key not in required]
if missing:
    issues.append("missing keys: " + ", ".join(missing))
if extra:
    issues.append("unexpected keys: " + ", ".join(extra))
if issues:
    for issue in issues:
        print("IDENTITY:", issue, file=sys.stderr)
    raise SystemExit(1)
PY
  then
    fail "central identity schema validation failed"
  fi
fi

STATE=$(env_value PASS09_FINAL_STATE 2>/dev/null || true)
if [[ "$STATE" == "PENDING_INTEGRATION" ]]; then
  for key in \
    PASS09_FINAL_SOURCE_COMMIT \
    PASS09_FINAL_SOURCE_TREE \
    PASS09_FINAL_DOCUMENTATION_COMMIT \
    PASS09_FINAL_DOCUMENTATION_TREE \
    PASS09_FINAL_ORIGIN_MASTER_COMMIT \
    PASS09_FINAL_EVIDENCE_ROOT \
    PASS09_FINAL_EVIDENCE_MANIFEST_SHA256 \
    PASS09_FINAL_RESULT_SHA256 \
    PASS09_FINAL_EVIDENCE_INDEX_SHA256 \
    PASS09_FINAL_LIMITATIONS_SHA256 \
    PASS09_FINAL_CONTROL_LEDGER_SHA256 \
    PASS09_FINALIZED_UTC \
    PASS09_FINALIZED_BY; do
    value=$(env_value "$key" 2>/dev/null || true)
    case "$value" in
      "$PLACEHOLDER_PREFIX"*) ;;
      *) fail "pending identity contains a non-placeholder value for $key" ;;
    esac
  done
  note "Pass 09 final identity is explicitly pending integration; no final hash/archive is allowed"
  if [[ "$REQUIRE_FINAL" == "1" ]]; then
    fail "--require-final rejects PENDING_INTEGRATION"
  fi
elif [[ "$STATE" == "FINALIZED" ]]; then
  if grep -q "$PLACEHOLDER_PREFIX" "$IDENTITY"; then
    fail "FINALIZED identity still contains placeholders"
  fi
else
  fail "PASS09_FINAL_STATE must be PENDING_INTEGRATION or FINALIZED"
fi

is_git_sha() {
  [[ "$1" =~ ^[0-9a-f]{40}$ ]]
}

is_sha256() {
  [[ "$1" =~ ^[0-9a-f]{64}$ ]]
}

hash_file() {
  shasum -a 256 "$1" | awk '{print $1}'
}

check_git_format() {
  local key=$1
  local value=$2
  is_git_sha "$value" || fail "$key is not a lowercase 40-hex Git identity"
}

check_sha256_format() {
  local key=$1
  local value=$2
  is_sha256 "$value" || fail "$key is not a lowercase 64-hex SHA-256"
}

if [[ "$STATE" == "FINALIZED" ]]; then
  SOURCE_COMMIT=$(env_value PASS09_FINAL_SOURCE_COMMIT)
  SOURCE_TREE=$(env_value PASS09_FINAL_SOURCE_TREE)
  DOC_COMMIT=$(env_value PASS09_FINAL_DOCUMENTATION_COMMIT)
  DOC_TREE=$(env_value PASS09_FINAL_DOCUMENTATION_TREE)
  REMOTE_COMMIT=$(env_value PASS09_FINAL_ORIGIN_MASTER_COMMIT)
  EVIDENCE_ROOT=$(env_value PASS09_FINAL_EVIDENCE_ROOT)
  EVIDENCE_MANIFEST_HASH=$(env_value PASS09_FINAL_EVIDENCE_MANIFEST_SHA256)
  RESULT_HASH=$(env_value PASS09_FINAL_RESULT_SHA256)
  INDEX_HASH=$(env_value PASS09_FINAL_EVIDENCE_INDEX_SHA256)
  LIMITATIONS_HASH=$(env_value PASS09_FINAL_LIMITATIONS_SHA256)
  LEDGER_HASH=$(env_value PASS09_FINAL_CONTROL_LEDGER_SHA256)
  FINAL_UTC=$(env_value PASS09_FINALIZED_UTC)
  FINAL_BY=$(env_value PASS09_FINALIZED_BY)

  check_git_format PASS09_FINAL_SOURCE_COMMIT "$SOURCE_COMMIT"
  check_git_format PASS09_FINAL_SOURCE_TREE "$SOURCE_TREE"
  check_git_format PASS09_FINAL_DOCUMENTATION_COMMIT "$DOC_COMMIT"
  check_git_format PASS09_FINAL_DOCUMENTATION_TREE "$DOC_TREE"
  check_git_format PASS09_FINAL_ORIGIN_MASTER_COMMIT "$REMOTE_COMMIT"
  check_sha256_format PASS09_FINAL_EVIDENCE_MANIFEST_SHA256 "$EVIDENCE_MANIFEST_HASH"
  check_sha256_format PASS09_FINAL_RESULT_SHA256 "$RESULT_HASH"
  check_sha256_format PASS09_FINAL_EVIDENCE_INDEX_SHA256 "$INDEX_HASH"
  check_sha256_format PASS09_FINAL_LIMITATIONS_SHA256 "$LIMITATIONS_HASH"
  check_sha256_format PASS09_FINAL_CONTROL_LEDGER_SHA256 "$LEDGER_HASH"

  [[ "$EVIDENCE_ROOT" == /* ]] || fail "PASS09_FINAL_EVIDENCE_ROOT must be absolute"
  [[ "$FINAL_UTC" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || fail "PASS09_FINALIZED_UTC must be second-precision UTC"
  [[ "$FINAL_BY" =~ ^[A-Za-z0-9._@-]+$ ]] || fail "PASS09_FINALIZED_BY must be a shell-safe accountable identifier"

  PACKET_STATUS=$(git -C "$REPO_ROOT" status --porcelain=v1 -- "$RUNBOOK_REL" 2>/dev/null || true)
  if [[ -n "$PACKET_STATUS" ]]; then
    fail "FINALIZED V14 packet has uncommitted or untracked bytes"
  fi

  HEAD_COMMIT=$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || true)
  check_git_format HEAD "$HEAD_COMMIT"
  HEAD_IDENTITY_OBJECT="${HEAD_COMMIT}:${IDENTITY_REL}"
  if is_git_sha "$HEAD_COMMIT" && git -C "$REPO_ROOT" cat-file -e "$HEAD_IDENTITY_OBJECT" 2>/dev/null; then
    WORKING_IDENTITY_BLOB=$(git -C "$REPO_ROOT" hash-object "$IDENTITY")
    HEAD_IDENTITY_BLOB=$(git -C "$REPO_ROOT" rev-parse "$HEAD_IDENTITY_OBJECT")
    [[ "$WORKING_IDENTITY_BLOB" == "$HEAD_IDENTITY_BLOB" ]] || fail "finalized identity bytes do not match the committed HEAD blob"
  else
    fail "finalized identity file is not committed at HEAD"
  fi

  if is_git_sha "$SOURCE_COMMIT" && git -C "$REPO_ROOT" cat-file -e "$SOURCE_COMMIT^{commit}" 2>/dev/null; then
    ACTUAL_TREE=$(git -C "$REPO_ROOT" rev-parse "$SOURCE_COMMIT^{tree}")
    [[ "$ACTUAL_TREE" == "$SOURCE_TREE" ]] || fail "source commit/tree relationship does not match Git"
  else
    fail "final source commit is not available in the repository"
  fi
  if is_git_sha "$DOC_COMMIT" && git -C "$REPO_ROOT" cat-file -e "$DOC_COMMIT^{commit}" 2>/dev/null; then
    ACTUAL_TREE=$(git -C "$REPO_ROOT" rev-parse "$DOC_COMMIT^{tree}")
    [[ "$ACTUAL_TREE" == "$DOC_TREE" ]] || fail "documentation commit/tree relationship does not match Git"
  else
    fail "final documentation commit is not available in the repository"
  fi

  if is_git_sha "$DOC_COMMIT" && is_git_sha "$HEAD_COMMIT" && [[ -f "$MANIFEST" ]]; then
    while IFS=$'\t' read -r packet_relative packet_class packet_purpose; do
      [[ "$packet_relative" == "path" ]] && continue
      [[ "$packet_class" == "required" ]] || continue
      [[ "$packet_relative" == "PASS09_FINAL_IDENTITY.env" ]] && continue
      documentation_object="${DOC_COMMIT}:${RUNBOOK_REL}/${packet_relative}"
      head_packet_object="${HEAD_COMMIT}:${RUNBOOK_REL}/${packet_relative}"
      if ! git -C "$REPO_ROOT" cat-file -e "$documentation_object" 2>/dev/null; then
        fail "V14 packet file is missing from the documentation commit: $packet_relative"
        continue
      fi
      if ! git -C "$REPO_ROOT" cat-file -e "$head_packet_object" 2>/dev/null; then
        fail "V14 packet file is missing from HEAD: $packet_relative"
        continue
      fi
      documentation_blob=$(git -C "$REPO_ROOT" rev-parse "$documentation_object")
      head_packet_blob=$(git -C "$REPO_ROOT" rev-parse "$head_packet_object")
      [[ "$documentation_blob" == "$head_packet_blob" ]] || fail "V14 packet file drifted after the documentation commit: $packet_relative"
    done < "$MANIFEST"
  fi

  ATTESTATION_COMMIT=
  if is_git_sha "$DOC_COMMIT" && is_git_sha "$HEAD_COMMIT" && [[ -n "${HEAD_IDENTITY_BLOB:-}" ]]; then
    while IFS= read -r candidate_commit; do
      candidate_object="${candidate_commit}:${IDENTITY_REL}"
      candidate_blob=$(git -C "$REPO_ROOT" rev-parse "$candidate_object" 2>/dev/null || true)
      if [[ "$candidate_blob" == "$HEAD_IDENTITY_BLOB" ]]; then
        ATTESTATION_COMMIT=$candidate_commit
        break
      fi
    done < <(git -C "$REPO_ROOT" rev-list --ancestry-path --reverse "$DOC_COMMIT..$HEAD_COMMIT" 2>/dev/null)
  fi
  if ! is_git_sha "$ATTESTATION_COMMIT"; then
    fail "no committed finalized-identity attestation exists after the documentation commit"
  else
    ATTESTATION_PARENT_COUNT=$(git -C "$REPO_ROOT" cat-file -p "$ATTESTATION_COMMIT" | grep -c '^parent ' || true)
    ATTESTATION_PARENT=$(git -C "$REPO_ROOT" rev-parse "$ATTESTATION_COMMIT^" 2>/dev/null || true)
    [[ "$ATTESTATION_PARENT_COUNT" == "1" ]] || fail "identity attestation must be a single-parent commit"
    [[ "$ATTESTATION_PARENT" == "$DOC_COMMIT" ]] || fail "identity attestation must be the immediate child of the documentation commit"
    ATTESTATION_PATHS=$(git -C "$REPO_ROOT" diff-tree --no-commit-id --name-only -r "$ATTESTATION_COMMIT")
    [[ "$ATTESTATION_PATHS" == "$IDENTITY_REL" ]] || fail "identity attestation commit must change only $IDENTITY_REL"
  fi
  if is_git_sha "$REMOTE_COMMIT" && git -C "$REPO_ROOT" cat-file -e "$REMOTE_COMMIT^{commit}" 2>/dev/null; then
    CURRENT_REMOTE=$(git -C "$REPO_ROOT" rev-parse origin/master 2>/dev/null || true)
    if is_git_sha "$CURRENT_REMOTE"; then
      git -C "$REPO_ROOT" merge-base --is-ancestor "$REMOTE_COMMIT" "$CURRENT_REMOTE" 2>/dev/null || fail "finalized integration-boundary commit is not an ancestor of fetched origin/master"
    else
      fail "fetched origin/master is unavailable or malformed"
    fi
    git -C "$REPO_ROOT" merge-base --is-ancestor "$SOURCE_COMMIT" "$REMOTE_COMMIT" 2>/dev/null || fail "source closure is not an ancestor of remote integration boundary"
    git -C "$REPO_ROOT" merge-base --is-ancestor "$DOC_COMMIT" "$REMOTE_COMMIT" 2>/dev/null || fail "documentation closure is not an ancestor of remote integration boundary"
    if is_git_sha "$ATTESTATION_COMMIT"; then
      git -C "$REPO_ROOT" merge-base --is-ancestor "$ATTESTATION_COMMIT" "$CURRENT_REMOTE" 2>/dev/null || fail "identity attestation is not present on fetched origin/master"
    fi
  else
    fail "final remote integration-boundary commit is not available"
  fi

  check_git_blob_hash() {
    local relative_path=$1
    local expected=$2
    local label=$3
    local object="$DOC_COMMIT:$relative_path"
    if ! git -C "$REPO_ROOT" cat-file -e "$object" 2>/dev/null; then
      fail "$label blob is missing from documentation commit: $object"
      return
    fi
    actual=$(git -C "$REPO_ROOT" cat-file blob "$object" | shasum -a 256 | awk '{print $1}')
    [[ "$actual" == "$expected" ]] || fail "$label SHA-256 mismatch"
  }

  check_git_blob_hash "Docs/validation/PASS09_RESULT_2026-08-30.md" "$RESULT_HASH" "Pass 09 result"
  check_git_blob_hash "Docs/validation/PASS09_EVIDENCE_INDEX_2026-08-30.md" "$INDEX_HASH" "Pass 09 evidence index"
  check_git_blob_hash "Docs/validation/PASS09_LIMITATIONS_2026-08-30.md" "$LIMITATIONS_HASH" "Pass 09 limitations"
  check_git_blob_hash "Docs/validation/PASS09_CONTROL_LEDGER_2026-08-30.md" "$LEDGER_HASH" "Pass 09 control ledger"

  if [[ -d "$EVIDENCE_ROOT" ]]; then
    actual=$(hash_file "$EVIDENCE_ROOT/evidence-manifest.json")
    [[ "$actual" == "$EVIDENCE_MANIFEST_HASH" ]] || fail "Pass 09 evidence manifest SHA-256 mismatch"
  else
    fail "Pass 09 evidence root is not an existing directory: $EVIDENCE_ROOT"
  fi
fi

if [[ "$ERRORS" -ne 0 ]]; then
  echo "V14 validation: FAIL ($ERRORS error(s), $NOTES note(s))" >&2
  exit 1
fi

if [[ "$STATE" == "PENDING_INTEGRATION" ]]; then
  echo "V14 validation: PASS_STRUCTURAL / PASS09_IDENTITY_PENDING_INTEGRATION ($NOTES note(s))"
else
  echo "V14 validation: PASS_FINAL ($NOTES note(s))"
fi

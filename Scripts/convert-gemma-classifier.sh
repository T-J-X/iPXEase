#!/bin/zsh
set -euo pipefail

# Converts the pinned Gemma 3 270M checkpoint into the bundled Core ML
# classifier payload (design 13d). Operator-run, like fetch-boot-assets.sh:
# the ~250-300MB .mlmodelc is generated here and NEVER committed. The script,
# its pins, and the emitted model-manifest.json are the tracked provenance.
#
# Prerequisites (operator-side, one-time):
#   1. Accept the Gemma license at https://huggingface.co/google/gemma-3-270m-it
#   2. Export a Hugging Face token with read access to that gated repo:
#        export HF_TOKEN="hf_..."     (the token is never logged or stored)
#
# After the first successful run, back-pin the SHA-256 hashes printed at the
# end of the run into the PINNED_INPUT_SHA256 section below so every later
# run verifies the exact downloaded bytes, not just the byte counts.

project_root="${0:A:h:h}"
runtime_root="$project_root/Resources/App/ThirdParty/gemma-classifier"
work_dir="$(mktemp -d -t pxestudio-gemma-convert)"

cleanup() {
  case "$work_dir" in
    /var/folders/*/T/pxestudio-gemma-convert.*|/tmp/pxestudio-gemma-convert.*)
      /bin/rm -rf -- "$work_dir"
      ;;
    *)
      echo "Refusing to remove unexpected work path: $work_dir" >&2
      ;;
  esac
}
trap cleanup EXIT HUP INT TERM

command -v python3 >/dev/null 2>&1 || { echo "python3 is required." >&2; exit 69; }
command -v xcrun >/dev/null 2>&1 || { echo "xcrun is required." >&2; exit 69; }
[[ -n "${HF_TOKEN:-}" ]] || {
  echo "HF_TOKEN is required. Accept the Gemma license and export a token first." >&2
  exit 64
}
require_file() { [[ -f "$1" ]] || { echo "Required input is missing: $1" >&2; exit 66; }; }
require_file "$project_root/QWEN_DEEPSEEK_R0_RUNBOOK_V7_4/evidence_hashing.py"

MODEL_REPO="google/gemma-3-270m-it"
MODEL_REVISION="ac82b4e820549b854eebf28ce6dedaf9fdfa17b3"
COREMLTOOLS_VERSION="9.0"
SENTENCEPIECE_VERSION="0.2.2"

# Pinned byte counts of the exact revision's inputs (verified before use).
PINNED_INPUT_SIZE_model="536223056"
PINNED_INPUT_SIZE_tokenizer_json="33384570"
PINNED_INPUT_SIZE_tokenizer_model="4689074"
PINNED_INPUT_SIZE_tokenizer_config="1155375"

# SHA-256 of the exact revision's inputs. Populated after the first verified
# run; empty values skip the digest check and verify byte counts only.
PINNED_INPUT_SHA256_model=""
PINNED_INPUT_SHA256_tokenizer_json=""
PINNED_INPUT_SHA256_tokenizer_model=""
PINNED_INPUT_SHA256_tokenizer_config=""

echo "Creating conversion environment..."
python3 -m venv "$work_dir/venv"
"$work_dir/venv/bin/pip" install --quiet --disable-pip-version-check \
  "coremltools==$COREMLTOOLS_VERSION" "sentencepiece==$SENTENCEPIECE_VERSION" "huggingface_hub" "torch" "transformers"

cat > "$work_dir/convert.py" <<'PYTHON'
import hashlib
import json
import os
import pathlib
import subprocess
import sys

import sentencepiece as spm

work_dir = pathlib.Path(sys.argv[1])
project_root = pathlib.Path(sys.argv[2])
repo = sys.argv[3]
revision = sys.argv[4]
pinned_sizes = {
    "model.safetensors": int(sys.argv[5]),
    "tokenizer.json": int(sys.argv[6]),
    "tokenizer.model": int(sys.argv[7]),
    "tokenizer_config.json": int(sys.argv[8]),
}
pinned_hashes = {
    "model.safetensors": sys.argv[9],
    "tokenizer.json": sys.argv[10],
    "tokenizer.model": sys.argv[11],
    "tokenizer_config.json": sys.argv[12],
}

from huggingface_hub import hf_hub_download

inputs_dir = work_dir / "inputs"
inputs_dir.mkdir(parents=True, exist_ok=True)
input_hashes = {}
for filename, expected_size in pinned_sizes.items():
    path = pathlib.Path(
        hf_hub_download(
            repo_id=repo,
            filename=filename,
            revision=revision,
            local_dir=inputs_dir,
            local_dir_use_symlinks=False,
            token=os.environ["HF_TOKEN"],
        )
    )
    actual_size = path.stat().st_size
    if actual_size != expected_size:
        raise SystemExit(
            f"Downloaded byte count mismatch for {filename}: expected {expected_size}, received {actual_size}"
        )
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    expected_digest = pinned_hashes.get(filename) or None
    if expected_digest:
        if digest != expected_digest:
            raise SystemExit(
                f"Downloaded hash mismatch for {filename}: expected {expected_digest}, received {digest}"
            )
    input_hashes[filename] = {"sizeBytes": actual_size, "sha256": digest}

print("Converting with coremltools (float16, stateful)...")
import coremltools as ct

stateful = True
try:
    mlmodel = ct.convert(
        source="huggingface",
        model_name=repo,
        revision=revision,
        dtype="float16",
        state=ct.StateType(),
    )
except TypeError:
    print("state=StateType() is not accepted by this coremltools; converting without state.")
    stateful = False
    mlmodel = ct.convert(
        source="huggingface",
        model_name=repo,
        revision=revision,
        dtype="float16",
    )

print("Palettizing to 4-bit weights...")
mlmodel = ct.optimize.coreml.palettize_weights(mlmodel, nbits=4)

package_path = work_dir / "GemmaClassifier.mlpackage"
mlmodel.save(str(package_path))

compiled_root = work_dir / "compiled"
compiled_root.mkdir(parents=True, exist_ok=True)
subprocess.run(
    ["xcrun", "coremlcompiler", "compile", str(package_path), str(compiled_root)],
    check=True,
)
compiled_path = compiled_root / "GemmaClassifier.mlmodelc"
if not compiled_path.is_dir():
    raise SystemExit("coremlcompiler did not produce GemmaClassifier.mlmodelc")

print("Exporting the tokenizer vocabulary and test vectors...")
processor = spm.SentencePieceProcessor(model_file=str(inputs_dir / "tokenizer.model"))
pieces = [
    {"id": i, "piece": processor.id_to_piece(i), "score": float(processor.get_score(i))}
    for i in range(processor.get_piece_size())
]
vocab = {
    "schemaVersion": 1,
    "unkId": processor.unk_id(),
    "bosId": processor.bos_id(),
    "eosId": processor.eos_id(),
    "pieces": pieces,
}
vocab_path = work_dir / "gemma-vocab.json"
vocab_path.write_text(json.dumps(vocab, separators=(",", ":")), encoding="utf-8")

# ASCII-round-trip vectors only: the Swift tokenizer's normalization contract
# is defined for ASCII input; non-ASCII normalization equivalence is a
# follow-up surface when vectors are checked in the app test suite.
encode_texts = [
    "Ubuntu 24.04.4 LTS",
    "CachyOS v250518",
    "Windows 11 Enterprise",
    "Fedora-Atomic Bazzite",
    "archlinux-2025.06.01-x86_64.iso",
    "EFI/BOOT/BOOTX64.EFI",
    "grub.cfg set timeout=5",
    "Ubuntu  24.04",
    "",
]
vectors = {"schemaVersion": 1, "encode": [], "decode": []}
for text in encode_texts:
    ids = processor.encode(text, out_type=int)
    vectors["encode"].append({"text": text, "ids": ids})
    round_trip = processor.decode(ids)
    if text and round_trip != text:
        raise SystemExit(
            f"SentencePiece did not round-trip the vector text {text!r} (decoded {round_trip!r}); "
            "refusing to emit vectors the Swift tokenizer cannot be checked against."
        )
    vectors["decode"].append({"ids": ids, "text": round_trip})
vectors_path = work_dir / "tokenizer-test-vectors.json"
vectors_path.write_text(json.dumps(vectors, separators=(",", ":")), encoding="utf-8")

sys.path.insert(0, str(project_root / "QWEN_DEEPSEEK_R0_RUNBOOK_V7_4"))
from evidence_hashing import canonical_tree_manifest, sha256_bytes, sha256_file

model_tree_digest = sha256_bytes(canonical_tree_manifest(compiled_path))
manifest = {
    "schemaVersion": 1,
    "components": {
        "classifier": {
            "path": "GemmaClassifier.mlmodelc",
            "treeManifestSHA256": model_tree_digest,
        },
        "vocab": {
            "path": "gemma-vocab.json",
            "sha256": sha256_file(vocab_path),
        },
        "testVectors": {
            "path": "tokenizer-test-vectors.json",
            "sha256": sha256_file(vectors_path),
        },
    },
    "provenance": {
        "source": repo,
        "revision": revision,
        "conversion": {
            "coremltools": sys.argv[13],
            "dtype": "float16",
            "palettization": "4-bit",
            "stateful": stateful,
        },
        "inputs": input_hashes,
    },
}
manifest_path = work_dir / "model-manifest.json"
manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

print(json.dumps(input_hashes, indent=2))
PYTHON

echo "Running the conversion (downloads the pinned checkpoint; this is the slow step)..."
"$work_dir/venv/bin/python" "$work_dir/convert.py" \
  "$work_dir" \
  "$project_root" \
  "$MODEL_REPO" \
  "$MODEL_REVISION" \
  "$PINNED_INPUT_SIZE_model" \
  "$PINNED_INPUT_SIZE_tokenizer_json" \
  "$PINNED_INPUT_SIZE_tokenizer_model" \
  "$PINNED_INPUT_SIZE_tokenizer_config" \
  "$PINNED_INPUT_SHA256_model" \
  "$PINNED_INPUT_SHA256_tokenizer_json" \
  "$PINNED_INPUT_SHA256_tokenizer_model" \
  "$PINNED_INPUT_SHA256_tokenizer_config" \
  "$COREMLTOOLS_VERSION"

compiled_dir="$work_dir/compiled/GemmaClassifier.mlmodelc"
[[ -d "$compiled_dir" ]] || { echo "Compiled model output is missing." >&2; exit 65; }

/bin/mkdir -p "$runtime_root"
/usr/bin/ditto --noextattr "$compiled_dir" "$runtime_root/GemmaClassifier.mlmodelc"
/usr/bin/ditto "$work_dir/gemma-vocab.json" "$runtime_root/gemma-vocab.json"
/usr/bin/ditto "$work_dir/tokenizer-test-vectors.json" "$runtime_root/tokenizer-test-vectors.json"
/usr/bin/ditto "$work_dir/model-manifest.json" "$runtime_root/model-manifest.json"

model_size="$(/usr/bin/du -sk "$runtime_root/GemmaClassifier.mlmodelc" | /usr/bin/awk '{print $1}')"
echo "Bundled classifier payload: $runtime_root"
echo "Model directory size: $((model_size / 1024)) MB (KiB-scale $model_size KiB)"
echo
echo "POST-RUN: back-pin the input SHA-256 values printed above into the"
echo "PINNED_INPUT_SHA256_* variables of this script so later runs verify"
echo "the exact downloaded bytes. The emitted model-manifest.json already"
echo "binds the payload; the Gemma license notice lives in THIRD_PARTY_NOTICES.md."
echo "Before distributing a build that contains the payload, place the official"
echo "Gemma Terms of Use text (https://ai.google.dev/gemma/terms) beside it."

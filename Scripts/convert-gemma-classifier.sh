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

if command -v /Users/terry/.local/bin/python3.11 >/dev/null 2>&1; then
  PYTHON_BIN="/Users/terry/.local/bin/python3.11"
elif command -v python3.11 >/dev/null 2>&1; then
  PYTHON_BIN="python3.11"
elif command -v python3.10 >/dev/null 2>&1; then
  PYTHON_BIN="python3.10"
else
  PYTHON_BIN="python3"
fi

command -v xcrun >/dev/null 2>&1 || { echo "xcrun is required." >&2; exit 69; }
[[ -n "${HF_TOKEN:-}" ]] || {
  echo "HF_TOKEN is required. Accept the Gemma license and export a token first." >&2
  exit 64
}
require_file() { [[ -f "$1" ]] || { echo "Required input is missing: $1" >&2; exit 66; }; }
require_file "$project_root/QWEN_DEEPSEEK_R0_RUNBOOK_V7_4/evidence_hashing.py"

MODEL_REPO="google/gemma-3-270m-it"
MODEL_REVISION="ac82b4e820549b854eebf28ce6dedaf9fdfa17b3"
COREMLTOOLS_VERSION="8.2"
SENTENCEPIECE_VERSION="0.2.2"

echo "Creating conversion environment using $PYTHON_BIN..."
"$PYTHON_BIN" -m venv "$work_dir/venv"
"$work_dir/venv/bin/pip" install --quiet --disable-pip-version-check \
  "coremltools==$COREMLTOOLS_VERSION" "sentencepiece==$SENTENCEPIECE_VERSION" \
  "huggingface_hub" "torch" "transformers"

cat > "$work_dir/convert.py" <<'PYTHON'
import hashlib
import json
import os
import pathlib
import subprocess
import sys

import sentencepiece as spm
import numpy as np
from huggingface_hub import hf_hub_download

work_dir = pathlib.Path(sys.argv[1])
project_root = pathlib.Path(sys.argv[2])
repo = sys.argv[3]
revision = sys.argv[4]
coremltools_version = sys.argv[5]

required_files = [
    "model.safetensors",
    "config.json",
    "generation_config.json",
    "special_tokens_map.json",
    "tokenizer.json",
    "tokenizer.model",
    "tokenizer_config.json",
]

inputs_dir = work_dir / "inputs"
inputs_dir.mkdir(parents=True, exist_ok=True)
input_hashes = {}

print("Downloading checkpoint files from Hugging Face...")
for filename in required_files:
    path = pathlib.Path(
        hf_hub_download(
            repo_id=repo,
            filename=filename,
            revision=revision,
            local_dir=inputs_dir,
            token=os.environ["HF_TOKEN"],
        )
    )
    actual_size = path.stat().st_size
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    input_hashes[filename] = {"sizeBytes": actual_size, "sha256": digest}

print("Loading model with transformers...")
import torch
import transformers
import coremltools as ct
import coremltools.optimize.coreml as cto

model = transformers.AutoModelForCausalLM.from_pretrained(
    str(inputs_dir),
    torch_dtype=torch.float16,
    low_cpu_mem_usage=True,
    attn_implementation="eager",
)
model.eval()

class GemmaModelWrapper(torch.nn.Module):
    def __init__(self, inner):
        super().__init__()
        self.inner = inner

    def forward(self, inputIds):
        seq_len = inputIds.shape[-1]
        position_ids = torch.arange(seq_len, dtype=torch.long, device=inputIds.device).unsqueeze(0)
        out = self.inner(input_ids=inputIds, position_ids=position_ids, use_cache=False)
        return out.logits

wrapper = GemmaModelWrapper(model).eval()
example_input = torch.tensor([[2, 100]], dtype=torch.int32)
traced = torch.jit.trace(wrapper, example_input)

print("Converting with coremltools (float16)...")
from coremltools.converters.mil.frontend.torch.ops import register_torch_op, _get_inputs
from coremltools.converters.mil.mil import Builder as mb

@register_torch_op
def diff(context, node):
    inputs = _get_inputs(context, node)
    x = inputs[0]
    dim = inputs[2].val if len(inputs) > 2 and inputs[2].val is not None else -1
    rank = len(x.shape)
    if dim < 0:
        dim += rank

    begin1 = [0] * rank
    begin1[dim] = 1
    end1 = [0] * rank
    end_mask1 = [True] * rank

    begin0 = [0] * rank
    end0 = [0] * rank
    end0[dim] = -1
    end_mask0 = [True] * rank
    end_mask0[dim] = False

    s1 = mb.slice_by_index(x=x, begin=begin1, end=end1, end_mask=end_mask1)
    s0 = mb.slice_by_index(x=x, begin=begin0, end=end0, end_mask=end_mask0)
    res = mb.sub(x=s1, y=s0, name=node.name)
    context.add(res)

@register_torch_op
def new_ones(context, node):
    inputs = _get_inputs(context, node)
    shape = inputs[1]
    if isinstance(shape, list):
        shape = mb.concat(values=shape, axis=0)
    shape_cast = mb.cast(x=shape, dtype="int32")
    context.add(mb.fill(shape=shape_cast, value=1.0, name=node.name))

def my_and(context, node):
    inputs = _get_inputs(context, node)
    x = mb.cast(x=inputs[0], dtype="bool")
    y = mb.cast(x=inputs[1], dtype="bool")
    context.add(mb.logical_and(x=x, y=y, name=node.name))

def my_or(context, node):
    inputs = _get_inputs(context, node)
    x = mb.cast(x=inputs[0], dtype="bool")
    y = mb.cast(x=inputs[1], dtype="bool")
    context.add(mb.logical_or(x=x, y=y, name=node.name))

from coremltools.converters.mil.frontend.torch.torch_op_registry import _TORCH_OPS_REGISTRY
_TORCH_OPS_REGISTRY["and"] = my_and
_TORCH_OPS_REGISTRY["__and__"] = my_and
_TORCH_OPS_REGISTRY["bitwise_and"] = my_and
_TORCH_OPS_REGISTRY["or"] = my_or
_TORCH_OPS_REGISTRY["__or__"] = my_or
_TORCH_OPS_REGISTRY["bitwise_or"] = my_or

def _fold_scalar_cast(context, node, python_dtype, mil_dtype):
    # Traced int()/float()/bool() can land on 1-element constants; numpy 2 rejects
    # int(np.array([...])) for ndim > 0, so fold such constants to their scalar.
    inputs = _get_inputs(context, node)
    x = inputs[0]
    if x.val is not None:
        arr = np.asarray(x.val)
        scalar = arr.item() if arr.ndim == 0 else arr.reshape(-1)[0].item()
        context.add(mb.const(val=python_dtype(scalar), name=node.name))
    else:
        context.add(mb.cast(x=x, dtype=mil_dtype, name=node.name))

def my_int(context, node):
    _fold_scalar_cast(context, node, int, "int32")

def my_float(context, node):
    _fold_scalar_cast(context, node, float, "fp32")

def my_bool(context, node):
    _fold_scalar_cast(context, node, bool, "bool")

_TORCH_OPS_REGISTRY["int"] = my_int
_TORCH_OPS_REGISTRY["float"] = my_float
_TORCH_OPS_REGISTRY["bool"] = my_bool

input_type = ct.TensorType(
    name="inputIds",
    shape=(1, ct.RangeDim(1, 1024, default=64)),
    dtype=np.int32,
)
mlmodel = ct.convert(
    traced,
    inputs=[input_type],
    outputs=[ct.TensorType(name="logits")],
    minimum_deployment_target=ct.target.macOS14,
    compute_precision=ct.precision.FLOAT16,
)

print("Palettizing to 4-bit weights...")
config = cto.OptimizationConfig(
    global_config=cto.OpPalettizerConfig(mode="uniform", nbits=4)
)
mlmodel = cto.palettize_weights(mlmodel, config)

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

print("Exporting tokenizer vocabulary and test vectors...")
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
            "coremltools": coremltools_version,
            "dtype": "float16",
            "palettization": "4-bit",
        },
        "inputs": input_hashes,
    },
}
manifest_path = work_dir / "model-manifest.json"
manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

print("Conversion and packaging complete!")
PYTHON

echo "Running the conversion (this is the slow step)..."
"$work_dir/venv/bin/python" "$work_dir/convert.py" \
  "$work_dir" \
  "$project_root" \
  "$MODEL_REPO" \
  "$MODEL_REVISION" \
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
echo "Gemma 3 270M Core ML model is ready!"

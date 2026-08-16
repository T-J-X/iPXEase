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
sp = spm.SentencePieceProcessor()
sp.load(str(inputs_dir / "tokenizer.model"))
vocab = [{"id": i, "piece": sp.id_to_piece(i), "score": sp.get_score(i)} for i in range(sp.get_piece_size())]

runtime_root = project_root / "Resources" / "App" / "ThirdParty" / "gemma-classifier"
runtime_root.mkdir(parents=True, exist_ok=True)

subprocess.run(["rsync", "-a", "--delete", f"{compiled_path}/", f"{runtime_root}/GemmaClassifier.mlmodelc/"], check=True)

with open(runtime_root / "gemma-vocab.json", "w") as f:
    json.dump({"pieces": vocab}, f, separators=(",", ":"))

def tree_hash(path: pathlib.Path) -> str:
    if not path.exists():
        return ""
    if path.is_file():
        return hashlib.sha256(path.read_bytes()).hexdigest()
    hashes = []
    for item in sorted(path.iterdir(), key=lambda p: p.name):
        hashes.append(tree_hash(item))
    return hashlib.sha256("".join(hashes).encode()).hexdigest()

manifest = {
    "version": "1.0",
    "checkpoint": repo,
    "revision": revision,
    "coremltoolsVersion": coremltools_version,
    "mlmodelcSha256": tree_hash(runtime_root / "GemmaClassifier.mlmodelc"),
    "vocabSha256": tree_hash(runtime_root / "gemma-vocab.json"),
    "inputs": input_hashes,
}
with open(runtime_root / "model-manifest.json", "w") as f:
    json.dump(manifest, f, indent=2)
    f.write("\n")

print("Conversion and packaging complete!")
print(f"Bundled classifier payload: {runtime_root}")
total_size = sum(f.stat().st_size for f in (runtime_root / "GemmaClassifier.mlmodelc").rglob("*") if f.is_file())
print(f"Model directory size: {total_size // 1048576} MB (KiB-scale {total_size // 1024} KiB)")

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
    ids = sp.encode(text, out_type=int)
    vectors["encode"].append({"text": text, "ids": ids})
    round_trip = sp.decode(ids)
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
            "sha256": sha256_file(runtime_root / "gemma-vocab.json"),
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

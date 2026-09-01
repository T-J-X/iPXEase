import hashlib
import importlib.metadata
import json
import os
import pathlib
import stat
import subprocess
import sys

import sentencepiece as spm
import numpy as np
from huggingface_hub import hf_hub_download


HASH_CHUNK_SIZE = 1024 * 1024


def sha256_file(path):
    digest = hashlib.sha256()
    with pathlib.Path(path).open("rb") as handle:
        for chunk in iter(lambda: handle.read(HASH_CHUNK_SIZE), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _safe_tree_field(value, description):
    if any(character in value for character in ("\t", "\r", "\n")):
        raise RuntimeError(f"{description} cannot be represented canonically")
    return value


def canonical_tree_manifest(root):
    root = pathlib.Path(root)
    if root.is_symlink() or not root.is_dir():
        raise RuntimeError("the classifier tree must be a real directory")
    rows = []
    for current, directory_names, file_names in os.walk(
        root, topdown=True, followlinks=False
    ):
        current_path = pathlib.Path(current)
        real_directories = []
        for name in sorted(directory_names):
            path = current_path / name
            relative = _safe_tree_field(path.relative_to(root).as_posix(), "relative path")
            entry = path.lstat()
            if stat.S_ISLNK(entry.st_mode):
                target = _safe_tree_field(os.readlink(path), "symbolic-link target")
                rows.append(f"SYMLINK\t{relative}\t{target}\n")
            elif stat.S_ISDIR(entry.st_mode):
                rows.append(f"DIR\t{relative}/\n")
                real_directories.append(name)
            else:
                raise RuntimeError(f"unsupported classifier directory entry: {path}")
        directory_names[:] = real_directories
        for name in sorted(file_names):
            path = current_path / name
            relative = _safe_tree_field(path.relative_to(root).as_posix(), "relative path")
            entry = path.lstat()
            if stat.S_ISLNK(entry.st_mode):
                target = _safe_tree_field(os.readlink(path), "symbolic-link target")
                rows.append(f"SYMLINK\t{relative}\t{target}\n")
            elif stat.S_ISREG(entry.st_mode):
                rows.append(
                    f"FILE\t{relative}\t{entry.st_size}\t{sha256_file(path)}\n"
                )
            else:
                raise RuntimeError(f"unsupported classifier file entry: {path}")
    rows.sort(key=lambda row: row.rstrip("\n").split("\t")[1].encode("utf-8"))
    return "".join(rows).encode("utf-8")


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()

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
    digest = sha256_file(path)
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

minimum_sequence_length = 1
maximum_sequence_length = 1024
input_type = ct.TensorType(
    name="inputIds",
    shape=(1, ct.RangeDim(minimum_sequence_length, maximum_sequence_length, default=64)),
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

mil_hardening_script = project_root / "Scripts" / "gemma-mil-broadcast-hardening.py"
if not mil_hardening_script.is_file():
    raise SystemExit("The fail-closed Gemma MIL broadcast hardening script is missing")
print("Hardening the Core ML 8.2 dynamic-expand broadcast...")
subprocess.run(
    [sys.executable, str(mil_hardening_script), str(compiled_path / "model.mil")],
    check=True,
)

print("Running compiled first-token qualification probe...")
try:
    compiled_model = ct.models.CompiledMLModel(
        str(compiled_path),
        compute_units=ct.ComputeUnit.CPU_ONLY,
    )
    smoke_input = np.asarray([[2, 100]], dtype=np.int32)
    smoke_output = compiled_model.predict({"inputIds": smoke_input})
    smoke_logits = np.asarray(smoke_output["logits"])
except Exception as error:
    raise SystemExit(
        "The compiled Gemma model failed its first-token prediction probe; "
        "refusing to package an unloadable runtime payload"
    ) from error
expected_smoke_shape = (1, smoke_input.shape[1], int(model.config.vocab_size))
if smoke_logits.shape != expected_smoke_shape or not np.isfinite(smoke_logits).all():
    raise SystemExit(
        "The compiled Gemma model emitted invalid smoke-probe logits; refusing to package it"
    )
del compiled_model, smoke_output, smoke_logits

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

# Bind the exact instruction-turn framing used by the pinned Gemma 3 IT
# tokenizer. The runtime consumes these token ids directly because its
# first-party SentencePiece implementation intentionally does not synthesize
# chat templates or special-token policy.
chat_tokenizer = transformers.AutoTokenizer.from_pretrained(
    str(inputs_dir),
    local_files_only=True,
)
chat_probe = "{}"
probe_ids = chat_tokenizer.encode(chat_probe, add_special_tokens=False)
framed_probe_ids = chat_tokenizer.apply_chat_template(
    [{"role": "user", "content": chat_probe}],
    tokenize=True,
    add_generation_prompt=True,
)
matches = [
    index
    for index in range(len(framed_probe_ids) - len(probe_ids) + 1)
    if framed_probe_ids[index : index + len(probe_ids)] == probe_ids
]
if len(matches) != 1:
    raise SystemExit("Could not isolate the Gemma chat-template content boundary")
probe_start = matches[0]
prompt_prefix_ids = framed_probe_ids[:probe_start]
prompt_suffix_ids = framed_probe_ids[probe_start + len(probe_ids) :]
expected_prefix_ids = [processor.bos_id(), 105, 2364, 107]
expected_suffix_ids = [106, 107, 105, 4368, 107]
if prompt_prefix_ids != expected_prefix_ids or prompt_suffix_ids != expected_suffix_ids:
    raise SystemExit(
        "Pinned Gemma 3 IT chat-template framing drifted; refusing to emit an unreviewed runtime ABI"
    )
generation_config = json.loads((inputs_dir / "generation_config.json").read_text(encoding="utf-8"))
raw_stop_ids = generation_config.get("eos_token_id", processor.eos_id())
stop_token_ids = raw_stop_ids if isinstance(raw_stop_ids, list) else [raw_stop_ids]
if set(stop_token_ids) != {processor.eos_id(), 106}:
    raise SystemExit(
        "Pinned Gemma stop-token policy drifted; refusing to emit an unreviewed runtime ABI"
    )
prompt_framing = {
    "format": "gemma3InstructionTurn",
    "prefixTokenIDs": prompt_prefix_ids,
    "suffixTokenIDs": prompt_suffix_ids,
    "stopTokenIDs": stop_token_ids,
}
vectors["chatTemplate"] = {
    **prompt_framing,
    "probeText": chat_probe,
    "probeTokenIDs": framed_probe_ids,
}
vectors_path = work_dir / "tokenizer-test-vectors.json"
vectors_path.write_text(json.dumps(vectors, separators=(",", ":")) + "\n", encoding="utf-8")

model_tree_digest = sha256_bytes(canonical_tree_manifest(compiled_path))
manifest = {
    "schemaVersion": 2,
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
    "runtime": {
        "generationMode": "statelessFullPrefix",
        "inputFeatureName": "inputIds",
        "outputFeatureName": "logits",
        "inputDataType": "int32",
        "outputDataType": "float16",
        "minimumSequenceLength": minimum_sequence_length,
        "maximumSequenceLength": maximum_sequence_length,
        "logitsVocabularySize": processor.get_piece_size(),
        "promptFraming": prompt_framing,
    },
    "provenance": {
        "source": repo,
        "revision": revision,
        "conversion": {
            "coremltools": coremltools_version,
            "torch": torch.__version__,
            "transformers": transformers.__version__,
            "sentencepiece": importlib.metadata.version("sentencepiece"),
            "dtype": "float16",
            "palettization": "4-bit",
            "milBroadcastHardening": {
                "revision": "negative-one-expand-sentinel-v1",
                "scriptSHA256": hashlib.sha256(mil_hardening_script.read_bytes()).hexdigest(),
            },
        },
        "inputs": input_hashes,
    },
}
manifest_path = work_dir / "model-manifest.json"
manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

print("Conversion and packaging complete!")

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
require_file "$project_root/Resources/App/ThirdParty/gemma-NOTICE.txt"
require_file "$project_root/Resources/App/ThirdParty/licenses/gemma-TERMS-OF-USE.txt"
require_file "$project_root/Resources/App/ThirdParty/licenses/gemma-PROHIBITED-USE-POLICY.txt"

MODEL_REPO="google/gemma-3-270m-it"
MODEL_REVISION="ac82b4e820549b854eebf28ce6dedaf9fdfa17b3"
COREMLTOOLS_VERSION="8.2"
SENTENCEPIECE_VERSION="0.2.2"

echo "Creating conversion environment using $PYTHON_BIN..."
"$PYTHON_BIN" -m venv "$work_dir/venv"
"$work_dir/venv/bin/pip" install --quiet --disable-pip-version-check \
  "coremltools==$COREMLTOOLS_VERSION" "sentencepiece==$SENTENCEPIECE_VERSION" \
  "huggingface_hub" "torch" "transformers"

echo "Running the conversion (this is the slow step)..."
"$work_dir/venv/bin/python" "$project_root/Scripts/gemma-coreml-converter.py" \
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

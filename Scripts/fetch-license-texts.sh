#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
runtime_root="$project_root/Resources/App/ThirdParty"
license_root="$runtime_root/licenses"
work_dir="$(mktemp -d -t pxestudio-licenses)"
llama_revision="7fe450e19305b828c199d602c23a8337aaa1f03b"
llama_source_base="https://raw.githubusercontent.com/ggml-org/llama.cpp/$llama_revision"
qwen_revision="90862c4b9d2787eaed51d12237eafdfe7c5f6077"

cleanup() {
  case "$work_dir" in
    /var/folders/*/T/pxestudio-licenses.*|/tmp/pxestudio-licenses.*)
      /bin/rm -rf -- "$work_dir"
      ;;
    *)
      echo "Refusing to remove unexpected work path: $work_dir" >&2
      ;;
  esac
}
trap cleanup EXIT HUP INT TERM

verify_sha256() {
  local file="$1"
  local expected="$2"
  local actual
  actual="$(/usr/bin/shasum -a 256 "$file" | /usr/bin/awk '{print $1}')"
  if [[ "$actual" != "$expected" ]]; then
    echo "Hash mismatch for $file: expected $expected, received $actual" >&2
    exit 65
  fi
}

download() {
  /usr/bin/curl --fail --location --silent --show-error "$1" --output "$2"
}

fetch_license_comment() {
  local source_path="$1"
  local destination_name="$2"
  local source_sha256="$3"
  local marker="$4"
  local source_file="$work_dir/$destination_name.source"

  download "$llama_source_base/$source_path" "$source_file"
  verify_sha256 "$source_file" "$source_sha256"
  # Preserve the complete upstream license comment byte-for-byte, including
  # both alternatives where offered. Only add a final LF after its terminator.
  /usr/bin/python3 - "$source_file" "$work_dir/$destination_name" "$marker" <<'PY'
from pathlib import Path
import sys

source = Path(sys.argv[1]).read_bytes()
marker = sys.argv[3].encode("utf-8")
if source.count(marker) != 1:
    raise SystemExit("Expected exactly one upstream license marker")
anchor = source.index(marker)
start = source.rfind(b"/*", 0, anchor)
end = source.find(b"*/", anchor)
if start < 0 or end < 0 or source.find(b"*/", start, anchor) != -1:
    raise SystemExit("Upstream license marker is not inside a complete comment")
Path(sys.argv[2]).write_bytes(source[start:end + 2] + b"\n")
PY
}

extract_devsite_article() {
  local source_html="$1"
  local destination="$2"
  local title="$3"
  local canonical_url="$4"
  local article_html="$work_dir/${destination:t}.article.html"

  /usr/bin/awk '
    /<div class="devsite-article-body/ { inside = 1 }
    inside { print }
    inside && /<\/div>/ { exit }
  ' "$source_html" > "$article_html"
  {
    print -r -- "$title"
    print -r -- "Canonical source: $canonical_url"
    print
    /usr/bin/textutil -convert txt -stdout "$article_html"
  } > "$destination"
}

dnsmasq_archive="$work_dir/dnsmasq-2.93.tar.gz"
download "https://thekelleys.org.uk/dnsmasq/dnsmasq-2.93.tar.gz" "$dnsmasq_archive"
verify_sha256 "$dnsmasq_archive" "cc967771abdafeb43d10db18932d6b59fd4bed2c69c22acf8cb96aff6920d55f"
/usr/bin/tar -xzf "$dnsmasq_archive" -C "$work_dir"
/usr/bin/ditto "$work_dir/dnsmasq-2.93/COPYING" "$work_dir/dnsmasq-COPYING"
/usr/bin/ditto "$work_dir/dnsmasq-2.93/COPYING-v3" "$work_dir/dnsmasq-COPYING-v3"

download "https://raw.githubusercontent.com/ipxe/ipxe/v2.0.0/COPYING.GPLv2" "$work_dir/ipxe-COPYING.GPLv2"
download "https://raw.githubusercontent.com/ipxe/wimboot/v2.9.0/LICENSE.txt" "$work_dir/wimboot-LICENSE.raw"
download "https://raw.githubusercontent.com/apple/swift-nio/2.101.3/LICENSE.txt" "$work_dir/swift-nio-LICENSE.txt"
download "https://raw.githubusercontent.com/apple/swift-nio/2.101.3/NOTICE.txt" "$work_dir/swift-nio-NOTICE.txt"
download "https://raw.githubusercontent.com/apple/swift-nio/2.101.3/Sources/CNIOLLHTTP/LICENSE" "$work_dir/swift-nio-llhttp-LICENSE"
download "https://raw.githubusercontent.com/apple/swift-atomics/1.3.1/LICENSE.txt" "$work_dir/swift-atomics-LICENSE.txt"
download "https://raw.githubusercontent.com/apple/swift-collections/1.6.0/LICENSE.txt" "$work_dir/swift-collections-LICENSE.txt"
download "https://raw.githubusercontent.com/apple/swift-system/1.7.5/LICENSE.txt" "$work_dir/swift-system-LICENSE.txt"
download "https://raw.githubusercontent.com/sparkle-project/Sparkle/2.9.5/LICENSE" "$work_dir/sparkle-LICENSE"
download "https://raw.githubusercontent.com/sparkle-project/Sparkle/2.9.5/Vendor/ed25519-sparkle/alterations.txt" "$work_dir/sparkle-ed25519-ALTERATIONS.txt"
download "$llama_source_base/LICENSE" "$work_dir/llama-b11146-LICENSE"
download "$llama_source_base/vendor/hash/xxhash/LICENSE" "$work_dir/llama-b11146-xxhash-LICENSE"
download "$llama_source_base/vendor/hash/sha256/LICENSE" "$work_dir/llama-b11146-sha256-LICENSE"
download "$llama_source_base/vendor/hash/rotate-bits/LICENSE.md" "$work_dir/llama-b11146-rotate-bits-LICENSE.md"
download "https://huggingface.co/Qwen/Qwen3-1.7B-GGUF/resolve/$qwen_revision/LICENSE" "$work_dir/qwen3-1.7b-gguf-LICENSE"
fetch_license_comment "vendor/miniaudio/miniaudio.h" "llama-b11146-miniaudio-LICENSE.txt" \
  "ac7af4de748b7e26b777f37e01cee313a308a7296a3eb080e2906b320cc55c89" \
  "This software is available as a choice of the following licenses."
fetch_license_comment "vendor/stb/stb_image.h" "llama-b11146-stb-image-LICENSE.txt" \
  "594c2fe35d49488b4382dbfaec8f98366defca819d916ac95becf3e75f4200b3" \
  "This software is available under 2 licenses -- choose whichever you prefer."
fetch_license_comment "vendor/sheredom/subprocess.h" "llama-b11146-sheredom-subprocess-LICENSE.txt" \
  "ddec448cb93c2a5096f914a5b796f707dcf0a9e91591ca13000d210200160cb1" \
  "This is free and unencumbered software released into the public domain."
fetch_license_comment "vendor/hash/sha1/sha1.c" "llama-b11146-sha1-NOTICE.txt" \
  "6de78afb7c2e54ccbd742c0307015db4dceaa64d85533709f99de05074d639e4" \
  "SHA-1 in C"
download "https://ai.google.dev/gemma/terms" "$work_dir/gemma-terms.html"
download "https://ai.google.dev/gemma/prohibited_use_policy" "$work_dir/gemma-policy.html"

extract_devsite_article \
  "$work_dir/gemma-terms.html" \
  "$work_dir/gemma-TERMS-OF-USE.txt" \
  "Gemma Terms of Use" \
  "https://ai.google.dev/gemma/terms"
extract_devsite_article \
  "$work_dir/gemma-policy.html" \
  "$work_dir/gemma-PROHIBITED-USE-POLICY.txt" \
  "Gemma Prohibited Use Policy" \
  "https://ai.google.dev/gemma/prohibited_use_policy"

cat > "$work_dir/gemma-NOTICE.txt" <<'EOF'
Gemma is provided under and subject to the Gemma Terms of Use found at ai.google.dev/gemma/terms

Modification notice: PXEase includes a modified Gemma 3 270M Model Derivative. The original checkpoint weights were converted to a Core ML model, represented in float16, and weight-palettized to 4 bits for bounded on-device failure classification. Exact source revision, conversion versions, input hashes, and output tree hash are recorded in gemma-classifier/model-manifest.json.
EOF

# wimboot's repository stores CRLF line endings. The distributed copy uses LF
# so every packaged text file is deterministic across checkout settings.
/usr/bin/tr -d '\r' < "$work_dir/wimboot-LICENSE.raw" > "$work_dir/wimboot-LICENSE.txt"

verify_sha256 "$work_dir/dnsmasq-COPYING" "8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643"
verify_sha256 "$work_dir/dnsmasq-COPYING-v3" "8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903"
verify_sha256 "$work_dir/ipxe-COPYING.GPLv2" "8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643"
verify_sha256 "$work_dir/wimboot-LICENSE.txt" "8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643"
verify_sha256 "$work_dir/swift-nio-LICENSE.txt" "cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30"
verify_sha256 "$work_dir/swift-nio-NOTICE.txt" "d25ed2452b3476c342082d11e4e8bf5459174d2836124f842b499850bcebc50e"
verify_sha256 "$work_dir/swift-nio-llhttp-LICENSE" "ebca854e0134cd256d673627c20499f42577eb74bacf08b9f25b626a73c91277"
verify_sha256 "$work_dir/swift-atomics-LICENSE.txt" "770af8291f708538d8ff885a0bbc4e045cd700531741c4f99528d435c14d7f55"
verify_sha256 "$work_dir/swift-collections-LICENSE.txt" "770af8291f708538d8ff885a0bbc4e045cd700531741c4f99528d435c14d7f55"
verify_sha256 "$work_dir/swift-system-LICENSE.txt" "2245a990b635558be210fb3eb4f8a6f7a49aebc0fefbf5859146a65ddc7ddcf3"
verify_sha256 "$work_dir/sparkle-LICENSE" "389a4e4e9a32f059775b13a06e25a591445ba229d2838d26dd3e7c0c45127cfe"
verify_sha256 "$work_dir/sparkle-ed25519-ALTERATIONS.txt" "ae2da6addece20761062fff5e38d85c1c3a7ac46f7d48a59f324cdf7761af0e2"
verify_sha256 "$work_dir/llama-b11146-LICENSE" "94f29bbed6a22c35b992c5c6ebf0e7c92f13b836b90f36f461c9cf2f0f1d010d"
verify_sha256 "$work_dir/llama-b11146-miniaudio-LICENSE.txt" "3a0fd41237bf8341d1e4cdd89a52ff4a96228c4fad26e272840ed0ee03efcaf7"
verify_sha256 "$work_dir/llama-b11146-stb-image-LICENSE.txt" "7587efcca32db8f95bf5860dea6dfa4be410ee723e1964db3689c8ddf2a2e4a9"
verify_sha256 "$work_dir/llama-b11146-sheredom-subprocess-LICENSE.txt" "931b83928546167e6734ecb409f5d3094415f4c2ff69335980bd144d72b7d425"
verify_sha256 "$work_dir/llama-b11146-xxhash-LICENSE" "6ffedbc0f7878612d2b23589f1ff2ab15633e1df7963a5d9fc750ec5500c7e7a"
verify_sha256 "$work_dir/llama-b11146-sha1-NOTICE.txt" "77bc62a94fcec83aed989da4ab0970816a8dd748a5500f2fb069cd109a73f42d"
verify_sha256 "$work_dir/llama-b11146-sha256-LICENSE" "b81d0022ca6367918c67b57e9647d3513ee58809fd4b0ef0b3492f1356bced25"
verify_sha256 "$work_dir/llama-b11146-rotate-bits-LICENSE.md" "ca0b44aec101afb6b46f4c39b23369fa06a64fb9c0add37c2689d702156fee55"
verify_sha256 "$work_dir/qwen3-1.7b-gguf-LICENSE" "5de36594c10839788a8c589443a8ef9d8b8d17c65a1b5807206ae037fc36c6bd"
verify_sha256 "$work_dir/gemma-TERMS-OF-USE.txt" "7d8fa6db8313d158655022344db62f373e3bd13d733e90ceade7dee2d9653bcc"
verify_sha256 "$work_dir/gemma-PROHIBITED-USE-POLICY.txt" "d1f546d3fe5b535f72de2b6f9b62be3eb09b8d9160867f858bb28daaa9dc9f5c"
verify_sha256 "$work_dir/gemma-NOTICE.txt" "9351bc6b9e32954dc31e19f2f64aaefd2f2e3218b847803b63bea48043ee819c"

/bin/mkdir -p "$license_root"
for name in \
  dnsmasq-COPYING \
  dnsmasq-COPYING-v3 \
  gemma-PROHIBITED-USE-POLICY.txt \
  gemma-TERMS-OF-USE.txt \
  llama-b11146-LICENSE \
  llama-b11146-miniaudio-LICENSE.txt \
  llama-b11146-stb-image-LICENSE.txt \
  llama-b11146-sheredom-subprocess-LICENSE.txt \
  llama-b11146-xxhash-LICENSE \
  llama-b11146-sha1-NOTICE.txt \
  llama-b11146-sha256-LICENSE \
  llama-b11146-rotate-bits-LICENSE.md \
  qwen3-1.7b-gguf-LICENSE \
  ipxe-COPYING.GPLv2 \
  wimboot-LICENSE.txt \
  swift-atomics-LICENSE.txt \
  swift-collections-LICENSE.txt \
  swift-nio-LICENSE.txt \
  swift-nio-NOTICE.txt \
  swift-nio-llhttp-LICENSE \
  swift-system-LICENSE.txt \
  sparkle-ed25519-ALTERATIONS.txt \
  sparkle-LICENSE; do
  /usr/bin/ditto "$work_dir/$name" "$license_root/$name"
done
/usr/bin/ditto "$work_dir/gemma-NOTICE.txt" "$runtime_root/gemma-NOTICE.txt"

echo "Verified and installed pinned third-party license texts."

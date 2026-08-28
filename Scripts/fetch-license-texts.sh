#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
runtime_root="$project_root/Resources/App/ThirdParty"
license_root="$runtime_root/licenses"
work_dir="$(mktemp -d -t pxestudio-licenses)"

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
verify_sha256 "$work_dir/gemma-TERMS-OF-USE.txt" "7d8fa6db8313d158655022344db62f373e3bd13d733e90ceade7dee2d9653bcc"
verify_sha256 "$work_dir/gemma-PROHIBITED-USE-POLICY.txt" "d1f546d3fe5b535f72de2b6f9b62be3eb09b8d9160867f858bb28daaa9dc9f5c"
verify_sha256 "$work_dir/gemma-NOTICE.txt" "9351bc6b9e32954dc31e19f2f64aaefd2f2e3218b847803b63bea48043ee819c"

/bin/mkdir -p "$license_root"
for name in \
  dnsmasq-COPYING \
  dnsmasq-COPYING-v3 \
  gemma-PROHIBITED-USE-POLICY.txt \
  gemma-TERMS-OF-USE.txt \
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

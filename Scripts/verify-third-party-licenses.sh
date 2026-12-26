#!/bin/zsh

set -euo pipefail

if (( $# != 1 )); then
  print -u2 -- "usage: $0 /path/to/ThirdParty"
  exit 64
fi

# :A would follow the very symlink this check must reject.
third_party_root="${1:a}"
if [[ ! -d "$third_party_root" || -L "$third_party_root" ]]; then
  print -u2 -- "Third-party resource root is missing or symbolic: $third_party_root"
  exit 66
fi
if [[ ! -d "$third_party_root/licenses" || -L "$third_party_root/licenses" ]]; then
  print -u2 -- "Third-party license directory is missing or symbolic: $third_party_root/licenses"
  exit 66
fi

verify_hash() {
  local relative_path="$1"
  local expected="$2"
  local candidate="$third_party_root/$relative_path"
  local observed

  case "$relative_path" in
    /*|*..*)
      print -u2 -- "Unsafe third-party license path: $relative_path"
      exit 65
      ;;
  esac
  if [[ ! -f "$candidate" || -L "$candidate" ]]; then
    print -u2 -- "Third-party license file is missing or symbolic: $candidate"
    exit 66
  fi
  observed="$(/usr/bin/shasum -a 256 "$candidate" | /usr/bin/awk '{print $1}')"
  if [[ "$observed" != "$expected" ]]; then
    print -u2 -- "Third-party license SHA-256 mismatch: $relative_path"
    print -u2 -- "  expected: $expected"
    print -u2 -- "  observed: $observed"
    exit 65
  fi
}

verify_hash "gemma-NOTICE.txt" "9351bc6b9e32954dc31e19f2f64aaefd2f2e3218b847803b63bea48043ee819c"
verify_hash "licenses/dnsmasq-COPYING" "8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643"
verify_hash "licenses/dnsmasq-COPYING-v3" "8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903"
verify_hash "licenses/gemma-PROHIBITED-USE-POLICY.txt" "d1f546d3fe5b535f72de2b6f9b62be3eb09b8d9160867f858bb28daaa9dc9f5c"
verify_hash "licenses/gemma-TERMS-OF-USE.txt" "7d8fa6db8313d158655022344db62f373e3bd13d733e90ceade7dee2d9653bcc"
verify_hash "licenses/ipxe-COPYING.GPLv2" "8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643"
verify_hash "licenses/llama-b11146-LICENSE" "94f29bbed6a22c35b992c5c6ebf0e7c92f13b836b90f36f461c9cf2f0f1d010d"
verify_hash "licenses/llama-b11146-miniaudio-LICENSE.txt" "3a0fd41237bf8341d1e4cdd89a52ff4a96228c4fad26e272840ed0ee03efcaf7"
verify_hash "licenses/llama-b11146-stb-image-LICENSE.txt" "7587efcca32db8f95bf5860dea6dfa4be410ee723e1964db3689c8ddf2a2e4a9"
verify_hash "licenses/llama-b11146-sheredom-subprocess-LICENSE.txt" "931b83928546167e6734ecb409f5d3094415f4c2ff69335980bd144d72b7d425"
verify_hash "licenses/llama-b11146-xxhash-LICENSE" "6ffedbc0f7878612d2b23589f1ff2ab15633e1df7963a5d9fc750ec5500c7e7a"
verify_hash "licenses/llama-b11146-sha1-NOTICE.txt" "77bc62a94fcec83aed989da4ab0970816a8dd748a5500f2fb069cd109a73f42d"
verify_hash "licenses/llama-b11146-sha256-LICENSE" "b81d0022ca6367918c67b57e9647d3513ee58809fd4b0ef0b3492f1356bced25"
verify_hash "licenses/llama-b11146-rotate-bits-LICENSE.md" "ca0b44aec101afb6b46f4c39b23369fa06a64fb9c0add37c2689d702156fee55"
verify_hash "licenses/qwen3-1.7b-gguf-LICENSE" "5de36594c10839788a8c589443a8ef9d8b8d17c65a1b5807206ae037fc36c6bd"
verify_hash "licenses/mingw-w64-14.0.0-COPYING" "99a69660981156c21336fdb5661f89341b013c94e4bf9e1c7467b4745718397f"
verify_hash "licenses/rust-1.96.1-COPYRIGHT-library.html" "78c163fcec50e64bfd85fedb850c273595602fafa2b41f30f75d4e410b80ee83"
verify_hash "licenses/sparkle-ed25519-ALTERATIONS.txt" "ae2da6addece20761062fff5e38d85c1c3a7ac46f7d48a59f324cdf7761af0e2"
verify_hash "licenses/sparkle-LICENSE" "389a4e4e9a32f059775b13a06e25a591445ba229d2838d26dd3e7c0c45127cfe"
verify_hash "licenses/swift-atomics-LICENSE.txt" "770af8291f708538d8ff885a0bbc4e045cd700531741c4f99528d435c14d7f55"
verify_hash "licenses/swift-collections-LICENSE.txt" "770af8291f708538d8ff885a0bbc4e045cd700531741c4f99528d435c14d7f55"
verify_hash "licenses/swift-nio-LICENSE.txt" "cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30"
verify_hash "licenses/swift-nio-NOTICE.txt" "d25ed2452b3476c342082d11e4e8bf5459174d2836124f842b499850bcebc50e"
verify_hash "licenses/swift-nio-llhttp-LICENSE" "ebca854e0134cd256d673627c20499f42577eb74bacf08b9f25b626a73c91277"
verify_hash "licenses/swift-system-LICENSE.txt" "2245a990b635558be210fb3eb4f8a6f7a49aebc0fefbf5859146a65ddc7ddcf3"
verify_hash "licenses/wimboot-LICENSE.txt" "8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643"
verify_hash "licenses/winpe-bootstrap-rust-crates-NOTICES.md" "3c8d9b5a672959071b9506b7fd323897b6c95b653c4137b88f43e4a8916c8eb5"

print -- "Third-party license bundle passed exact hash verification: $third_party_root"

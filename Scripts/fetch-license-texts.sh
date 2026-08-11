#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
license_root="$project_root/Resources/App/ThirdParty/licenses"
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

dnsmasq_archive="$work_dir/dnsmasq-2.93.tar.gz"
download "https://thekelleys.org.uk/dnsmasq/dnsmasq-2.93.tar.gz" "$dnsmasq_archive"
verify_sha256 "$dnsmasq_archive" "cc967771abdafeb43d10db18932d6b59fd4bed2c69c22acf8cb96aff6920d55f"
/usr/bin/tar -xzf "$dnsmasq_archive" -C "$work_dir"
/usr/bin/ditto "$work_dir/dnsmasq-2.93/COPYING" "$work_dir/dnsmasq-COPYING"
/usr/bin/ditto "$work_dir/dnsmasq-2.93/COPYING-v3" "$work_dir/dnsmasq-COPYING-v3"

download "https://raw.githubusercontent.com/ipxe/ipxe/v2.0.0/COPYING.GPLv2" "$work_dir/ipxe-COPYING.GPLv2"
download "https://raw.githubusercontent.com/ipxe/wimboot/v2.9.0/LICENSE.txt" "$work_dir/wimboot-LICENSE.raw"
download "https://raw.githubusercontent.com/apple/swift-nio/2.101.3/LICENSE.txt" "$work_dir/swift-nio-LICENSE.txt"
download "https://raw.githubusercontent.com/sparkle-project/Sparkle/2.9.5/LICENSE" "$work_dir/sparkle-LICENSE"

# wimboot's repository stores CRLF line endings. The distributed copy uses LF
# so every packaged text file is deterministic across checkout settings.
/usr/bin/tr -d '\r' < "$work_dir/wimboot-LICENSE.raw" > "$work_dir/wimboot-LICENSE.txt"

verify_sha256 "$work_dir/dnsmasq-COPYING" "8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643"
verify_sha256 "$work_dir/dnsmasq-COPYING-v3" "8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903"
verify_sha256 "$work_dir/ipxe-COPYING.GPLv2" "8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643"
verify_sha256 "$work_dir/wimboot-LICENSE.txt" "8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643"
verify_sha256 "$work_dir/swift-nio-LICENSE.txt" "cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30"
verify_sha256 "$work_dir/sparkle-LICENSE" "389a4e4e9a32f059775b13a06e25a591445ba229d2838d26dd3e7c0c45127cfe"

/bin/mkdir -p "$license_root"
for name in \
  dnsmasq-COPYING \
  dnsmasq-COPYING-v3 \
  ipxe-COPYING.GPLv2 \
  wimboot-LICENSE.txt \
  swift-nio-LICENSE.txt \
  sparkle-LICENSE; do
  /usr/bin/ditto "$work_dir/$name" "$license_root/$name"
done

echo "Verified and installed pinned third-party license texts."

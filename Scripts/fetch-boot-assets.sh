#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
runtime_root="$project_root/Resources/App/ThirdParty"
work_dir="$(mktemp -d -t pxestudio-boot-assets)"

cleanup() {
  case "$work_dir" in
    /var/folders/*/T/pxestudio-boot-assets.*|/tmp/pxestudio-boot-assets.*)
      /bin/rm -rf -- "$work_dir"
      ;;
    *)
      echo "Refusing to remove unexpected work path: $work_dir" >&2
      ;;
  esac
}
trap cleanup EXIT HUP INT TERM

ipxe_url="https://github.com/ipxe/ipxe/releases/download/v2.0.0/ipxeboot.tar.gz"
ipxe_sha256="01a526d4cc791fc30362259c609d6c506cc64a7bdff51b9a5eb788354e17eee1"
wimboot_url="https://github.com/ipxe/wimboot/releases/download/v2.9.0/wimboot"
wimboot_sha256="5f067ccdc4d084d5bf77b6c853bd0f8402dfc2b4cd1b103d358993ae97fae8e3"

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

/usr/bin/curl --fail --location --silent --show-error "$ipxe_url" --output "$work_dir/ipxeboot.tar.gz"
/usr/bin/curl --fail --location --silent --show-error "$wimboot_url" --output "$work_dir/wimboot"
verify_sha256 "$work_dir/ipxeboot.tar.gz" "$ipxe_sha256"
verify_sha256 "$work_dir/wimboot" "$wimboot_sha256"

/usr/bin/tar -xzf "$work_dir/ipxeboot.tar.gz" -C "$work_dir"
verify_sha256 "$work_dir/ipxeboot/x86_64/undionly.kpxe" "4186562d21ff54e970d905751c9f36d628e73a51a94afe4a6a42f925b0df448c"
verify_sha256 "$work_dir/ipxeboot/x86_64/snponly.efi" "f61c2ce34e05d7d857633df2e512d547df75b6aa18b2da152a7c9af222cfe28f"
verify_sha256 "$work_dir/ipxeboot/x86_64/ipxe.efi" "868aa34057ff416ebf2fdfb5781de035e2c540477c04039198a9f8a9c6130034"
verify_sha256 "$work_dir/ipxeboot/x86_64-sb/shimx64.efi" "83ad71c7d4f2cf328b75b653d09bf3bea5f29bee2e67ca058f37d83c07133885"
verify_sha256 "$work_dir/ipxeboot/x86_64-sb/snponly.efi" "b1e67c3e4a1e8708ddfd0079ad4505e3a02245acb55ee9a95437ab3c507be82a"
verify_sha256 "$work_dir/ipxeboot/x86_64-sb/ipxe.efi" "6558e37887516b246d6a97122e8d18bedfe4197b7ba7f67bf1bf102a16678d33"
/usr/bin/ditto "$work_dir/ipxeboot" "$runtime_root/ipxeboot"
/usr/bin/ditto "$work_dir/wimboot" "$runtime_root/wimboot"
/bin/chmod 0644 "$runtime_root/wimboot"

echo "Verified iPXE 2.0.0 and wimboot 2.9.0 runtime assets."

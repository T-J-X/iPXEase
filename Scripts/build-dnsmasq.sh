#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
version="2.93"
archive_sha256="cc967771abdafeb43d10db18932d6b59fd4bed2c69c22acf8cb96aff6920d55f"
binary_sha256="180e3937cf148e549bf60cebe2edbe9806c7701eeae8c6d3e2c128e491cb9f3c"
archive_url="https://thekelleys.org.uk/dnsmasq/dnsmasq-${version}.tar.gz"
deployment_target="${MACOSX_DEPLOYMENT_TARGET:-26.0}"
work_dir="$(mktemp -d -t pxestudio-dnsmasq)"

cleanup() {
  case "$work_dir" in
    /var/folders/*/T/pxestudio-dnsmasq.*|/tmp/pxestudio-dnsmasq.*)
      /bin/rm -rf -- "$work_dir"
      ;;
    *)
      echo "Refusing to remove unexpected work path: $work_dir" >&2
      ;;
  esac
}
trap cleanup EXIT HUP INT TERM

archive="$work_dir/dnsmasq.tar.gz"
/usr/bin/curl --fail --location --silent --show-error "$archive_url" --output "$archive"

actual_sha256="$(/usr/bin/shasum -a 256 "$archive" | /usr/bin/awk '{print $1}')"
if [[ "$actual_sha256" != "$archive_sha256" ]]; then
  echo "dnsmasq archive hash mismatch: expected $archive_sha256, received $actual_sha256" >&2
  exit 65
fi

/usr/bin/tar -xzf "$archive" -C "$work_dir"
source_root="$work_dir/dnsmasq-${version}"
feature_flags="-DNO_INOTIFY -DNO_IDN -DNO_LUA -DNO_DNSSEC -DNO_DBUS -DNO_UBUS"

for architecture in arm64 x86_64; do
  architecture_root="$work_dir/source-$architecture"
  /usr/bin/ditto "$source_root" "$architecture_root"
  /usr/bin/make -C "$architecture_root" \
    CC=/usr/bin/clang \
    COPTS="$feature_flags" \
    CFLAGS="-O2 -arch $architecture -mmacosx-version-min=$deployment_target" \
    LDFLAGS="-arch $architecture -mmacosx-version-min=$deployment_target" \
    all
  /usr/bin/ditto "$architecture_root/src/dnsmasq" "$work_dir/dnsmasq-$architecture"
done

/usr/bin/lipo -create \
  "$work_dir/dnsmasq-arm64" \
  "$work_dir/dnsmasq-x86_64" \
  -output "$work_dir/dnsmasq"

/usr/bin/strip -x "$work_dir/dnsmasq"
for architecture in arm64 x86_64; do
  /usr/bin/lipo -verify_arch "$architecture" "$work_dir/dnsmasq"
done

built_sha256="$(/usr/bin/shasum -a 256 "$work_dir/dnsmasq" | /usr/bin/awk '{print $1}')"
if [[ "$built_sha256" != "$binary_sha256" ]]; then
  echo "Built dnsmasq hash mismatch: expected $binary_sha256, received $built_sha256" >&2
  echo "This pin was produced by Xcode 27 / Apple clang for macOS 26; review toolchain changes before updating the manifest." >&2
  exit 65
fi

/usr/bin/ditto "$work_dir/dnsmasq" "$project_root/Resources/App/ThirdParty/dnsmasq"
/bin/chmod 0755 "$project_root/Resources/App/ThirdParty/dnsmasq"

echo "Built dnsmasq ${version}:"
/usr/bin/file "$project_root/Resources/App/ThirdParty/dnsmasq"
/usr/bin/shasum -a 256 "$project_root/Resources/App/ThirdParty/dnsmasq"

#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
crate_root="$project_root/Tools/WinPEBootstrap"
destination="$project_root/Resources/App/ThirdParty/winpe/pxease-winpe-bootstrap.exe"
target="x86_64-pc-windows-gnu"
target_root="$project_root/build/WinPEBootstrap"

command -v cargo >/dev/null
command -v brew >/dev/null
command -v x86_64-w64-mingw32-gcc >/dev/null
rustup target list --installed | /usr/bin/grep -Fxq "$target"

expected_rustc='rustc 1.96.1 (31fca3adb 2026-06-26)'
expected_gcc='x86_64-w64-mingw32-gcc (GCC) 16.2.0'
expected_mingw='mingw-w64 14.0.0_3'
[[ "$(rustc --version)" == "$expected_rustc" ]] || {
  print -u2 -- "Expected $expected_rustc"
  exit 69
}
[[ "$(x86_64-w64-mingw32-gcc --version | /usr/bin/head -1)" == "$expected_gcc" ]] || {
  print -u2 -- "Expected $expected_gcc"
  exit 69
}
[[ "$(brew list --versions mingw-w64)" == "$expected_mingw" ]] || {
  print -u2 -- "Expected $expected_mingw"
  exit 69
}

env CARGO_TARGET_DIR="$target_root" \
  CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER=x86_64-w64-mingw32-gcc \
  cargo build --manifest-path "$crate_root/Cargo.toml" --locked --release --target "$target"

/bin/mkdir -p "${destination:h}"
/usr/bin/ditto --noextattr \
  "$target_root/$target/release/pxease-winpe-bootstrap.exe" \
  "$destination"
/bin/chmod 0444 "$destination"

# The bootstrap is part of the signed third-party manifest. Update the
# generated hashes and validate the complete component graph, rather than
# patching one field and leaving another component stale.
/usr/bin/swift "$project_root/Scripts/validate-runtime-manifest.swift" \
  --update --root "$project_root/Resources/App/ThirdParty"
/usr/bin/python3 "$project_root/Scripts/generate-winpe-third-party-notices.py"

rust_copyright="$(rustc --print sysroot)/share/doc/rust/COPYRIGHT-library.html"
mingw_copying="$(brew --prefix mingw-w64)/COPYING"
license_root="$project_root/Resources/App/ThirdParty/licenses"
[[ -f "$rust_copyright" && ! -L "$rust_copyright" ]] || exit 66
[[ -f "$mingw_copying" && ! -L "$mingw_copying" ]] || exit 66
/usr/bin/ditto "$rust_copyright" "$license_root/rust-1.96.1-COPYRIGHT-library.html"
/usr/bin/ditto "$mingw_copying" "$license_root/mingw-w64-14.0.0-COPYING"
"$project_root/Scripts/verify-third-party-licenses.sh" \
  "$project_root/Resources/App/ThirdParty"

/usr/bin/file "$destination" | /usr/bin/grep -Fq 'PE32+ executable (console) x86-64'
bootstrap_sha256="$(/usr/bin/shasum -a 256 "$destination" | /usr/bin/awk '{print $1}')"
print "$bootstrap_sha256  $destination"

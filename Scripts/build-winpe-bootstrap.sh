#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
crate_root="$project_root/Tools/WinPEBootstrap"
runtime_root="$project_root/Resources/App/ThirdParty"
destination="$runtime_root/winpe/pxease-winpe-bootstrap.exe"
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

bootstrap="$target_root/$target/release/pxease-winpe-bootstrap.exe"
if [[ ! -f "$bootstrap" || -L "$bootstrap" || -L "$runtime_root" ||
      -L "${destination:h}" || -L "$destination" || ( -e "$destination" && ! -f "$destination" ) ]]; then
  print -u2 -- "The WinPE bootstrap input or destination is missing, symbolic or irregular."
  exit 66
fi
/usr/bin/file "$bootstrap" | /usr/bin/grep -Fq 'PE32+ executable (console) x86-64'
/bin/mkdir -p "${destination:h}"
/usr/bin/ditto --noextattr "$bootstrap" "$destination"
/bin/chmod 0444 "$destination"
/usr/bin/cmp -s "$bootstrap" "$destination" || {
  print -u2 -- "The staged WinPE bootstrap differs from the Cargo output."
  exit 65
}

# Refresh only the verified WinPE copy. All other payload pins must still match.
/usr/bin/swift "$project_root/Scripts/validate-runtime-manifest.swift" \
  --update --root "$runtime_root"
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

bootstrap_sha256="$(/usr/bin/shasum -a 256 "$destination" | /usr/bin/awk '{print $1}')"
print "$bootstrap_sha256  $destination"

#!/bin/zsh
set -euo pipefail

candidate_only=false
cargo_options=(--locked)
if (( $# == 1 )) && [[ "$1" == --candidate-only ]]; then
  candidate_only=true
  cargo_options+=(--offline)
  export CARGO_NET_OFFLINE=true HOMEBREW_NO_AUTO_UPDATE=1 RUSTUP_AUTO_INSTALL=0
elif (( $# != 0 )); then
  print -u2 -- "usage: build-winpe-bootstrap.sh [--candidate-only]"
  print -u2 -- "Without --candidate-only the build stages the runtime and updates its pin."
  exit 64
fi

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
if ! rustc_version="$(rustc --version)" || [[ "$rustc_version" != "$expected_rustc" ]]; then
  print -u2 -- "Expected $expected_rustc"
  exit 69
fi
if ! gcc_version="$(x86_64-w64-mingw32-gcc --version)" ||
   [[ "${gcc_version%%$'\n'*}" != "$expected_gcc" ]]; then
  print -u2 -- "Expected $expected_gcc"
  exit 69
fi
if ! mingw_version="$(brew list --versions mingw-w64)" || [[ "$mingw_version" != "$expected_mingw" ]]; then
  print -u2 -- "Expected $expected_mingw"
  exit 69
fi

# Re-enumerate the crate on each side of the build so additions and removals
# change the evidence too. A linked source directory would escape the glob.
candidate_input_hashes() {
  local input
  local -a links inputs
  [[ "${crate_root:A}" == "$crate_root" && ! -L "$crate_root/src" && -d "$crate_root/src" ]] || return 66
  links=("$crate_root"/src/**/*(ND@))
  [[ ${#links} -eq 0 && -f "$crate_root/src/main.rs" ]] || return 66
  inputs=("$crate_root/Cargo.toml" "$crate_root/Cargo.lock" "$crate_root"/build.rs(N)
          "$crate_root"/src/**/*.rs(ND))
  for input in "${inputs[@]}"; do
    [[ ! -L "$input" && -f "$input" ]] || return 66
  done
  /usr/bin/shasum -a 256 "${inputs[@]}"
}

if [[ "$candidate_only" == true ]]; then
  if ! inputs_before="$(candidate_input_hashes)"; then
    print -u2 -- "Expected readable, regular crate inputs without symbolic links."
    exit 66
  fi
  # Keep an independently scannable result out of the runtime and older builds.
  if [[ -L "$project_root/build" ]]; then
    print -u2 -- "The candidate requires a real build directory."
    exit 66
  fi
  /bin/mkdir -p "$project_root/build"
  target_root="$(/usr/bin/mktemp -d "$project_root/build/WinPEBootstrap-review.XXXXXXXX")"
fi

env CARGO_TARGET_DIR="$target_root" \
  CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER=x86_64-w64-mingw32-gcc \
  cargo build --manifest-path "$crate_root/Cargo.toml" "${cargo_options[@]}" --release --target "$target"

bootstrap="$target_root/$target/release/pxease-winpe-bootstrap.exe"
if [[ ! -f "$bootstrap" || -L "$bootstrap" ||
      ( "$candidate_only" == true && ( ! -s "$bootstrap" || "${bootstrap:A}" != "$bootstrap" ) ) ]]; then
  print -u2 -- "The WinPE bootstrap input is missing, symbolic or irregular."
  exit 66
fi
if [[ "$candidate_only" == false && ( -L "$runtime_root" || -L "${destination:h}" || -L "$destination" ||
      ( -e "$destination" && ! -f "$destination" ) ) ]]; then
  print -u2 -- "The WinPE bootstrap destination is symbolic or irregular."
  exit 66
fi
/usr/bin/file -b "$bootstrap" | /usr/bin/grep -Fq 'PE32+ executable (console) x86-64'
if [[ "$candidate_only" == true ]]; then
  size="$(/usr/bin/wc -c < "$bootstrap" | /usr/bin/tr -d '[:space:]')"
  if ! inputs_after="$(candidate_input_hashes)" || [[ "$inputs_before" != "$inputs_after" ]]; then
    print -u2 -- "WinPE bootstrap inputs changed or became unreadable during the build."
    exit 65
  fi
  candidate_hash="$(/usr/bin/shasum -a 256 "$bootstrap")"
  print -r -- "Candidate only. Independent scan and approval required before staging."
  print -r -- "target=$target profile=release bytes=$size hash=SHA256"
  print -r -- "$expected_rustc, $expected_gcc, $expected_mingw"
  print -r -- "$inputs_after"
  print -r -- "$candidate_hash"
  exit 0
fi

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

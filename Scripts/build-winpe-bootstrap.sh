#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
crate_root="$project_root/Tools/WinPEBootstrap"
destination="$project_root/Resources/App/ThirdParty/winpe/pxease-winpe-bootstrap.exe"
target="x86_64-pc-windows-gnu"

command -v cargo >/dev/null
command -v x86_64-w64-mingw32-gcc >/dev/null
rustup target list --installed | /usr/bin/grep -Fxq "$target"

env CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER=x86_64-w64-mingw32-gcc \
  cargo build --manifest-path "$crate_root/Cargo.toml" --locked --release --target "$target"

/bin/mkdir -p "${destination:h}"
/usr/bin/ditto --noextattr \
  "$crate_root/target/$target/release/pxease-winpe-bootstrap.exe" \
  "$destination"
/bin/chmod 0444 "$destination"

/usr/bin/file "$destination" | /usr/bin/grep -Fq 'PE32+ executable (console) x86-64'
/usr/bin/shasum -a 256 "$destination"

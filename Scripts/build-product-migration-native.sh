#!/bin/zsh
set -euo pipefail
umask 077

# Build-time tooling only. The installer carries this owned native executable;
# end-user upgrade/rollback never resolves a compiler, Python, or dependencies.
project_root="${0:A:h:h}"
output_directory=""
team_identifier=""
sign_identity="-"
while (( $# > 0 )); do
  case "$1" in
    --output) (( $# >= 2 )) || exit 64; output_directory="$2"; shift 2 ;;
    --team-id) (( $# >= 2 )) || exit 64; team_identifier="$2"; shift 2 ;;
    --sign-identity) (( $# >= 2 )) || exit 64; sign_identity="$2"; shift 2 ;;
    *) echo "Usage: build-product-migration-native.sh --output DIRECTORY [--team-id TEAM --sign-identity APPLICATION_IDENTITY]" >&2; exit 64 ;;
  esac
done
[[ "$output_directory" == /* && -d "$output_directory" && ! -L "$output_directory" ]] || {
  echo "The native migration output must be an existing physical absolute directory." >&2
  exit 64
}
output_directory="$(cd "$output_directory" && /bin/pwd -P)"
output_path="$output_directory/product-migration-native"
[[ ! -e "$output_path" && ! -L "$output_path" ]] || {
  echo "Refusing to replace an existing native migration tool: $output_path" >&2
  exit 65
}
if [[ -n "$team_identifier" ]]; then
  [[ "$team_identifier" =~ '^[A-Z0-9]{10}$' && -n "$sign_identity" && "$sign_identity" != - ]] || {
    echo "Public migration tooling requires TEAM and a matching Developer ID Application SIGN_IDENTITY." >&2
    exit 64
  }
else
  [[ "$sign_identity" == - ]] || {
    echo "Private migration tooling uses sealed ad-hoc signing without a team override." >&2
    exit 64
  }
fi
toolchain_root="${DEVELOPER_DIR:-$(/usr/bin/xcode-select -p 2>/dev/null || true)}"
clang_bin="$toolchain_root/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang"
sdk_path="$toolchain_root/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
[[ -n "$toolchain_root" && -x "$clang_bin" && -d "$sdk_path" ]] || {
  echo "Select the supported Xcode toolchain before building native migration tooling." >&2
  exit 69
}
source_path="$project_root/Scripts/InstallerNative/product-migration-native.c"
[[ -f "$source_path" && ! -L "$source_path" ]] || exit 66
source_sha="$(/usr/bin/shasum -a 256 "$source_path" | /usr/bin/awk '{print $1}')"
staging_root="$(/usr/bin/mktemp -d "$output_directory/.migration-native.XXXXXXXX")"
staging_identity="$(/usr/bin/stat -f '%d:%i:%u' "$staging_root")"
cleanup() {
  if [[ -d "$staging_root" && ! -L "$staging_root" &&
        "$(/usr/bin/stat -f '%d:%i:%u' "$staging_root")" == "$staging_identity" ]]; then
    /bin/rm -rf -- "$staging_root"
  else
    echo "Refusing to remove a replaced native-tool staging directory." >&2
  fi
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
staged_tool="$staging_root/product-migration-native"
"$clang_bin" -std=c17 -O2 -Wall -Wextra -Werror \
  -isysroot "$sdk_path" -mmacosx-version-min=26.0 -arch arm64 -arch x86_64 \
  "-DPXE_MIGRATION_SOURCE_SHA256=\"$source_sha\"" \
  "$source_path" -framework OpenDirectory -framework CoreFoundation -o "$staged_tool"
/usr/bin/codesign --force --sign "$sign_identity" --options runtime \
  --identifier dev.pxestudio.productmigration "$staged_tool"
/usr/bin/codesign --verify --strict --all-architectures "$staged_tool"
actual_architectures="$(/usr/bin/lipo -archs "$staged_tool")"
actual_slices=("${(z)actual_architectures}")
(( ${#actual_slices[@]} == 2 )) &&
  [[ " ${actual_slices[*]} " == *' arm64 '* && " ${actual_slices[*]} " == *' x86_64 '* ]] || exit 65
for architecture in arm64 x86_64; do
  details="$(/usr/bin/codesign -dv --verbose=4 --arch "$architecture" "$staged_tool" 2>&1)"
  [[ "$details" == *'Identifier=dev.pxestudio.productmigration'* && "$details" == *runtime* && "$details" != *linker-signed* ]] || exit 65
  if [[ -n "$team_identifier" ]]; then
    [[ "$details" == *'Authority=Developer ID Application:'* && "$details" == *"TeamIdentifier=$team_identifier"* ]] || exit 65
    /usr/bin/codesign --verify --strict --all-architectures \
      -R="identifier \"dev.pxestudio.productmigration\" and anchor apple generic and certificate leaf[subject.OU] = \"$team_identifier\"" "$staged_tool"
  else
    [[ "$details" == *'Signature=adhoc'* && "$details" == *'TeamIdentifier=not set'* ]] || exit 65
  fi
done
identity="$(/usr/bin/perl -e '
  my $pid = open my $child, "-|", @ARGV;
  defined $pid or exit 65;
  $SIG{ALRM} = sub { kill "KILL", $pid; waitpid $pid, 0; exit 65; };
  alarm 5;
  my $output = "";
  while (1) {
    my $count = read $child, my $block, 256;
    if (!defined $count || length($output) + $count > 256) {
      kill "KILL", $pid; close $child; exit 65;
    }
    last if $count == 0;
    $output .= $block;
  }
  close $child or exit 65;
  alarm 0;
  print $output, "__PXE_IDENTITY_END__";
' "$staged_tool" --identity)"
expected_identity="$(/usr/bin/printf 'schemaVersion=1\nsourceSHA256=%s\nfixtureMode=false\n__PXE_IDENTITY_END__' "$source_sha")"
[[ "$identity" == "$expected_identity" ]] || { echo "The migration tool is not the production build of the current source." >&2; exit 65; }
/bin/chmod 0555 "$staged_tool"
# Both files are on the same filesystem. link(2) refuses an existing name;
# publishing never replaces a concurrently-created candidate.
/bin/ln "$staged_tool" "$output_path"
/bin/rm "$staged_tool"
echo "Native migration tool prepared: $output_path"
echo "Native migration source SHA-256: $source_sha"
echo "Native migration signed SHA-256: $(/usr/bin/shasum -a 256 "$output_path" | /usr/bin/awk '{print $1}')"

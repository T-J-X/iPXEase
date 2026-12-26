#!/bin/zsh
set -euo pipefail

# Scripts/setup-sparkle-keys.sh — Bootstrap and verify Sparkle 2 Ed25519 signing keys
project_root="${0:A:h:h}"
source "$project_root/Scripts/distribution-config.zsh"
config_dir="${HOME}/.config/ipxease"
private_key_file="${SPARKLE_PRIVATE_KEY_FILE:-${config_dir}/sparkle_ed25519_private.key}"
feed_url="${SPARKLE_FEED_URL:-}"
project_yml="${PROJECT_YML_PATH:-$project_root/project.yml}"
action=""
force_overwrite=false
import_path=""
run_xcodegen=true
temp_project_yml=""

cleanup() {
  if [[ -n "$temp_project_yml" && -f "$temp_project_yml" ]]; then
    /bin/rm -f -- "$temp_project_yml"
  fi
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

usage() {
  /bin/cat << 'EOF'
Usage: ./Scripts/setup-sparkle-keys.sh [options]

Bootstrap or validate the Sparkle 2 Ed25519 signing keypair and wire the public
key and HTTPS appcast feed URL into project.yml.

Options:
  --check               Read-only check against the project public key.
                        Prints only the verified public key on success.
  --check-or-init       Validate existing key at ~/.config/ipxease/sparkle_ed25519_private.key
                        or generate a new 32-byte Ed25519 keypair (mode 0600).
  --force               Explicitly replace the private key and project pin.
  --key-file <path>     Custom path for the Ed25519 private key file.
  --import <path>       Import an existing base64-encoded 32-byte Ed25519 private key file.
  --feed-url <url>      Required for writes unless SPARKLE_FEED_URL is set.
  --project-yml <path>  Override target project.yml path.
  --no-xcodegen         Skip running xcodegen generate after updating project.yml.
  -h, --help            Show this help message and exit.
EOF
}

while (( $# > 0 )); do
  case "$1" in
    --check|--check-or-init)
      [[ -z "$action" ]] || { echo "Select one key action." >&2; exit 64; }
      action="$1"
      shift
      ;;
    --force)
      force_overwrite=true
      shift
      ;;
    --key-file)
      [[ $# -ge 2 && -n "$2" ]] || { echo "Missing value for --key-file" >&2; exit 64; }
      private_key_file="$2"
      shift 2
      ;;
    --import)
      [[ $# -ge 2 && -n "$2" ]] || { echo "Missing value for --import" >&2; exit 64; }
      [[ -z "$action" ]] || { echo "Select one key action." >&2; exit 64; }
      action="$1"
      import_path="$2"
      shift 2
      ;;
    --feed-url)
      [[ $# -ge 2 && -n "$2" ]] || { echo "Missing value for --feed-url" >&2; exit 64; }
      feed_url="$2"
      shift 2
      ;;
    --project-yml)
      [[ $# -ge 2 && -n "$2" ]] || { echo "Missing value for --project-yml" >&2; exit 64; }
      project_yml="$2"
      shift 2
      ;;
    --no-xcodegen)
      run_xcodegen=false
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 64
      ;;
  esac
done

if [[ -z "$action" || ( "$action" == --check && "$force_overwrite" == true ) ]]; then
  echo "Select --check, --check-or-init or --import. --check never accepts --force." >&2
  exit 64
fi
if [[ "$action" != --check ]]; then
  ipxease_require_https "$feed_url" SPARKLE_FEED_URL
fi
if [[ ! -f "$project_yml" || -L "$project_yml" || -L "$private_key_file" ||
      ( -e "$private_key_file" && ( ! -f "$private_key_file" || "$private_key_file" -ef "$project_yml" ) ) ]]; then
  echo "Expected a regular project.yml and a separate, non-symlink private key path." >&2
  exit 66
fi
pinned_key="$(/usr/bin/awk -F'"' '
  /^[[:space:]]*PXE_STUDIO_SPARKLE_PUBLIC_ED_KEY:/ { if (NF != 3) exit 65; keys++; key = $2 }
  /^[[:space:]]*PXE_STUDIO_SPARKLE_FEED_URL:/ { feeds++ }
  END { if (keys != 1 || feeds != 1) exit 65; print key }
' "$project_yml")"

if [[ "$action" == --check ]]; then
  if [[ -z "$pinned_key" || ! -f "$private_key_file" ||
        "$(/usr/bin/stat -f '%Lp' "$private_key_file")" != 600 ]]; then
    echo "Release requires an existing project public key and 0600 Sparkle private key." >&2
    exit 65
  fi
elif [[ "$action" == --import ]]; then
  if [[ ! -f "$import_path" || -L "$import_path" ]]; then
    echo "Import key must be a regular file." >&2
    exit 66
  fi
  if [[ -e "$private_key_file" && "$force_overwrite" != true ]]; then
    echo "Refusing to overwrite existing Sparkle private key without --force." >&2
    exit 65
  fi
elif [[ ! -f "$private_key_file" && -n "$pinned_key" && "$force_overwrite" != true ]]; then
  echo "Project already pins a public key. Restore its private key or explicitly rotate with --force." >&2
  exit 65
fi

if [[ "$action" != --check ]]; then
  umask 077
  key_dir="${private_key_file:h}"
  /bin/mkdir -p "$key_dir"
  if [[ "$key_dir" == "$config_dir" ]]; then
    /bin/chmod 0700 "$key_dir"
  fi
fi

# Validate imports and project pins before replacing any private key.
key_info="$(/usr/bin/swift - "$private_key_file" "$force_overwrite" "$action" "$import_path" "$pinned_key" << 'EOF'
import Foundation
import CryptoKit

let args = CommandLine.arguments
guard args.count == 6 else {
    fputs("Missing script arguments.\n", stderr)
    exit(64)
}
let keyPath = args[1]
let forceOverwrite = (args[2] == "true")
let action = args[3]
let inputPath = action == "--import" ? args[4] : keyPath
let pinnedKey = args[5]
let fileManager = FileManager.default
let generate = action == "--check-or-init" && (forceOverwrite || !fileManager.fileExists(atPath: keyPath))

var privateKey: Curve25519.Signing.PrivateKey

if !generate {
    guard let rawData = fileManager.contents(atPath: inputPath),
          let rawString = String(data: rawData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
          !rawString.isEmpty,
          let decoded = Data(base64Encoded: rawString),
          decoded.count == 32 else {
        fputs("Existing Sparkle Ed25519 private key file is corrupted or malformed (expected 32-byte base64 key): \(inputPath)\n", stderr)
        exit(65)
    }
    do {
        privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: decoded)
    } catch {
        fputs("Existing Sparkle Ed25519 private key rejected by CryptoKit: \(error)\n", stderr)
        exit(65)
    }
} else {
    privateKey = Curve25519.Signing.PrivateKey()
}

let pubBase64 = privateKey.publicKey.rawRepresentation.base64EncodedString()
if !forceOverwrite && !pinnedKey.isEmpty && pubBase64 != pinnedKey {
    fputs("Private key does not match the pinned Sparkle public key.\n", stderr)
    exit(65)
}
if generate || action == "--import" {
    let privBase64 = privateKey.rawRepresentation.base64EncodedString() + "\n"
    let url = URL(fileURLWithPath: keyPath)
    do {
        try Data(privBase64.utf8).write(to: url, options: .atomic)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyPath)
    } catch {
        fputs("Failed to write Sparkle private key at \(keyPath): \(error)\n", stderr)
        exit(65)
    }
}

guard let pubDecoded = Data(base64Encoded: pubBase64), pubDecoded.count == 32 else {
    fputs("Derived Ed25519 public key did not decode to 32 bytes.\n", stderr)
    exit(65)
}
print("PUBLIC_KEY:\(pubBase64)")
EOF
)"

public_key="${key_info##*PUBLIC_KEY:}"
public_key="${public_key%%$'\n'*}"
public_key="${public_key%%$'\r'*}"

if [[ "$action" == --check ]]; then
  if [[ "$public_key" != "$pinned_key" || "${SPARKLE_PUBLIC_ED_KEY:-$pinned_key}" != "$pinned_key" ]]; then
    echo "Release public key differs from the pinned project key." >&2
    exit 65
  fi
  printf '%s\n' "$public_key"
  exit 0
fi

/bin/chmod 0600 "$private_key_file"
key_mode="$(/usr/bin/stat -f '%Lp' "$private_key_file")"
if [[ "$key_mode" != "600" ]]; then
  echo "Failed to enforce 0600 permissions on Sparkle private key: $private_key_file (got $key_mode)" >&2
  exit 65
fi

echo "Sparkle private key: $private_key_file (mode $key_mode)"
echo "Sparkle public key:  $public_key"
echo "Sparkle feed URL:    $feed_url"

if [[ -f "$project_yml" ]]; then
  temp_project_yml="$(/usr/bin/mktemp "${project_yml}.XXXXXX")"
  /usr/bin/awk -v feed="$feed_url" -v pub="$public_key" '
    /^[[:space:]]*PXE_STUDIO_SPARKLE_FEED_URL:/ {
      sub(/PXE_STUDIO_SPARKLE_FEED_URL:.*/, "PXE_STUDIO_SPARKLE_FEED_URL: \"" feed "\"")
    }
    /^[[:space:]]*PXE_STUDIO_SPARKLE_PUBLIC_ED_KEY:/ {
      sub(/PXE_STUDIO_SPARKLE_PUBLIC_ED_KEY:.*/, "PXE_STUDIO_SPARKLE_PUBLIC_ED_KEY: \"" pub "\"")
    }
    { print }
  ' "$project_yml" > "$temp_project_yml"
  /bin/mv "$temp_project_yml" "$project_yml"
  temp_project_yml=""

  if [[ "$run_xcodegen" == true && "$project_yml" == "$project_root/project.yml" ]]; then
    if command -v xcodegen >/dev/null 2>&1; then
      (cd "$project_root" && xcodegen generate --spec "$project_yml")
    fi
  fi
  echo "Sparkle keypair and feed configured successfully in $project_yml."
fi

#!/bin/zsh

set -euo pipefail

gpg_bin="${PXE_OPENPGP_GPG:-/opt/homebrew/bin/gpg}"
expected_version="${PXE_OPENPGP_GPG_VERSION:-2.5.21}"
data_path=""
signature_path=""
keyring_path=""
expected_fingerprint=""

usage() {
  /bin/cat <<'EOF'
Usage: Scripts/verify-detached-openpgp.sh \
  --data PATH --signature PATH --keyring PATH --fingerprint FINGERPRINT

Verifies one detached OpenPGP signature using an isolated full-GnuPG
homedir populated only from the supplied public key material. The expected
fingerprint is the primary-key fingerprint; signing subkeys are accepted only
when GnuPG binds them to that primary and marks them signing-capable.

No ambient keyring, trust database, keyserver, or automatic key retrieval is
used. The PXE_OPENPGP_TEST_MODE/PXE_OPENPGP_FAKED_SYSTEM_TIME variables are
test-only clock controls and must be unset for provider verification.
EOF
}

require_regular_file() {
  local path="$1"
  if [[ -z "$path" || ! -f "$path" || -L "$path" ]]; then
    echo "Expected a regular non-symlink file: $path" >&2
    exit 65
  fi
}

while (( $# )); do
  case "$1" in
    --data)
      (( $# >= 2 )) || { echo "--data requires a path" >&2; exit 64; }
      data_path="$2"
      shift 2
      ;;
    --signature)
      (( $# >= 2 )) || { echo "--signature requires a path" >&2; exit 64; }
      signature_path="$2"
      shift 2
      ;;
    --keyring)
      (( $# >= 2 )) || { echo "--keyring requires a path" >&2; exit 64; }
      keyring_path="$2"
      shift 2
      ;;
    --fingerprint)
      (( $# >= 2 )) || { echo "--fingerprint requires a value" >&2; exit 64; }
      expected_fingerprint="${2:u}"
      shift 2
      ;;
    --help|-h)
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

require_regular_file "$data_path"
require_regular_file "$signature_path"
require_regular_file "$keyring_path"

if [[ ! "$expected_fingerprint" =~ '^[A-F0-9]{40}$' ]]; then
  echo "Expected a full uppercase 40-hex OpenPGP primary fingerprint." >&2
  exit 64
fi

if [[ ! -x "$gpg_bin" ]]; then
  echo "Pinned GnuPG executable is missing: $gpg_bin" >&2
  exit 69
fi

version_line="$("$gpg_bin" --version | /usr/bin/head -n 1)"
if [[ "$version_line" != "gpg (GnuPG) $expected_version" ]]; then
  echo "Expected gpg (GnuPG) $expected_version; received: $version_line" >&2
  exit 69
fi

test_clock="${PXE_OPENPGP_FAKED_SYSTEM_TIME:-}"
if [[ -n "$test_clock" && "${PXE_OPENPGP_TEST_MODE:-0}" != 1 ]]; then
  echo "PXE_OPENPGP_FAKED_SYSTEM_TIME requires PXE_OPENPGP_TEST_MODE=1." >&2
  exit 64
fi

# GnuPG 2.5's keyboxd can fail to create a fixture socket under the beta's
# per-user TMPDIR, so keep this isolated test state in /tmp.
temporary_root="$(/usr/bin/mktemp -d "/tmp/pxease-openpgp.XXXXXX")"
cleanup() { /bin/rm -rf -- "$temporary_root"; }
trap cleanup EXIT INT TERM

verifier_home="$temporary_root/home"
/bin/mkdir -m 0700 "$verifier_home"

gpg_base=(
  "$gpg_bin"
  --batch
  --homedir "$verifier_home"
  --no-options
  --no-auto-key-retrieve
)

import_error="$temporary_root/import-error.txt"
set +e
"${gpg_base[@]}" --import "$keyring_path" > /dev/null 2> "$import_error"
import_exit=$?
set -e
if (( import_exit != 0 )); then
  echo "Supplied OpenPGP key material could not be imported (gpg exit $import_exit)." >&2
  /usr/bin/grep -E '^gpg:' "$import_error" >&2 || true
  exit 65
fi

key_listing="$temporary_root/key-list.txt"
list_error="$temporary_root/list-error.txt"
set +e
"${gpg_base[@]}" --with-colons --fixed-list-mode --list-keys > "$key_listing" 2> "$list_error"
list_exit=$?
set -e
if (( list_exit != 0 )); then
  echo "Imported OpenPGP key material could not be inspected." >&2
  /usr/bin/grep -E '^gpg:' "$list_error" >&2 || true
  exit 65
fi

primary_present="$(/usr/bin/awk -F: -v target="$expected_fingerprint" '
  $1 == "pub" { pending = 1; next }
  pending && $1 == "fpr" { if (toupper($10) == target) found = 1; pending = 0; next }
  $1 != "fpr" { pending = 0 }
  END { print found + 0 }
' "$key_listing")"
if [[ "$primary_present" != 1 ]]; then
  echo "Expected publisher primary fingerprint is absent from the supplied key material." >&2
  exit 65
fi

status_path="$temporary_root/status.txt"
verify_error="$temporary_root/verify-error.txt"
verify_args=(
  "${gpg_base[@]}"
  --status-fd 1
  --weak-digest MD5
  --weak-digest SHA1
  --weak-digest RIPEMD160
)
if [[ -n "$test_clock" ]]; then
  verify_args+=(--faked-system-time "$test_clock")
fi
verify_args+=(--verify "$signature_path" "$data_path")

set +e
"${verify_args[@]}" > "$status_path" 2> "$verify_error"
verify_exit=$?
set -e

for rejected_status in BADSIG ERRSIG NO_PUBKEY EXPKEYSIG EXPSIG REVKEYSIG KEYEXPIRED KEYREVOKED SIGEXPIRED; do
  if /usr/bin/grep -Eq "^\[GNUPG:\] $rejected_status($| )" "$status_path"; then
    echo "Detached signature emitted rejected status: $rejected_status" >&2
    exit 65
  fi
done

if (( verify_exit != 0 )); then
  echo "OpenPGP detached signature verification failed (gpg exit $verify_exit)." >&2
  /usr/bin/grep -E '^(gpg:|\[GNUPG:\])' "$verify_error" "$status_path" >&2 || true
  exit 65
fi

valid_signature_count="$(/usr/bin/awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" { count += 1 } END { print count + 0 }' "$status_path")"
if [[ "$valid_signature_count" != 1 ]]; then
  echo "Expected exactly one valid detached signature; observed $valid_signature_count." >&2
  exit 65
fi

valid_line="$(/usr/bin/awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" { print; exit }' "$status_path")"
signing_fingerprint="$(/usr/bin/awk '{ print toupper($3) }' <<< "$valid_line")"
primary_fingerprint="$(/usr/bin/awk '{ print toupper($12) }' <<< "$valid_line")"
signature_expiration="$(/usr/bin/awk '{ print $6 }' <<< "$valid_line")"
digest_algorithm="$(/usr/bin/awk '{ print $10 }' <<< "$valid_line")"

if [[ "$primary_fingerprint" != "$expected_fingerprint" ]]; then
  echo "Detached signature primary-key fingerprint mismatch." >&2
  echo "  expected: $expected_fingerprint" >&2
  echo "  received: $primary_fingerprint" >&2
  exit 65
fi
if [[ ! "$signing_fingerprint" =~ '^[A-F0-9]{40}$' ]]; then
  echo "Detached signature did not report a valid signing-key fingerprint." >&2
  exit 65
fi
if [[ -z "$signature_expiration" || -z "$digest_algorithm" ]]; then
  echo "Detached signature VALIDSIG policy fields are incomplete." >&2
  exit 65
fi

signer_record="$(/usr/bin/awk -F: -v target="$signing_fingerprint" '
  $1 == "pub" || $1 == "sub" { kind = $1; bits = $3; algorithm = $4; capabilities = $12; next }
  kind != "" && $1 == "fpr" {
    if (toupper($10) == target) print kind ":" bits ":" algorithm ":" capabilities
    kind = ""
    next
  }
  $1 != "fpr" { kind = "" }
' "$key_listing")"
if [[ -z "$signer_record" ]]; then
  echo "The signing key fingerprint is absent from the supplied primary-key material." >&2
  exit 65
fi

IFS=: read -r signer_kind signer_bits signer_algorithm signer_capabilities <<< "$signer_record"
if [[ "$signer_kind" == sub && "$signing_fingerprint" != "$expected_fingerprint" ]]; then
  if [[ "$signer_capabilities" != *s* || "$signer_capabilities" == *D* ]]; then
    echo "The signing subkey is not an enabled signing-capable subkey." >&2
    exit 65
  fi
fi

# R0's provider policy accepts RSA signing keys at 2048 bits or stronger and
# rejects legacy DSA/ElGamal/weak RSA, plus MD5/SHA-1/RIPEMD-160 signatures.
if [[ "$signer_algorithm" != 1 && "$signer_algorithm" != 2 && "$signer_algorithm" != 3 ]]; then
  echo "Unsupported OpenPGP public-key algorithm: $signer_algorithm" >&2
  exit 65
fi
if [[ ! "$signer_bits" =~ '^[0-9]+$' ]] || (( signer_bits < 2048 )); then
  echo "OpenPGP signing key is weaker than the R0 2048-bit RSA policy." >&2
  exit 65
fi
case "$digest_algorithm" in
  1|2|3)
    echo "OpenPGP signature uses a rejected weak digest algorithm: $digest_algorithm" >&2
    exit 65
    ;;
esac

echo "OpenPGP detached signature verified with isolated GnuPG."
echo "gpg: $version_line"
echo "primary fingerprint: $primary_fingerprint"
echo "signing fingerprint: $signing_fingerprint"
echo "signing key kind: $signer_kind"
echo "data: $data_path"

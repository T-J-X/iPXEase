#!/bin/zsh

set -euo pipefail

project_root="${0:A:h:h}"
gpg_bin="${PXE_OPENPGP_GPG:-/opt/homebrew/bin/gpg}"
temporary_root="$(/usr/bin/mktemp -d "/tmp/pxease-openpgp-fixture.XXXXXX")"
cleanup() { /bin/rm -rf -- "$temporary_root"; }
trap cleanup EXIT INT TERM

if [[ ! -x "$gpg_bin" || ! -x /usr/bin/expect ]]; then
  echo 'The deterministic fixture requires pinned GnuPG and /usr/bin/expect.' >&2
  exit 69
fi

make_home() {
  local home="$1"
  /bin/mkdir -m 0700 "$home"
}

key_args() {
  local home="$1"
  print -r -- --batch --homedir "$home" --no-options --pinentry-mode loopback --passphrase ''
}

key_fingerprint() {
  local home="$1"
  "$gpg_bin" $(key_args "$home") --with-colons --list-keys \
    | /usr/bin/awk -F: '$1 == "fpr" { print toupper($10); exit }'
}

export_keyring() {
  local home="$1"
  local fingerprint="$2"
  local destination="$3"
  "$gpg_bin" $(key_args "$home") --export "$fingerprint" > "$destination"
}

run_verifier() {
  local selected_data="$1"
  local selected_signature="$2"
  local selected_keyring="$3"
  local selected_fingerprint="$4"
  "$project_root/Scripts/verify-detached-openpgp.sh" \
    --data "$selected_data" \
    --signature "$selected_signature" \
    --keyring "$selected_keyring" \
    --fingerprint "$selected_fingerprint"
}

expect_rejection() {
  local label="$1"
  shift
  if "$@" > "$temporary_root/$label.out" 2>&1; then
    echo "$label was accepted unexpectedly" >&2
    /bin/cat "$temporary_root/$label.out" >&2
    exit 65
  fi
}

data="$temporary_root/SHA256SUMS"
printf '%s\n' 'fixture.iso  0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef' > "$data"

# Positive fixture: the signature is made by a signing subkey, while policy
# binds acceptance to the exact primary fingerprint.
fixture_home="$temporary_root/fixture-home"
make_home "$fixture_home"
"$gpg_bin" $(key_args "$fixture_home") --quick-generate-key \
  'PXEase OpenPGP Fixture <fixture@example.invalid>' rsa2048 cert 2y >/dev/null 2>&1
primary_fingerprint="$(key_fingerprint "$fixture_home")"
"$gpg_bin" $(key_args "$fixture_home") --quick-add-key "$primary_fingerprint" rsa2048 sign 2y >/dev/null 2>&1
signing_fingerprint="$($gpg_bin $(key_args "$fixture_home") --with-colons --list-keys \
  | /usr/bin/awk -F: 'BEGIN { in_sub = 0 } $1 == "sub" { in_sub = 1; next } in_sub && $1 == "fpr" { print toupper($10); exit }')"
positive_signature="$temporary_root/positive.gpg"
"$gpg_bin" $(key_args "$fixture_home") --local-user "${signing_fingerprint}!" \
  --output "$positive_signature" --detach-sign "$data" >/dev/null 2>&1
positive_keyring="$temporary_root/positive-keyring.gpg"
export_keyring "$fixture_home" "$primary_fingerprint" "$positive_keyring"

run_verifier "$data" "$positive_signature" "$positive_keyring" "$primary_fingerprint"

cp "$data" "$temporary_root/tampered-data"
printf '%s\n' tampered > "$temporary_root/tampered-data"
expect_rejection tampered run_verifier "$temporary_root/tampered-data" "$positive_signature" "$positive_keyring" "$primary_fingerprint"
expect_rejection wrong-primary run_verifier "$data" "$positive_signature" "$positive_keyring" \
  0000000000000000000000000000000000000000

# Unknown signer: the supplied explicit key material contains a different
# primary key, so the publisher fingerprint is absent and cannot be selected.
unknown_home="$temporary_root/unknown-home"
make_home "$unknown_home"
"$gpg_bin" $(key_args "$unknown_home") --quick-generate-key \
  'PXEase Unknown <unknown@example.invalid>' rsa2048 sign 2y >/dev/null 2>&1
unknown_fingerprint="$(key_fingerprint "$unknown_home")"
unknown_keyring="$temporary_root/unknown-keyring.gpg"
export_keyring "$unknown_home" "$unknown_fingerprint" "$unknown_keyring"
expect_rejection unknown-key run_verifier "$data" "$positive_signature" "$unknown_keyring" "$primary_fingerprint"

# Expired key: sign first, then add a past expiration to the public key.
expired_home="$temporary_root/expired-home"
make_home "$expired_home"
"$gpg_bin" $(key_args "$expired_home") --quick-generate-key \
  'PXEase Expired <expired@example.invalid>' rsa2048 sign 2y >/dev/null 2>&1
expired_fingerprint="$(key_fingerprint "$expired_home")"
expired_signature="$temporary_root/expired.gpg"
"$gpg_bin" $(key_args "$expired_home") --local-user "$expired_fingerprint" \
  --output "$expired_signature" --detach-sign "$data" >/dev/null 2>&1
"$gpg_bin" $(key_args "$expired_home") --quick-set-expire "$expired_fingerprint" 20000101T000000 >/dev/null 2>&1
sleep 2
expired_keyring="$temporary_root/expired-keyring.gpg"
export_keyring "$expired_home" "$expired_fingerprint" "$expired_keyring"
expect_rejection expired-key run_verifier "$data" "$expired_signature" "$expired_keyring" "$expired_fingerprint"

# Revoked key: sign first, generate an owner revocation certificate, import it,
# and export only the resulting public material for the isolated verifier.
revoked_home="$temporary_root/revoked-home"
make_home "$revoked_home"
"$gpg_bin" $(key_args "$revoked_home") --quick-generate-key \
  'PXEase Revoked <revoked@example.invalid>' rsa2048 sign 2y >/dev/null 2>&1
revoked_fingerprint="$(key_fingerprint "$revoked_home")"
revoked_signature="$temporary_root/revoked.gpg"
"$gpg_bin" $(key_args "$revoked_home") --local-user "$revoked_fingerprint" \
  --output "$revoked_signature" --detach-sign "$data" >/dev/null 2>&1
revocation_certificate="$temporary_root/revocation.asc"
PXE_TEST_GPG="$gpg_bin" PXE_TEST_HOME="$revoked_home" \
PXE_TEST_FINGERPRINT="$revoked_fingerprint" PXE_TEST_REVOCATION="$revocation_certificate" \
  /usr/bin/expect <<'EOF'
set timeout 20
set gpg $env(PXE_TEST_GPG)
set home $env(PXE_TEST_HOME)
set fingerprint $env(PXE_TEST_FINGERPRINT)
set revocation $env(PXE_TEST_REVOCATION)
spawn $gpg --homedir $home --no-options --pinentry-mode loopback --passphrase {} \
  --output $revocation --gen-revoke $fingerprint
expect "Create a revocation certificate for this key? (y/N)"
send "y\r"
expect "Your decision?"
send "0\r"
expect "Enter an optional description"
send "\r"
expect "Is this okay? (y/N)"
send "y\r"
expect eof
catch wait result
exit [lindex $result 3]
EOF
"$gpg_bin" $(key_args "$revoked_home") --import "$revocation_certificate" >/dev/null 2>&1
revoked_keyring="$temporary_root/revoked-keyring.gpg"
export_keyring "$revoked_home" "$revoked_fingerprint" "$revoked_keyring"
expect_rejection revoked-key run_verifier "$data" "$revoked_signature" "$revoked_keyring" "$revoked_fingerprint"

# Signature expiry: use a one-day signature and the verifier's test-only
# future clock. The production path has no clock override.
signature_expiry_home="$temporary_root/signature-expiry-home"
make_home "$signature_expiry_home"
"$gpg_bin" $(key_args "$signature_expiry_home") --quick-generate-key \
  'PXEase Signature Expiry <sigexpiry@example.invalid>' rsa2048 sign 2y >/dev/null 2>&1
signature_expiry_fingerprint="$(key_fingerprint "$signature_expiry_home")"
signature_expiry_signature="$temporary_root/signature-expiry.gpg"
"$gpg_bin" $(key_args "$signature_expiry_home") --local-user "$signature_expiry_fingerprint" \
  --default-sig-expire 1d --output "$signature_expiry_signature" --detach-sign "$data" >/dev/null 2>&1
signature_expiry_keyring="$temporary_root/signature-expiry-keyring.gpg"
export_keyring "$signature_expiry_home" "$signature_expiry_fingerprint" "$signature_expiry_keyring"
future_time="$(( $(/bin/date +%s) + 172800 ))"
expect_rejection signature-expiry env PXE_OPENPGP_TEST_MODE=1 \
  PXE_OPENPGP_FAKED_SYSTEM_TIME="$future_time" run_verifier "$data" \
  "$signature_expiry_signature" "$signature_expiry_keyring" "$signature_expiry_fingerprint"

# Weak digest: GnuPG is asked to reject SHA-1 before the verifier can promote
# the signature to a valid result.
weak_home="$temporary_root/weak-home"
make_home "$weak_home"
"$gpg_bin" $(key_args "$weak_home") --quick-generate-key \
  'PXEase Weak Digest <weak@example.invalid>' rsa2048 sign 2y >/dev/null 2>&1
weak_fingerprint="$(key_fingerprint "$weak_home")"
weak_signature="$temporary_root/weak.gpg"
"$gpg_bin" $(key_args "$weak_home") --local-user "$weak_fingerprint" \
  --digest-algo SHA1 --output "$weak_signature" --detach-sign "$data" >/dev/null 2>&1
weak_keyring="$temporary_root/weak-keyring.gpg"
export_keyring "$weak_home" "$weak_fingerprint" "$weak_keyring"
expect_rejection weak-digest run_verifier "$data" "$weak_signature" "$weak_keyring" "$weak_fingerprint"

printf '%s\n' 'not an OpenPGP signature' > "$temporary_root/malformed.sig"
expect_rejection malformed-signature run_verifier "$data" "$temporary_root/malformed.sig" \
  "$positive_keyring" "$primary_fingerprint"

echo 'Detached OpenPGP fixture matrix passed: primary/subkey binding, tampered-data, wrong-primary, unknown-key, expired-key, revoked-key, signature-expiry, weak-digest, and malformed-signature rejection.'

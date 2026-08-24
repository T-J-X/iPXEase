#!/bin/zsh
set -u

label='system/com.apple.smbd'
plist='/System/Library/LaunchDaemons/com.apple.smbd.plist'
orphan='_pxesmb49943e06b3494a549efe1eef'
expected_guid='B39BFB24-1E2D-4627-91B5-9A58C9B3AB8D'
initial_loaded=0
probe_passed=0

if /bin/launchctl print "$label" >/dev/null 2>&1; then
  initial_loaded=1
fi

cleanup() {
  if (( initial_loaded == 0 )); then
    /bin/launchctl bootout "$label" >/dev/null 2>&1 || true
    /bin/launchctl disable "$label" >/dev/null 2>&1 || true
  fi
  if (( probe_passed == 1 )); then
    print 'smbd-probe-cleanup=restored-initially-disabled'
  else
    print 'smbd-probe-cleanup=restored-after-failure'
  fi
}
trap cleanup EXIT INT TERM HUP

print "smbd-probe-initial-loaded=$initial_loaded"
/bin/launchctl enable "$label" || exit 20
if ! /bin/launchctl print "$label" >/dev/null 2>&1; then
  /bin/launchctl bootstrap system "$plist" || exit 21
fi
/bin/launchctl kickstart -k "$label" || exit 22

port_ready=0
for _ in {1..20}; do
  if /usr/bin/nc -G 1 -z 127.0.0.1 445 >/dev/null 2>&1; then
    port_ready=1
    break
  fi
  sleep 0.25
done
print "smbd-probe-port-445-ready=$port_ready"
(( port_ready == 1 )) || exit 23

actual_guid="$(/usr/bin/dscl . -read "/Users/$orphan" GeneratedUID 2>/dev/null | /usr/bin/awk '{print $2}')"
actual_uid="$(/usr/bin/dscl . -read "/Users/$orphan" UniqueID 2>/dev/null | /usr/bin/awk '{print $2}')"
if [[ "$actual_guid" == "$expected_guid" && "$actual_uid" == 450 ]]; then
  /usr/bin/dscl . -delete "/Users/$orphan" || exit 24
  if /usr/bin/dscl . -read "/Users/$orphan" >/dev/null 2>&1; then
    exit 25
  fi
  print 'smbd-probe-orphan-account-removed=verified'
else
  print 'smbd-probe-orphan-account-removed=skipped-identity-mismatch'
  exit 26
fi

probe_passed=1
print 'smbd-probe-result=PASS'

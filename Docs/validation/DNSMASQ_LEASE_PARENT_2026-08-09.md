# Managed dnsmasq lease-directory validation — 2026-08-09

The service supervisor now creates the parent directory for its managed
`dnsmasq.leases` path before launching dnsmasq. The directory is private
(`0700`) and remains separate from the configuration directory; the existing
absolute-path, non-root, and managed-path checks are unchanged. This closes
the fresh-runtime `ENOENT` failure where preflight passed but dnsmasq could
not create its lease file.

Validation used the pinned Xcode 27 arm64 Debug product:

```text
DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer \
  /Applications/Xcode-27-beta-3.app/Contents/Developer/usr/bin/xcodebuild test \
  -project PXEStudio.xcodeproj -scheme 'PXE Studio' -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/xcode-dnsmasq-lease-full \
  -only-testing:'PXEServiceKitTests' ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
```

Result: **369/369 PXEServiceKit tests passed**. The retained log is
`.build/validation/dnsmasq-lease-full-service-suite-debug.log` and the
result bundle is under
`.build/xcode-dnsmasq-lease-full/Logs/Test/`.

The handoff gate was then rerun with `ARCHS=arm64 ./Scripts/check.sh` and
completed with `CHECK_EXIT=0`. Its four SwiftPM suites passed 19/167/369/77
(632 total), followed by the arm64 Debug build, production-content guard, and
Q2 workflow smoke. The retained gate log is
`.build/validation/check-dnsmasq-lease-parent.log`.

This is a local supervisor/runtime regression fix only. It does not establish
PXE listener, Q0/Q1/Q2, physical-client, or signed-distribution qualification.

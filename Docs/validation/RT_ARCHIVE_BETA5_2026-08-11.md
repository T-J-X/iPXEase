# R/T beta-5 arm64 unsigned archive qualification

Date (UTC): 2026-08-11

## Command and retained evidence

The task-local Xcode beta 5 archive lane ran with `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer`, `ARCHS=arm64`, `CONFIGURATION=Release`, and a private evidence output root:

```sh
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \\
  ARCHS=arm64 \\
  OUTPUT_ROOT=/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/R0-unsigned-archive-beta5-20260811 \\
  Scripts/build-app.sh
```

Result: `** ARCHIVE SUCCEEDED **`; the script's production-content guard also
passed. The retained app and archive are:

- `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/R0-unsigned-archive-beta5-20260811/PXE Studio.app`
- `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/R0-unsigned-archive-beta5-20260811/archives/PXEStudio-0.1.0-1-20260811T105406Z-27861.xcarchive`
- build log: `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/R0-unsigned-archive-beta5-20260811/build-app.log`

The app executable, privileged daemon, and HTTP server are each Mach-O arm64.
The retained payload hashes are:

```text
33cc9fa52e27126a77f33837e2fe2bbd6c699338a19f92b101722213d70ec4f6  PXE Studio.app/Contents/MacOS/PXE Studio
e63819d4a82dfdbbac6a32f45f2d40aa65ddc32b51a7cf2b65658390691bd5e3  PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon
4806534dc6a96ab067627ec99741e9c227c2fe8c924ca57c0d56797aacbb313c  PXE Studio.app/Contents/Library/LaunchServices/PXEHTTPServer
612a1dd0f395af168321fd702425ba63e93f1f11f74658bf3cef9736164657ce  PXEStudio-0.1.0-1-20260811T105406Z-27861.xcarchive/Info.plist
```

## Boundary

This is a local unsigned arm64 Release/archive and production-content PASS.
It does not claim Developer ID identity, hardened-runtime distribution,
notarization, signed installer/update, corresponding-source publication, or
installed replacement. Those remain named R/T/S36 gates requiring the exact
credentials and update-channel material; no signing secret or external
publication was attempted.

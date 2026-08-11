# Local package permission diagnostic — 2026-08-11

## Result

The four repeated `write: Permission denied` lines are emitted by the
system `/usr/bin/pkgbuild` binary, not by PXEase signing, staging, or
installer scripts. The host is macOS 27.0 build `26A5406e`; the tool reports
`pkgbuild version 883`, and the selected Xcode toolchain is Xcode 27.0 beta 5
build `27A5237l`.

The warning is reproducible with a minimal valid macOS bundle containing only
`Contents/Info.plist` and a test executable. It is also reproduced with both
`pkgbuild --component` and the local `pkgbuild --root` form. A retained sample
of the process shows the warning is emitted during PackageKit's BOM copier,
through `BOMCopierCopyWithOptions` and `_copyAppleDoubleToArchive` while
serializing AppleDouble metadata.

The affected metadata is macOS's protected `com.apple.provenance` extended
attribute. On this host, `xattr -c` and `xattr -d com.apple.provenance` return
success but the attribute remains. The Apple Developer Forums record the same
macOS behavior; removing it would require weakening System Integrity
Protection, which is out of scope for PXEase.

Reference: [Apple Developer Forums — `com.apple.provenance` cannot be removed
on current macOS](https://developer.apple.com/forums/thread/723397).

## Security decision

The local lane must retain `--ownership recommended`. An isolated probe shows
`--ownership preserve` suppresses the four lines, but its BOM records the
invoking user's ownership instead of the required root-owned system payload.
That is not an acceptable package fix. Staging on a separate APFS or HFS+
volume and using `COPYFILE_DISABLE` do not remove the warning.

`Scripts/build-local-helper-installer.sh` therefore retains the complete raw
`pkgbuild` output and classifies exactly four bare `write: Permission denied`
lines as the macOS 27 PackageKit provenance diagnostic. Any other permission
line, or any count other than four, fails closed. The four lines are not
hidden, and the package is not promoted to final acceptance on this evidence
alone.

## Reproduction commands

```text
/usr/bin/pkgbuild --tool-version
/usr/bin/what /usr/bin/pkgbuild
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  /Applications/Xcode-beta.app/Contents/Developer/usr/bin/xcodebuild -version
man pkgbuild
```

The focused `LocalHelperPackagingTests` contract passes for the classifier,
the retained raw log, and the continued `recommended` ownership mode.

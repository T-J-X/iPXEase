---
name: ipxease-distribution-updates
description: Review IPXease paired installers, disk images, Homebrew Casks and Sparkle 2 updates. Use for local packaging, signed release preparation, update verification and publication boundaries.
---

# IPXease distribution and updates

Read the [distribution plan](../../../Docs/MASTER_ARCHITECT_PLAN.md#32-native-packaging-and-updates)
and `Scripts/publish-update.sh`. Preserve the `IPXease.app` bundle identifier
`dev.pxestudio.app` and paired LaunchDaemon `dev.pxestudio.daemon`. Keep signing
credentials, installer output and archived evidence outside source patches.

## Check the intended action

- Use `make check-portable-source` for inert fixtures. Review the local plan
  with `./Scripts/publish-update.sh --mode local --dry-run`. These checks
  establish no signature, installation or network result.
- For a private Mac package, check the paired CDHashes and architecture slices
  from `Scripts/build-local-helper-installer.sh`. Local mode stages a private
  installer and unsigned disk image. Keep them private.
- For an authorized release, require a clean reviewed commit, explicit version
  and increasing build, Developer ID Application and Installer identities,
  matching team, notary profile and the existing Sparkle key. Stop on missing
  inputs. Never fall back to local signing.
- Keep publication separate. Only an explicitly authorized GitHub release
  may use `--publish-github`. Do not mirror artifacts into another project.

## Verify one release

1. Inspect `project.yml` and `Sources/PXEStudioApp/StudioUpdateConfiguration.swift`.
   Sparkle 2.9.5 has a pinned public key and an empty default feed. Keep the
   feed unset pending approval. Check the selected HTTPS feed, download prefix,
   Cask homepage and built Info.plist. Reject embedded credentials, query
   strings and fragments. Verify the existing owner-only key against the
   public pin using `Scripts/setup-sparkle-keys.sh --check` on the signing Mac.
   Never initialize, rotate or export a key as a diagnostic.
2. Inspect only the selected run under `dist/releases/`. Require the universal
   app, corresponding source, notarized update ZIP, signed and notarized
   installer and verified DMG. Check identities, receipts, payload digests,
   catalog reader compatibility and interrupted upgrade recovery.
3. Trace the Cask from `Packaging/Homebrew/Casks/ipxease.rb.in` through
   `Scripts/generate-homebrew-cask.sh --verify` to the run's `assets/ipxease.rb`.
   Check the generated Ruby syntax, DMG digest, embedded package path and
   removal safeguards. Preserve the template.
4. Treat the appcast signature attribute as a structural check only.
   Confirm the publisher runs `Scripts/verify-update-archive.swift` against
   the exact ZIP, pinned public key, expected URL, version and build. Require
   a single release, matching length and a valid signature over those bytes.
   Recheck source identity and all staged digest files before handoff.
5. Record observed results separately for source checks, actual signing,
   installation, authenticated update and any authorized publication.

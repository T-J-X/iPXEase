# Change Phase C — User-level data plane (Phase B completion)

- Commit: (this phase — see git log)
- Date: 2026-08-16
- Program: PXEase in-app architecture; handover `Docs/HANDOVER_FOR_NEW_CHAT_2026-08-16.md` section 4.C
- Preceded by: `9ec2796` (B hotfix), `c3a49f9` (B admission wiring)

## What shipped

The runtime's Start now works from the **in-process lane**: dnsmasq (proxyDHCP
4011) and the bundled HTTP helper spawn **as the current user** — no
`_pxestudio` privilege drop, no root requirement. The root daemon lane keeps
its strict `_pxestudio` drop identity. TFTP (privileged port 69) is NOT
served by the user lane; it belongs to the mini-TFTP runner (next phase, D).

## Files changed

- `Sources/PXECore/DNSMasqConfigRenderer.swift` —
  `DNSMasqProxyConfiguration.runsWithoutPrivileges` (Codable, default false).
  The user lane declares its identity explicitly EMPTY and the renderer omits
  `user=`/`group=` and `enable-tftp`/`tftp-root=`; the proxyDHCP + HTTP boot
  chain lines are unchanged. The drop lane still requires exactly
  `_pxestudio` (mixed states fail closed).
- `Sources/PXEServiceKit/ServiceIdentity.swift` —
  - init relaxed: any non-root local account (uid/gid > 0, ASCII names);
    the strict `_pxestudio` checks remain in the root-lane resolver and the
    install contract.
  - `ServiceIdentity.currentUser()` (numeric round-trip validation).
  - `httpPrivilegeDropArguments` returns `[]` when the process already runs
    as the identity (user lane); the `--run-as-user/--run-as-group` args
    remain for the root-lane drop.
  - `SystemServiceIdentityResolver.resolve()` branches on `geteuid()`:
    non-root → current user; root → the existing strict `_pxestudio` path.
- `Sources/PXEServiceKit/DNSMasq.swift` —
  `ProxyDHCPConfiguration.runsWithoutPrivileges` (Codable, default false);
  the renderer passes empty service names in the user lane.
- `Sources/PXEServiceKit/DaemonServiceRuntime.swift` —
  - removed the `geteuid() == 0` Start guard (the lane contract now comes
    from the identity resolver);
  - `runsWithoutPrivileges: serviceIdentity.userID == geteuid()` on the
    proxy configuration.
- `Sources/PXEStudioApp/InProcessStudioService.swift` — resolves the bundled
  HTTP helper explicitly from the app bundle
  (`Contents/Library/LaunchServices/PXEHTTPServer`) and passes
  `httpExecutableURL` to the runtime (the daemon-lane sibling heuristic
  resolves to `Contents/MacOS/PXEHTTPServer` in the app and would fail).

## Tests

- `Tests/PXECoreTests/RendererTests.swift` — `rendersUserLaneConfiguration`
  (no drop lines, no TFTP, proxy/HTTP chain intact at port 9090; mixed
  identity states rejected).
- `Tests/PXEServiceKitTests/ServiceIdentityTests.swift` — identity contract
  reworked for the two-lane model (`currentUser()` resolves + empty drop
  args; a foreign identity still drops; the resolver branches on euid);
  `userLaneDNSMasqRendering` (proxyDHCP + HTTP only).
- Full suite: only the pre-existing flip-era failure groups remain.

## Verification

- `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer swift test`
  — green outside the pre-existing set.
- `./Scripts/build-local-helper-installer.sh` — completed. Candidate
  `PXEStudio-local-helper-0.1.0-1-20260816T081347Z.pkg`; app CDHash
  `52ac4ec3c0aa91609866ae41d17019a375348fb7`, helper CDHash
  `9d1379384586b19cb6cbe853abb5c1c9ec837949`.
- **Live Start verification is the operator's post-install step**: install
  the candidate, Start from the app (Network & Services), and confirm the
  backend reports dnsmasq (4011) + HTTP (8080/9090) running as the user —
  `ps -o user= -p <dnsmasq pid>` should show the operator's account, not
  `_pxestudio`. No QEMU/server starts during the implementation pass.

## Post-install hotfix (live Start gate)

The operator's live Start check surfaced a gate bug: `StudioAppModel.preflightState`
treated advisory findings (`.warning`) as blocking, and additionally demanded the
Router DHCP check be `.passed` — but the operator's router omits its DHCP server
identifier, so that advisory finding can never pass and Start stayed permanently
gated (the engine itself labels these findings "Advisory", non-blocking).

Fix: only `.failed` findings block Start; advisory findings (router DHCP server
identifier, unreadable firewall state in the in-process lane) stay visible in
Diagnostics but never gate the data plane. The Router DHCP requirement accepts
`.passed` or `.warning`. Regression test: `advisoryFindingsDoNotGateStart`
(HealthTelemetryPresentationTests). Candidate rebuilt below.

## Human gates

1. **RB7-HG-HELPER-ADMIN install gate** — operator installs the candidate
   (`sudo installer -pkg ... -target /`) after this phase's build.
2. **HF/Gemma gate** — unchanged from phase A-NEXT.

## Next phases

- D — mini-TFTP runner (Phase C): installPayload on the runner surface;
  sealed read-only payload; delete the peer-pair/management-owner/
  `_pxestudio` machinery; skippable onboarding + add-ISO first-class.
- E — Advanced mode (Phase D), F — finish (Phase E).

# PXEase R0 live Pass 06 handover — 2026-08-23

## Disposition

Pass 05 is finished as an adjudication and is closed at the next Human Gate.
Its qualification status is **`BLOCKED / HUMAN_GATE`**, not PASS: the live
product does not currently publish the requested Ubuntu profile as an
automated unattended route, so no zero-touch Linux transaction was started.

This handover supersedes the stale next-action wording in
`Docs/PXEASE_R0_LIVE_PASS_04_HANDOVER_2026-08-22.md` that says Pass 04 has not
been executed. It does not rewrite that historical document or any historical
evidence. Pass 04 is accepted below from its completed transaction and cleanup
records.

## Starting prompt for the next foreground Codex task

```text
PXEase R0 / Codex Luna Runbook V13 — PASS 06

Use the V10/V11/V12/V13 authority stack and this live Pass 06 handover:
/Users/terry/Documents/PXE/Docs/PXEASE_R0_LIVE_PASS_06_HANDOVER_2026-08-23.md

Pass 04 is accepted. Pass 05 closed BLOCKED/HUMAN_GATE because the live
profile 964DFC34-D43A-4BF3-8347-663F17E2979C is manual and disabled, with no
hash-bound Ubuntu unattended bundle. Do not direct-edit SQLite, hand-build a
hidden session route, or infer zero-touch success from the historical Pass 05
capture. First provide a product-owned Ubuntu autoinstall configuration bundle,
active recipe-pack binding, qualified production publication path, and a fresh
installed candidate identity. Then remeasure all identities and stop at the
next Human Gate before any bridged QEMU transaction. Never request or record a
sudo password.
```

## Authority and execution context

- Authority: V10/V11/V12/V13 stack, with live measured state and this handover
  taking precedence over stale handovers.
- Executor: official ChatGPT macOS desktop app, Codex surface, one foreground
  canonical conversation.
- Model/effort: `gpt-5.6-luna`, HIGH GUI effort.
- Policy: approval `on-request`; web search disabled; zero enabled MCP servers;
  no delegation, plugins, dynamic tool suggestions, `--yolo`, or dangerous
  bypass.
- The V13 `pxease-release-evidence` skill was used for identity binding,
  append-only evidence, status adjudication, and provenance separation.
- Repository at adjudication: clean `master`, equal to `origin/master`;
  source HEAD `4710c0d574316f09ba210a976a8b73eaf7d97097`.
- The source HEAD is a harness-only successor to the installed product
  candidate: it raises the QEMU launcher memory validation ceiling from
  16,384 MiB to 20,480 MiB. The installed app/helper remain the Pass 04
  candidate built from source `5c5084ef90a473425bb1c572805f5da9ef2705f4`.
  Do not claim installed-binary exact-tip closure until rebuilt and rebound.

## Accepted Pass 04 predecessor

Pass 04 is accepted as the predecessor for this pass.

| Item | Accepted value |
|---|---|
| Evidence root | `/Users/terry/Documents/PXE-Evidence/2026-08-22/pass04-s21-s22-attended-uefi-cocoa-httpfix-5c5084e-20260822T214326Z` |
| Completion record | `pass04-completion-record.json`; SHA-256 `d7280a11cd3ccd60ca7e2319bd6b453b3e4fe3b07b8d7c43a98e68d7db1e7d2f` |
| Cleanup addendum | `pass04-cleanup-addendum.json`; SHA-256 `61f78a64f297d308931af7693d4d7993f940d9a690d7c715ef5a377a17979846` |
| Result | `COMPLETE`; S21 current UEFI PXE/data-plane and S22 attended install/local-disk reboot accepted |
| Source at transaction launch | `5c5084ef90a473425bb1c572805f5da9ef2705f4` |
| Image | `DC150B4A-26CA-4D34-885A-35379FBE5543`; Ubuntu 24.04.4 desktop amd64; 6,655,619,072 bytes; SHA-256 `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e` |
| Pass 04 profile | `DEE9674D-F04C-4465-8825-567268CC0DCC`; attended UEFI; `install_mode=manual` |
| Client/server | MAC `52:54:00:12:34:78`; lease `192.168.68.122/24`; server `192.168.68.107`; interface `en7` |
| Firmware/client | OVMF `uefiX64`; QEMU 11.1.0 SHA-256 `27ff429fffac522097bfb5cc02620f726d2aeaaac04019bc10c906fd64e5360b`; OVMF CODE SHA-256 `b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d`; VARS template SHA-256 `5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e`; NIC ROM SHA-256 `26be36901db7f8181c306cc62bd74891d8646528965a78e40cceadba5dd7c8e7` |
| Boot policy | `-boot once=n`; no NIC/disk bootindex; automatic local disk after the attended install |
| Cleanup | PASS; transaction processes/listeners/QMP runtime removed; helper and retained disk preserved |

The Pass 04 manifest SHA-256 is
`f849730bbd7250b9600f0f6e81797d1506af4a44674dc42d36c61daabf731965`.
Its QEMU effective-argv SHA-256 is
`8cdcbca9ed0d89995e56a334d49f920eb40b15fb4d395f2762938a25f3bdf246`, QMP
runtime SHA-256 is
`36d6dabf465a0c3def5542ff87cb4ec636f1895f509a3df7acbfb4c7cf34265d`, and
serial SHA-256 is
`5e61b6cfc07d00302ce55b8b7a3b55cfb2aa0c6bf6bc33d78612d2832515ae2e`.

## Exact requested Pass 05 route and current measured state

The requested route is bound to:

| Dimension | Measured value |
|---|---|
| Image UUID | `DC150B4A-26CA-4D34-885A-35379FBE5543` |
| Image path | `/Users/terry/Library/Application Support/PXEase/Library/Images/DC150B4A-26CA-4D34-885A-35379FBE5543.iso` |
| Image identity | Ubuntu 24.04.4 desktop amd64; 6,655,619,072 bytes; SHA-256 `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e`; catalog state `ready`; source and extracted integrity verified |
| Requested profile UUID | `964DFC34-D43A-4BF3-8347-663F17E2979C` |
| Live profile row | name `Ubuntu`; `install_mode=manual`; `enabled=0`; `is_default=0`; revision `5`; automation adapter/bundle path/bytes/digest all NULL |
| Active recipe pack | `org.pxestudio.core` `1.1.0`; manifest SHA-256 `98c6fc62538628fb915fd3c3bd7b5dcc1af0f18169913f06375e7980f291ad92`; lifecycle `active`; support-assets count `0` |
| Server baseline | helper PID `12458`, `PXEStudioDaemon --runner-only`; no UDP 67/69/4011 listeners; no transaction HTTP listener; `en7`/`192.168.68.107` and default router `192.168.68.1` observed |
| Current app | `dev.pxestudio.app`; executable SHA-256 `a4737417bdd745f8f387090988eb304a9acf09010152170170dcfd161aa3968c`; CDHash `ff38ca029c0d52dc854b31174c8256a83da5f321` |
| Current helper | `dev.pxestudio.daemon`; executable SHA-256 `edee47ed4527601e11e45ec4ef1ec81e5902a85996bf7bf1501b4e56985e3d44`; CDHash `0f83674fce210a97eef7bf55f3cb72214f89c8f4` |
| Current HTTP/dnsmasq binaries | HTTP SHA-256 `84c4373dd9b4484794edc54e1a610017870091204df77fc8447942899a954215`; dnsmasq SHA-256 `91b4e7096d977f71e44e6f60c2a5947b2db385833efd33c5694e4db1eea1c9e1` |

The current catalog contradicts the operator’s intended label “automated
unattended 964… Ubuntu”. That intent is retained as requested scope, but it is
not evidence that the product has been configured or qualified.

## Why the route is blocked

The live product and source agree on the following fail-closed boundaries:

1. `BootProfile.validateForPersistence()` requires an automated profile to
   carry a hash-bound configuration reference. The live row carries none.
2. `CatalogMetadataStore` requires the profile’s adapter, exact image recipe
   pack, active pack manifest digest, and matching `recipe_pack_asset` row.
   The active Ubuntu pack has no support assets, so no current product-owned
   bundle can satisfy that binding.
3. `AutomatedInstallAdapter.publicationBlockReason` is permanently
   `adapterNotQualified`; production automated PXE publication is explicitly
   unavailable until security, recovery, VM, and physical qualification is
   complete.
4. `BootScriptPublisher` renders the ordinary Ubuntu kernel/initrd profile
   entry and does not pass `unattended: true` for an automated profile. Its
   `/unattended/<UUID>/user-data|meta-data` handling is a short-lived session
   endpoint, not a persisted catalog profile route.
5. `UnattendedSessionManager.registerSession` has no production call site in
   the current source search. The retained `Library/Unattended/E5A5…` files are
   historical residue from an earlier diagnostic fixture and cannot close the
   current route.

Therefore enabling the row by direct SQLite editing, inserting the historical
session UUID into a new launch, or treating the 2026-08-19 historical PASS as
current would violate the runbook’s product-qualification and provenance rules.

## Historical Pass 05 evidence

The two 2026-08-19 Pass 05 roots remain immutable historical evidence:

- `/Users/terry/Documents/PXE-Evidence/2026-08-19/pass05-linux-zero-touch-20260819T071500Z`
  failed before service start because its generated iPXE script referenced a
  route outside its generation manifest.
- `/Users/terry/Documents/PXE-Evidence/2026-08-19/pass05-linux-zero-touch-20260819T072200Z`
  records an older `PASS` claim, but has null selected image/profile fields,
  old source/app/helper identity, and old authority. It cannot transfer to the
  current candidate or close the current Pass 05 route.

The retained Ubuntu unattended payload under
`Library/Unattended/E5A5E050-0005-4000-8000-000000000005` is likewise historical
and is not promoted to current evidence.

## Five Pass 05 checkpoints

### 1. COMPLETE since previous checkpoint

- Pass 04 predecessor accepted from its completed transaction and cleanup
  records.
- Requested image/profile UUIDs bound to current catalog and media.
- Current source, app/helper, recipe pack, profile row, helper state, network
  interface, listener state, and historical evidence were remeasured.
- V13 validator passed: schema, package checksums, adminless Swift typecheck,
  syntax, and overlay integrity.
- V13 host preflight passed: official ChatGPT/Codex bundle detected, Xcode 27.0
  / SDK 27.0 recorded, skill audit passed, zero enabled MCP servers, clean Git.
- Fresh append-only preflight root created; no service, QEMU, sudo, or packet
  capture was started.

### 2. CURRENTLY RUNNING

None. The pass is stopped before transaction launch. The persistent helper is
expected and remains running; no transaction process or data-plane listener is
owned by this pass.

### 3. STILL OPEN / NEXT

The product must supply and qualify a real Ubuntu automated route for profile
`964DFC34-D43A-4BF3-8347-663F17E2979C`, including:

- product-owned `ubuntuAutoinstall` configuration bundle;
- active recipe-pack support asset with exact path, byte count, and SHA-256;
- image/profile/pack digest binding persisted through the normal product
  mutation path;
- publication adapter that emits the unattended route and is qualified for
  security, recovery, VM, and physical behavior;
- rebuilt/reinstalled candidate with source identity closed at the transaction
  source tip; and
- fresh five-checkpoint zero-touch evidence proving transient PXE, automatic
  install, reboot, local-disk selection, and first-boot marker.

### 4. BLOCKED / HUMAN GATE

| Field | Required value |
|---|---|
| Operation | Add/qualify the product-owned Ubuntu autoinstall bundle and publication adapter, persist profile `964…` through the normal UI/service mutation, rebuild/reinstall the exact candidate, then run one bounded unattended Ubuntu transaction on a fresh disposable disk |
| Identity | Image `DC150…`; profile `964…`; active pack `org.pxestudio.core` `1.1.0` plus a new exact support asset; source/app/helper/package/firmware/QEMU/client identities must be freshly rebound |
| Exposure | `en7`, `192.168.68.107/24`, LAN DHCP/ProxyDHCP/TFTP/HTTP exposure to other clients; do not start until the operator confirms the LAN window |
| Risk | Product mutation and candidate replacement; disposable guest disk will be written; PXE service can affect other clients if they select the menu |
| Rollback | Revert the normal catalog mutation to the prior profile, stop the service through the product UI, remove only transaction-owned QEMU/runtime/listener state, and retain evidence; do not direct-edit or delete historical roots |
| Cleanup | Transaction-owned QEMU, QMP socket/runtime directory, temporary publication/session, listeners, and disposable disk handling must be recorded; preserve the persistent helper and approved retained artifacts |
| Evidence destination | `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-linux-zero-touch-964-unattended-<fresh-UTC>/` |
| Decision | Human must provide/approve the exact product-owned bundle and candidate replacement, then explicitly authorize the bounded bridged transaction; no sudo password is requested or recorded |

### 5. Latest evidence path + validation result

Fresh adjudication root:

`/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-adjudication-4710c0d-20260822T232911Z`

Root manifest SHA-256:
`c1a5bc835c396cccb6d6d26c23c49445550d07b21b8ff3e5adfc21ad7d688f88`.

The preflight snapshot recorded source HEAD `4710c0d…`, helper PID 12458,
no UDP PXE listeners, the `en7` route, and the current sharing state. Its
`preflight-manifest-commands.txt` also preserves the nonzero state-directory
permission result (`Permission denied`) without converting it into a product
claim.

Validation results:

- V13 `validate_v13.sh`: PASS.
- V13 `preflight_v13.sh`: PASS; zero enabled MCP servers.
- First Swift test attempt: environment failure writing the existing workspace
  `.build` tree (`Operation not permitted`).
- Fresh scratch Swift build: compiler/build completed, but test loader exited
  nonzero because `PXEStudioIntegrationTests` could not load
  `@rpath/Sparkle.framework/Versions/B/Sparkle`. This is a loader/environment
  failure, not a product qualification result.
- No current Pass 05 transaction result exists; outcome remains
  `BLOCKED / HUMAN_GATE`.

## Preserve / supersede instructions

- Preserve all Pass 04 and historical Pass 05 roots exactly; do not overwrite
  manifests, serial, QEMU argv, QMP, screenshots, or old claims.
- Use this Pass 06 handover as the live next-task authority. The old Pass 04
  handover is historical and its “Pass 04 has not yet been executed” sentence
  is superseded by the accepted completion record above.
- Do not change the live profile by direct SQL. The next task must use a
  product-owned mutation and record its complete before/after identity.
- Do not promote the retained unattended session files or 2026-08-19 PASS
  claim. They are useful historical diagnostics only.
- Preserve both nonzero Swift outcomes and classify them as environment/loader
  failures until a clean, loader-capable test run is separately completed.

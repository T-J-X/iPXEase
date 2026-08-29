# W18: Release and download pipeline

## Copy-ready starter prompt

You own public/account release metadata, signed artifact storage adapter, download eligibility/link issuance, release notes, and available/paused/recalled states. Work mostly unattended and never manufacture native release proof.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Implement a fail-closed release manifest and download experience integrated with the native signing/notarisation/Sparkle evidence contract. Support immutable artifacts, hashes/signatures, eligibility, short-lived links, resumable downloads, release notes, recall/pause, and rollback without treating hidden URLs as DRM.

### Unique context

The native app is unfinished. Existing repository build/tests do not automatically prove a customer release. A release becomes `available` only after architecture/OS/file size/hash/signing/notarisation/appcast/install/launch/reviewer evidence. The website CTA remains prelaunch otherwise. Licence eligibility comes from W17 projection.

### Required reading

Read docs 00, 03–09, 11, 12, 14; native release/security/Sparkle docs and current scripts without editing them; W03/W05/W07/W17 contracts; security, API/web review, best practices, performance, SEO, accessibility and webapp-testing skills.

### Skills/tools/agents/MCPs/internet

All installed skill families in doc 11 are available; read used skills fully. Use object-store fake/S3-compatible SDK, checksum/signature/notarisation tooling read-only, HTTP range/download tests, MDX/SEO/a11y/browser tests, official Apple/Sparkle/storage docs and internet research, and read-only release/security reviewers. Vercel/GitHub/Sentry project-scoped, Neon read-only/preview, no production storage/vendor writes without owner. New skills need `project-skill-audit` and an official-first secure lock; do not upload binaries to third parties casually.

### Version policy and exclusive ownership

Use the locked AWS SDK/MDX/Next stack and W03/W05 contracts. Own `src/features/releases/**`, public `/download`, public `/release-notes/**`, and release/artifact API paths assigned by the map. Expose the authorised account-download action/DTO for W14, but do not edit `/account/downloads` or other W14 UI. Do not edit native app/release scripts, licensing W17, content schemas, db migrations/contracts, packages, or root config.

### Deliverables

- Typed release-manifest validation/publish selectors and `draft/candidate/available/paused/recalled` state machine.
- S3-compatible fake/production adapter with immutable/version-addressed object keys, metadata, signed URL and no credential leakage.
- Public `/download` and release notes from W03 data; account eligibility/download action for W14.
- Version/date/macOS/architecture/size/SHA-256/signing/notarisation/Sparkle/known-limitation evidence rendering only when approved.
- Release publication/recall/pause/rollback commands requiring appropriate admin/service authority and audit.
- Range/HEAD/content disposition/type/cache/security headers and expiration/retry handling.
- No-compatible-build, provisioning, object-store outage, revoked entitlement, recalled release states.
- Future native updater contract without embedding website session/query credentials.

### Required checks

Manifest/schema/evidence failure tests; artifact hash/size/substitution/content-type/range/resume; signed URL expiry/replay/scope; entitlement/ID tamper; available/paused/recalled/rollback; 404/status/SEO/structured data; 320–desktop/zoom/axe/keyboard; performance/media; no secrets/tokens in URLs/logs/history/referrers; native evidence paths resolve read-only; integration fake and authorised staging only.

### Stop conditions

Never mark a release available, upload/delete/recall production artifact, claim macOS/architecture/signing support, or change native pipeline without accepted evidence/owner authority. Use prelaunch/paused and report missing gate.

### Handoff

Report routes/manifest/adapter/states, evidence requirements, storage/security/download tests, skills/tools/MCPs, new skill audit, staging/production blockers and W03/W14/W17/W20/W28 integration requests.

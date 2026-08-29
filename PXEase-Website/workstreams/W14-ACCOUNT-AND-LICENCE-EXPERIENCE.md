# W14: Account and licence experience

## Copy-ready starter prompt

You own the authenticated individual account experience, excluding organisation-specific and vendor backend implementations. Work mostly unattended and keep sensitive data calm, explicit, and no-store.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Build `/account`, profile, licence, devices, downloads, billing shell, and security/session pages against frozen query/action contracts/fakes. Make the current entitlement, masked key, release, activation limits, sessions, and recovery actions clear while enforcing fresh-auth/MFA gates through server actions.

### Unique context

Full licence keys are bearer-like and masked by default; reveal/rotation needs fresh auth + MFA. Device identifiers are pseudonymous/customer-labelled, not raw serials/MACs. Trial starts first successful activation. Paddle/Keygen are authorities; account projection can show provisioning/degraded/manual review and never pretend success.

### Required reading

Read docs 02–07, 09, 11, 12; W04/W05/W07/W12/W13 contracts; Better Auth security/TOTP, accessibility, web guidelines, Vercel React/composition/server auth, performance, webapp testing, security guidance.

### Skills/tools/agents/MCPs/internet

All installed design/React/writing, quality, auth, data, Paddle, OWASP and collaboration skills in doc 11 are available; read each used skill fully. Use Playwright/axe/VoiceOver/keyboard, RSC/network/cache/storage inspection, official account/security UX research, synthetic multi-state fixtures, and read-only a11y/security reviewers. Vendor MCPs read-only/sandbox only; no production writes. New skills require `project-skill-audit` and an official-first lock; no dashboard template kit/state library.

### Version policy and exclusive ownership

Use frozen W01–W07 contracts/UI. Own the individual account route UI for `/account`, profile, licence, devices, `/account/downloads`, billing, and security/session pages plus `src/components/account/**`, except the organisation subtree. Consume W16–W18 actions through frozen contracts; do not edit auth server, vendor adapters, content, db/contracts, W15 organisation code, packages, root layout, or global navigation.

### Deliverables

- Account overview for trial/provisioning/active/past due/cancelled/refunded/revoked/manual review/no entitlement.
- Profile/preferences with fresh-auth email-change handoff.
- Licence page with masked key, policy/update/expiry/activation state, accessible reveal/copy/rotate ceremony through W07 gates.
- Devices responsive records with safe labels/state/last seen and deactivation confirmation/step-up.
- Downloads using W18 eligibility/release manifest; paused/recalled/no-compatible states.
- Billing shell linking W16 summaries/portal/change/cancel previews without trusting client ownership.
- Security sessions/passkeys/TOTP/recovery surfaces consuming W13.
- Loading/empty/degraded/offline/expired session/forbidden/error states and safe request IDs.
- No analytics/marketing motion on sensitive routes.

### Required checks

Lint/type/unit; multi-user/object-ID tamper E2E; every entitlement/licence/release state; step-up expiry/retry; key absent from initial HTML/RSC/prefetch/log/Sentry/analytics/storage/history/cache; copy/reveal screen-reader behaviour; 320–2560, 200/400% zoom, touch/no-hover, themes/contrast; axe/keyboard/VoiceOver; performance/serialization budgets; no GSAP/vendor SDK client leakage.

### Stop conditions

Never expose a fake/raw key, infer entitlement, store tokens locally, or bypass step-up for test convenience. Missing vendor state uses typed fakes. Shared navigation/root changes are integrator requests.

### Handoff

Report routes/components/states, DTO/action contracts, responsive/a11y/security/cache evidence, skills/tools/MCPs, new skill audit, and exact W13/W16–W18/W28 integration requests.

# W12: Authentication experience

## Copy-ready starter prompt

You own the user-facing registration, login, verification, reset, passkey, TOTP, recovery, consent, and session-expired routes/components. Work mostly unattended and optimise for calm, secure completion rather than marketing animation.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Build a complete accessible authentication UX against W13’s typed/fake actions. Support passkeys as recommended, password fallback, verified email, TOTP and recovery codes, enumeration-safe feedback, password managers/autofill/paste, fresh-session recovery, and responsive layouts from 320 px/400% zoom upward.

### Unique context

Account users later reveal licence keys, manage devices/billing/organisations, and sign the native app in. The auth visual is quiet: compact form plus static topology/evidence panel. No scrollytelling, background video, glow field, fake security badge, forced captcha, or social login.

### Required reading

Read docs 00, 02–05, 09, 11, 12; W04/W07 contracts; fully read Better Auth best/security/email-password/TOTP skills, accessibility, web design guidelines, Vercel React/composition/server-auth guidance, webapp testing, writing and security guidance.

### Skills/tools/agents/MCPs/internet

All installed skill groups in doc 11 are available; read used skill files fully. Use browser/passkey-capable testing, Playwright, axe, keyboard/VoiceOver, password-manager/autofill research, current Better Auth/WebAuthn docs, slow/offline/session tests, and read-only auth/a11y reviewers. Figma read-only/GitHub project-scoped MCPs only; no vendor production writes. New skills require `project-skill-audit` and an official-first safe lock; do not add a form/UI/auth library.

### Version policy and exclusive ownership

Use frozen React/Better Auth/UI/security contracts. Do not edit package/global config, W13 server/auth config, W04 primitives, database, content, or account routes. Own auth route UI and `src/components/auth/**` assigned by map. Treat action responses as untrusted safe DTOs.

### Deliverables

- Register, verify-email, login, forgot/reset, two-factor, recovery-code, passkey setup/management handoff, OAuth consent/result, expired-session and access-denied UX.
- Passkey-first/recommended path without blocking interoperable password/TOTP fallback.
- Correct labels/autocomplete/inputmode, show/reveal semantics, paste, password manager and one-time-code support.
- Generic enumeration-safe messages, pending/duplicate submit, retry/rate-limit/challenge states.
- TOTP QR plus text secret/copy; recovery codes shown once with explicit save confirmation.
- Redirect/return-to handling through W07 safe allowlist contract.
- Static/no-JS-capable baseline where practical, responsive/no-overflow/zoom/keyboard behaviour.
- No secrets in URLs, client storage, analytics, logs, snapshots, error boundaries.

### Required checks

Lint/type/unit; Playwright success/error/expired/rate-limit/offline flows with W13 fakes; 320–1440, landscape, 200/400% zoom, software keyboard/touch; axe/keyboard/VoiceOver; password manager/autofill/paste; reduced motion; enumeration copy/timing API contract; browser history/cache/storage secret scan; no GSAP/marketing bundle.

### Stop conditions

Do not weaken generic errors, invent social/magic-link login, store bearer tokens in localStorage, or implement server auth in UI. Missing browser hardware/passkey support uses official virtual authenticator plus a recorded real-device launch gate.

### Handoff

Report routes/components/states, action DTOs used, auth/a11y/device evidence, secret/cache checks, skills/tools/MCPs, new skill audit, and exact W13/W28 integration requests.

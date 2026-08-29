# Quality, responsive, and launch gates

## Quality definition

The site is not complete when pages render. It is complete only after repeated integrated passes prove product truth, interaction, responsive behaviour, accessibility, security, performance, commerce/licensing reliability, and recovery on representative devices.

## Required state inventory

Every applicable route/component covers:

- default, hover, focus, active, disabled;
- loading, empty, partial, success, warning, degraded, error;
- long/short copy and 30% text expansion;
- unauthenticated, insufficient role, expired session, stale fresh-auth window;
- trial/provisioning/active/past due/cancelled/refunded/revoked/manual review;
- available/paused/recalled/no compatible release;
- online, slow network, offline/retry, duplicate submit;
- reduced motion, increased contrast, forced colours, reduced transparency;
- custom not-found and global error recovery.

## Responsive viewport matrix

Automated screenshot/reflow tests use at least:

| Class                 | CSS viewport |
| --------------------- | ------------ |
| smallest supported    | 320 × 568    |
| compact phone         | 360 × 800    |
| modern phone          | 390 × 844    |
| large phone           | 430 × 932    |
| phone landscape       | 844 × 390    |
| small tablet          | 768 × 1024   |
| tablet landscape      | 1024 × 768   |
| small laptop          | 1280 × 720   |
| standard desktop      | 1440 × 900   |
| large desktop         | 1920 × 1080  |
| ultrawide bound check | 2560 × 1440  |

Also test browser zoom at 200% and 400% where applicable, text-only zoom, dynamic browser chrome/safe areas, software keyboard, touch, coarse pointer, and no-hover media conditions. There must be no accidental horizontal page scroll at 320 px or 400% reflow.

For the art-directed opening, test the full headline, signal aperture, release status, navigation, and primary action as one acceptance unit. Intentional wide-screen cropping is not evidence for mobile: no breakpoint may show a broken word fragment, hide the action below an arbitrary viewport-height gap, or make the signal field look like a loading failure.

For product evidence chapters, capture stepped-scroll states and an animation-disabled/no-JS full page. Content, media labels, and recovery links remain present if observers/triggers never fire; a long blank field is a blocker. Verify sticky navigation and every support/contact affordance never obscure chapter copy, controls, account actions, or the final viewport.

Typography review covers actual line breaks, optical weight, paragraph rag, muted-copy contrast, long technical tokens, font failure, 30% text expansion, and 200/400% reflow. A layout that merely avoids overflow but loses hierarchy or looks like a shrunk desktop is not accepted.

## Browser/device matrix

### Automated each release

- current stable Chromium/Chrome;
- current stable Firefox;
- WebKit/Safari engine through Playwright;
- desktop and mobile emulations with touch/hover differences.

### Real-device/manual before public launch and major UI releases

- current and previous Safari on macOS;
- current Chrome and Firefox on macOS/Windows;
- current iOS Safari on at least one small and one modern iPhone;
- current Android Chrome on at least one compact and one common device;
- iPad Safari in portrait and landscape;
- VoiceOver on macOS and iOS; keyboard-only desktop.

Use BrowserStack/Sauce Labs or a small physical-device lab if local devices are unavailable. Emulation alone is not accepted evidence for Safari form/passkey/viewport behaviour.

## Functional test layers

### Unit

- state machines, pricing/claim/release selectors;
- validators, permissions, masking, dates/currency;
- idempotency and event-order rules;
- security-header builders and safe error mapping.

### Integration

- Better Auth against PostgreSQL;
- Drizzle constraints/transactions/migrations;
- vendor adapters against recorded/official sandbox fixtures;
- outbox leasing/retry/reconciliation;
- email rendering and links;
- release-manifest eligibility and signed URL creation.

### Contract

- Paddle webhook signature and event schemas;
- Keygen request/response/signature and state mapping;
- native OAuth/API OpenAPI/problem details;
- content/claims/media schemas;
- catalogue ID/environment mapping.

### End to end

- register → verify → passkey/MFA → trial → licence → activation projection → download;
- purchase each offer in Paddle sandbox → provision Keygen licence → account display;
- renewal, plan preview/change, period-end cancellation, past due, refund, chargeback;
- login/recovery/session revoke/account deletion;
- organisation invite/role/billing/device boundaries;
- key reveal/rotation/deactivation with step-up;
- release available/paused/recalled;
- support contact success/rate-limit/provider-degraded paths and approved/draft legal-content gates;
- 404, global error, offline/degraded, retry, expired session.

## Accessibility gate

- WCAG 2.2 AA criteria mapped to components/routes.
- axe has no critical/serious issues, but automation is not the gate by itself.
- Logical keyboard order, visible/unobscured focus, skip link, landmarks, headings.
- Forms have labels, instructions, error summary/announcement, autofill and paste support.
- Dialog/menu/popover focus and dismissal are manually verified.
- Screen-reader flows cover registration, login, MFA, key reveal, device removal, checkout handoff, billing, and 404.
- Status, charts, topology, and motion have equivalent text.
- Session-timeout warnings allow extension and do not discard safe work.
- No timing/motion interaction violates reduced-motion or seizure guidance.

## Performance gate

### Field objectives at p75

- LCP ≤ 2.5 s;
- INP ≤ 200 ms;
- CLS ≤ 0.1.

### Internal lab targets

- marketing LCP < 1.8 s on the defined mobile profile;
- account LCP < 2.2 s with representative server latency;
- INP < 150 ms for navigation/forms;
- CLS < 0.05;
- public initial JS target ≤ 150 KiB gzip, hard review at 180 KiB;
- route CSS target ≤ 60 KiB gzip;
- critical fonts ≤ 110 KiB;
- representative mobile hero ≤ 250 KiB.

Test cold/warm, fast/slow network, CPU throttling, and animation routes. Dynamic import GSAP. Reject third-party scripts or huge image/video assets that breach a budget without an accepted exception and measured user value.

## Security gate

- OWASP ASVS 5 Level 2 mapping and threat model reviewed.
- Secret scan, SCA/licence audit, dependency audit, SBOM.
- Web/API review for XSS, CSRF, SSRF, injection, redirects, cache, headers, file/content handling.
- Multi-user/multi-org object-authorisation matrix.
- Enumeration, brute force, reset, MFA/recovery, session fixation/rotation/revocation tests.
- Webhook forgery/replay/duplicate/out-of-order/ambiguous timeout tests.
- Licence-key exposure checks across DOM, RSC, source maps, logs, Sentry, analytics, browser storage/history/cache.
- Release artifact substitution/hash/signature/recall tests.
- No unresolved critical/high; medium requires owner, rationale, and due date.

## SEO/content gate

- Crawl only public canonical routes; auth/account/API/preview are excluded/noindex.
- Correct status codes: true 404, redirects not soft 404, failures not 200 success pages.
- Unique title/description/canonical, sitemap, robots, social cards.
- Structured data validates and contains no fabricated reviews/offers.
- Links have descriptive text and no broken internal/external destination.
- All current-feature claims map to accepted evidence and screenshots/media approvals.
- Pricing displayed by authoritative data with clear tax/term language.
- Legal/support/release dates and versions are current.

## Custom 404 and error acceptance

### 404

- Next `not-found.tsx` returns 404.
- “No boot route for this address” art direction, with a static packet trace.
- Home, Product, Support, and Account recovery links.
- Focus starts naturally at page content; title announces not found.
- No search suggestion that leaks private routes.
- Tested from malformed nested routes and direct requests without JavaScript.

### Global/route errors

- `global-error.tsx` and relevant route-group `error.tsx` boundaries.
- Safe request ID and retry action; no stack/vendor details.
- Auth/account errors do not reveal protected content before the boundary.
- Loading/error UI preserves layout and does not trap focus.
- Observability captures the failure with PII/key scrubbing.

## Required repeated audit sequence

1. **Packet checks**: each workstream runs its scoped tests before handoff.
2. **Integration pass A**: full static/type/unit/integration/build/E2E after all implementation merges.
3. **Parallel specialist audit**: accessibility/responsive, security/privacy, performance/reliability, SEO/content, contract/data, and visual/brand reviewers produce read-only reports.
4. **Single-owner remediation**: integrator applies prioritised fixes to avoid overlapping edits.
5. **Integration pass B**: repeat all gates on the fixed tree; no relying on prior green results.
6. **Real-device and human pass**: Safari/iOS/Android/VoiceOver/keyboard plus owner visual/content acceptance.
7. **Release candidate pass**: clean environment, production-like config, sandbox purchase/licence journey, rollback rehearsal.
8. **Post-deploy smoke**: canonical/status/404/login/account/checkout-disabled-or-live/download/security headers/metrics.

Any material fix after a pass invalidates the affected evidence and reruns that scope.

## Launch blocker policy

Block launch for:

- unsupported/fabricated claim or screenshot;
- high/critical security/privacy issue;
- broken purchase-to-licence or recovery path;
- licence/payment data leakage;
- inaccessible primary journey;
- broken layout at supported viewports/zoom;
- accidental hero/headline crop, hidden mobile navigation, or obscuring third-party overlay;
- trigger-dependent blank product sections, generic repeated-card composition, or materially unrefined typography on a primary public route;
- missing legal/tax/terms approval;
- unavailable/unverified artifact or rollback;
- repeated Core Web Vital hard-budget failure without accepted mitigation;
- failed test hidden by retry/flakiness rather than diagnosed.

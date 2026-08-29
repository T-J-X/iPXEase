# North star and product contract

## Mission

Build the definitive public home and customer account for **PXEase**: a native Mac control room for preparing, publishing, observing, and diagnosing network-boot workflows. The experience must make a technically difficult domain feel calm and legible without pretending the underlying work is trivial.

The website has two jobs:

1. earn enough trust that the right visitor understands PXEase and starts a trial or joins the release list;
2. give a customer a secure, low-friction place to manage identity, billing, licences, devices, downloads, and organisation access.

It is not a generic SaaS landing page and not a web recreation of the application.

## Settled product facts

These facts come from the native repository’s canonical handoff and design documents and must survive all website work:

- The customer-facing name is **PXEase**.
- The product is a native SwiftUI/AppKit macOS application, not a web wrapper.
- ProxyDHCP is the supported address-allocation mode; the router remains the DHCP authority.
- Launching the GUI does not implicitly start network listeners. Start and Stop are explicit.
- Desired state, prepared state, published state, observed state, and proven client outcomes are separate truths.
- Only current authoritative evidence may appear healthy, online, ready, or green.
- User-owned media is never deleted merely because discovery or reconciliation changes.
- Automation, custom scripts, unqualified image families, and unsupported Secure Boot paths fail closed.
- The application is not finished. Historical local tests and foundations do not prove broad client compatibility or production readiness.

The canonical native context remains:

- `../../Docs/PXEASE_COMPLETE_PROJECT_STATUS_AND_NEXT_CHAT_HANDOFF_2026-08-11.md`
- `../../Docs/design/PXE_STUDIO_DESIGN_SYSTEM.md`
- `../../Docs/Architecture.md`
- `../../Resources/Design/PXEaseIconMaster.png`

## Audiences and jobs

| Audience                    | Primary job                                               | Proof required before conversion                                       |
| --------------------------- | --------------------------------------------------------- | ---------------------------------------------------------------------- |
| Home-lab builder            | Reuse one Mac to make repeatable network-boot experiments | clear workflow, supported-environment truth, low-risk trial            |
| Independent IT operator     | Prepare and diagnose deployment work without a black box  | evidence surfaces, recovery language, commercial terms                 |
| Small-team administrator    | Share access and manage several installations safely      | organisations, roles, transferable activations, billing clarity        |
| Evaluator/security reviewer | Understand trust boundaries before installing             | security page, signed/notarised release evidence, data map             |
| Existing customer           | Recover access and find a licence/download quickly        | calm login, strong recovery, masked key, device and session management |

## Positioning

### Category

Native macOS network-boot control room.

### Positioning statement

For people who need PXE workflows to be understandable rather than magical, PXEase turns preparation, publication, boot evidence, and diagnosis into one native, explicit control surface. Unlike opaque scripts or browser dashboards, it keeps the operational truth visible and fails closed when evidence is missing.

### Message hierarchy

1. **Make network boot make sense.**
2. See the path from source media to a published boot choice and an observed client outcome.
3. Keep authority explicit: the router remains DHCP authority; PXEase starts only when asked.
4. Trust evidence, not green decoration.
5. Try it on a bounded evaluation licence when a verified release is available.

Final copy must be tested with real users and the claims ledger. The lines above are direction, not permission to publish unsupported functionality.

## Experience principles

1. **Evidence before spectacle.** Motion demonstrates a workflow; it never substitutes for proof.
2. **Technical, not hostile.** Use correct terms and progressively reveal detail.
3. **One strong visual idea.** The “Boot Signal” narrative is the site’s signature; every section does not need a trick.
4. **No synthetic trust.** No fabricated logos, testimonials, review scores, user counts, security badges, or screenshots.
5. **No AI-site tells.** Reject gradient blobs, ubiquitous glass cards, oversized vague slogans, feature-bento overload, floating tilted dashboards, meaningless orbiting icons, and copy such as “revolutionise your workflow.”
6. **Account calm.** Login, recovery, billing, and licence actions are quieter than marketing pages and never hide a form behind animation.
7. **Redesign tolerant.** Product captures are versioned content with truthful labels; the website visual identity is not a skin copied from today’s unfinished app.
8. **Accessible by construction.** WCAG 2.2 AA is a definition of done, including reduced motion, zoom, keyboard, VoiceOver, and error recovery.

## Conversion and release states

The primary CTA is controlled by a release manifest, not hard-coded copy:

| Release state  | Primary CTA              | Behaviour                                                                |
| -------------- | ------------------------ | ------------------------------------------------------------------------ |
| `prelaunch`    | Join the trial list      | email capture with consent and double opt-in                             |
| `private_beta` | Request access           | authenticated eligibility form; no public download claim                 |
| `public_trial` | Start 14-day trial       | creates account/eligibility; trial starts at first successful activation |
| `available`    | Download PXEase          | shows verified release metadata and account-aware download               |
| `paused`       | Get release updates      | explains the pause without presenting stale binaries                     |
| `recalled`     | Read the security notice | blocks download and points to remediation                                |

## Commercial decision

The site supports the owner-approved launch recommendation: a 14-day no-card trial, £99 Personal Perpetual, £15/month or £150/year Pro, and Business from £749/year. These prices change only through an explicit owner decision after legal, catalogue, and working-release review. No checkout goes live until catalogue IDs, tax presentation, refund policy, entitlement rules, licence issuance, cancellation, chargeback, and recovery have passed end-to-end sandbox tests.

## Success measures

### Product and conversion

- Qualified visitors can explain what PXEase does after one page scan.
- Trial CTA completion is measurable without session replay or collecting sensitive account data.
- Pricing questions and entitlement differences are answerable from the page without contacting support.
- Existing customers can reach a masked licence, download, or billing action within two meaningful navigations after login.

### Quality

- WCAG 2.2 AA with no critical automated or manual blockers.
- p75 Core Web Vitals: LCP ≤ 2.5 s, INP ≤ 200 ms, CLS ≤ 0.1; stricter lab budgets are in the quality plan.
- No horizontal overflow from 320 CSS px through ultrawide layouts.
- No secrets, full licence keys, session tokens, raw hardware identifiers, or payment data in client storage, analytics, URLs, caches, screenshots, or logs.
- All public feature claims map to accepted native evidence.

## Explicit non-goals

- Building a hosted browser version of PXEase.
- Re-architecting or redesigning the native app in this website project.
- Inventing proprietary DRM cryptography or claiming software is uncrackable.
- Running a custom payment processor or storing card details.
- Launching a CMS, community, affiliate programme, blog farm, or public status page before they solve a demonstrated need.
- Using web animation libraries as a substitute for layout, hierarchy, or copy.

## Definition of ready to implement

Implementation may begin when the foundation task can verify:

- the framework and package graph against the 29 August 2026 lock plan;
- access to a clean branch/worktree;
- approved temporary domain/environment names;
- whether vendor accounts are available or adapters must run against local fakes;
- which native claims have evidence and which remain placeholders;
- ownership of brand typeface and image licences.

Missing vendor credentials do not block local architecture work. They do block live catalogue changes, real email, production licensing, and deployment.

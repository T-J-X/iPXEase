# IPXEase W22 responsive, browser, and visual-brand audit

<!-- cspell:words IPXEase tsgolint safaridriver ScrollTrigger WebKit BrowserStack -->

## Decision

| Field                               | Result                                                             |
| ----------------------------------- | ------------------------------------------------------------------ |
| Packet                              | W22                                                                |
| Status                              | phase_b_complete_report_ready_for_A1_assembly                      |
| Planning baseline                   | P0 at 275b000c155a097966ef8503d9f633d9c84f308a                     |
| Audited candidate                   | I1 at 6570e80a1aa471feca71cd2551d391c11934be38                     |
| Candidate source                    | codex/website-w00-programme-coordinator, supplied by W00           |
| Report branch                       | codex/website-w22-responsive-visual                                |
| Environment                         | Local production build, macOS 27.0 arm64, IPXEASE_VENDOR_MODE=fake |
| Preview or credentials              | None supplied or used                                              |
| Repository write scope              | This report only                                                   |
| Report ready for common A1 assembly | Yes                                                                |
| I1 launch acceptance                | Fail                                                               |
| A1 status                           | Unset by W00                                                       |

I1 remained immutable throughout this audit. It was checked out detached in a
disposable worktree; it was not merged or rebased into the P0-rooted W22
branch. The integrated static, type, unit, integration, contract, foundation,
coverage, build, bundle-isolation, browser, secret-scan, and software-
composition gates supplied by W00 were green. W22 independently reproduced
the production build and browser gate before making visual conclusions.

Two high-severity launch blockers were found: every account route becomes
materially unreadable in the light scheme, and every authentication route
stalls indefinitely when JavaScript is unavailable. A separate mobile hero
collision and the absence of an accepted integrated visual baseline are
medium findings. No implementation, shared configuration, package file,
snapshot, or another report was edited.

## Authority, method, and review inputs

The Phase A method was frozen before I1 existed. W22 read docs 00, 02–04, 09,
11–13, and 15; the W02, W04, and W22 contracts; candidate handoffs; and the
complete selected frontend-design, current web-interface guidance,
accessibility, Core Web Vitals, performance, GSAP performance,
ScrollTrigger, web-application testing, web-quality audit, and review-swarm
skills. Fresh official Vercel Web Interface Guidelines were fetched on
29 August 2026. No extra skill or dependency was installed.

Review-swarm guidance produced four independent read-only passes:

1. responsive layout, reflow, overflow, orientation, and route completeness;
2. engines, forms, touch/no-hover, navigation, focus, fonts, and viewport
   behaviour;
3. typography, product media, visual hierarchy, originality, and brand
   distinctiveness;
4. Boot Signal lifecycle, reduced motion, no-JavaScript/static fallback,
   route cleanup, console signals, and test-coverage gaps.

Findings were deduplicated and retained only when runtime evidence was
repeatable or corroborated by source and computed-style evidence. Cosmetic
preferences were excluded.

## Candidate and tool identity

| Item                 | Exact identity                                                      |
| -------------------- | ------------------------------------------------------------------- |
| Host                 | macOS 27.0 build 26A5421a, arm64                                    |
| Node.js              | 26.8.1                                                              |
| npm                  | 12.0.2, invoked from the exact npm 12 bootstrap                     |
| Package lock SHA-256 | 0790d4280a5532b01ba58a66608334b5195e61ea710259bd9a98c83c19e564a1    |
| Next.js              | 16.3.3                                                              |
| React / React DOM    | 19.2.8 / 19.2.8                                                     |
| Tailwind CSS         | 4.3.3                                                               |
| TypeScript           | 7.0.2                                                               |
| Lint tools           | oxlint 1.80.0 and oxlint-tsgolint 7.0.2001                          |
| Auth/email/runtime   | better-auth 1.7.2, auth 1.7.2, react-email 6.9.3, server-only 0.0.1 |
| Playwright           | 1.62.1                                                              |
| Playwright Chromium  | 151.0.7922.34                                                       |
| Playwright Firefox   | 153.0                                                               |
| Playwright WebKit    | 26.5                                                                |
| System Chrome        | 151.0.7922.174                                                      |
| System Firefox       | 154.0                                                               |
| Installed Safari     | 27.0, safaridriver 22625.1.29.11.25                                 |
| Local origin         | <http://127.0.0.1:4177>, production start, fake vendor mode         |

The exact owner-mandated package versions are present. ESLint,
eslint-config-next, typescript-eslint, and direct parser/plugin packages from
that family are absent as required. W22 made no package or tooling request.

## Evidence inventory

Evidence root:

    /Users/terry/.codex/visualizations/2026/08/29/01a04c97-b29a-7353-89d9-0be443dcf1e7/w22-evidence/6570e80a1aa4

The evidence manifest covers 233 files created before the manifest itself:
224 PNG screenshots, four runtime ledgers, and five reproducible audit
scripts, totalling 46,940,094 bytes. The manifest records every file size and
SHA-256.

| Artifact                                                    | SHA-256                                                          |
| ----------------------------------------------------------- | ---------------------------------------------------------------- |
| W22-6570e80a1aa4-evidence-manifest.json                     | 78d6c986ee97972b396e3ee889a6b5cff117a45059bbf9fe13541d09d06befff |
| W22-6570e80a1aa4-all-ALL-default-na-runtime-audit.json      | 5308298d2bc697f2391898f1710591f888888942f6b2362e094e8ed8c282f252 |
| W22-6570e80a1aa4-all-ALL-default-na-supplemental-audit.json | 0db6250cb7bb0b2df60e4f12d052139ed097e5c6cdb28e3a000076225d859bb4 |
| W22-6570e80a1aa4-all-STATES-default-na-audit.json           | 1582ddfcc26ffd93859d3e04e233106543274ba01c0e6e7252a4221a5bb95f41 |
| W22-6570e80a1aa4-system-chrome-ALL-default-na-audit.json    | fc22645b8c4dac0e43830ca993ed1dd85c0c60780cc6e6063319bf9984cce918 |

Artifact names bind the packet, candidate short SHA, engine, route, state,
viewport, mode, and capture purpose. No screenshot contains a real account,
credential, licence key, customer record, production datum, or vendor write.

## Viewport and browser matrix

| ID  | CSS viewport                | Result                                      |
| --- | --------------------------- | ------------------------------------------- |
| V01 | 320 × 568                   | Exercised; H01, H02, and M01 apply          |
| V02 | 360 × 800                   | Exercised on eight primary/system routes    |
| V03 | 390 × 844                   | Exercised; H01 and M01 apply                |
| V04 | 430 × 932                   | Exercised on primary routes; M01 applies    |
| V05 | 844 × 390                   | Exercised; no distinct landscape defect     |
| V06 | 768 × 1024                  | Exercised; no distinct tablet defect        |
| V07 | 1024 × 768                  | Exercised on primary routes                 |
| V08 | 1280 × 720                  | Exercised; Boot Signal intentionally static |
| V09 | 1440 × 900                  | Exercised; H01 and H02 apply                |
| V10 | 1920 × 1080                 | Exercised; stepped Boot Signal active       |
| V11 | 2560 × 1440                 | Exercised; stepped Boot Signal active       |
| B01 | 1025 px wide, system Chrome | Desktop-navigation boundary exercised       |
| B02 | 1100 px wide, system Chrome | Desktop-navigation boundary exercised       |

All 38 route cases were rendered in Playwright Chromium, Firefox, and WebKit
at V01, V03, V05, V06, V08, and V09. PUB01–PUB05, AUT01, ACT01, and SYS01
also received V02, V04, V07, V10, and V11 in Chromium. System Chrome repeated
the route/mode subset at V01, V03, V05, V09, B01, and B02. System Firefox
provided a real-engine dark-host and forced-light account comparison at V09.

Playwright Firefox 153 did not reliably honour the requested dark preference
in the account matrix subset. Dark-account conclusions therefore rely on the
other engines plus system Firefox 154, while Firefox light failure remains
independently visible and measurable.

## Execution summary

These sets overlap and must not be added together.

| Check set                            | Exact result                                                                  |
| ------------------------------------ | ----------------------------------------------------------------------------- |
| Default route matrix                 | 724 renders; 683 HTTP 200 and 41 expected HTTP 404; zero horizontal overflows |
| Chromium mode matrix                 | 210 renders over seven representative routes; zero horizontal overflows       |
| Account theme matrix                 | 108 renders: nine routes × two schemes × two viewports × three engines        |
| Authentication no-JavaScript matrix  | 72 renders: twelve routes × two viewports × three engines                     |
| Mobile hero geometry                 | 18 renders: three portrait viewports × two schemes × three engines            |
| Wide Boot Signal supplement          | Four V08–V11 captures                                                         |
| Navigation                           | Nine keyboard-open mobile menus across three viewports and three engines      |
| Boot Signal lifecycle                | Sixteen static, stepped, resize, navigation, and cleanup observations         |
| Custom Axe spot matrix               | 33 route/engine checks; account contrast corroborated H01                     |
| State supplement                     | Eight auth-state checks and twelve pricing/loading checks                     |
| System Chrome                        | 72 route/mode renders; 60 HTTP 200, 12 expected HTTP 404, zero overflows      |
| Project Axe/keyboard gate against I1 | 21 passed, one expected no-JavaScript Axe skip                                |
| Integrated visual baseline test      | Failed as expected because no approved baseline exists; M02                   |

### Modes and resilience

| Condition                        | Coverage                                                                                        | Result                                              |
| -------------------------------- | ----------------------------------------------------------------------------------------------- | --------------------------------------------------- |
| Light and dark                   | Seven representative routes at V01/V05/V09, plus all account routes at V03/V09 in three engines | Fail H01; other reviewed routes pass                |
| Reduced motion                   | Seven routes at V01/V05/V09; Boot Signal lifecycle                                              | Pass at tested lab scope                            |
| Forced colours                   | Seven routes at V01/V05/V09 in Chromium                                                         | Pass at emulated scope                              |
| Increased contrast               | Seven routes at V01/V05/V09 in Chromium                                                         | Pass at emulated scope                              |
| Touch, coarse pointer, no hover  | Seven routes plus open navigation at V01/V03/V05 in three engines                               | Pass at emulated scope                              |
| Reduced transparency             | Seven routes at V01/V09 in Chromium                                                             | Pass at emulated scope                              |
| Font fallback                    | Seven routes at V01/V09 in Chromium                                                             | Pass; no clipped statement observed                 |
| Animation enhancement disabled   | Seven routes at V01/V09 in Chromium                                                             | Pass; chapters remain present                       |
| 130% text expansion              | Seven routes at V01/V09 in Chromium                                                             | Pass; zero horizontal overflow                      |
| 200% text-only expansion         | Seven routes at V01/V09 in Chromium                                                             | Pass; zero horizontal overflow                      |
| JavaScript disabled              | Seven representative routes plus all twelve auth routes                                         | Fail H02 only; public/static/404 routes pass        |
| 200/400% reflow equivalents      | 320 CSS px and expanded-text checks                                                             | Pass for lab reflow; true browser zoom remains open |
| Resize/orientation               | V10/V11 to 844 × 390 plus compact landscape                                                     | Pass; stale pin spacers absent                      |
| Software keyboard and safe areas | No authorised physical device/service                                                           | Open                                                |

## Route and state coverage

### Public routes

| ID    | Route                       | Runtime result                                                        |
| ----- | --------------------------- | --------------------------------------------------------------------- |
| PUB01 | /                           | Pass except M01 mobile hero composition                               |
| PUB02 | /product                    | Pass default, long content, no-JavaScript, delayed navigation         |
| PUB03 | /workflow                   | Pass default, long content, no-JavaScript                             |
| PUB04 | /pricing                    | Pass default and monthly/annual degraded-price states                 |
| PUB05 | /business                   | Pass default and long content                                         |
| PUB06 | /download                   | Pass reachable prelaunch/no-release state; other release states open  |
| PUB07 | /release-notes              | Pass reachable empty/no-approved-notes state                          |
| PUB08 | /release-notes/not-approved | Pass: real, branded HTTP 404                                          |
| PUB09 | /security                   | Pass default and technical content                                    |
| PUB10 | /support                    | Pass default                                                          |
| PUB11 | /support/licensing          | Pass default                                                          |
| PUB12 | /support/contact            | Pass truthful disabled/no-collection degraded state; send states open |
| PUB13 | /legal/privacy              | Pass reachable draft/long-content state                               |
| PUB14 | /legal/terms                | Pass reachable draft/long-content state                               |
| PUB15 | /legal/eula                 | Pass reachable draft/long-content state                               |
| PUB16 | /legal/refunds              | Pass reachable draft/long-content state                               |

### Authentication routes

| ID     | Route            | JavaScript-enabled result                                                      | JavaScript-disabled result |
| ------ | ---------------- | ------------------------------------------------------------------------------ | -------------------------- |
| AUT01  | /login           | Pass default plus provider-degraded, offline, and passkey-unavailable feedback | Fail H02                   |
| AUT02  | /register        | Pass default plus validation/provider-degraded feedback                        | Fail H02                   |
| AUT03  | /verify-email    | Pass reachable default result                                                  | Fail H02                   |
| AUT04  | /forgot-password | Pass reachable default result                                                  | Fail H02                   |
| AUT05  | /reset-password  | Pass reachable default result                                                  | Fail H02                   |
| AUT06  | /two-factor      | Pass reachable default result                                                  | Fail H02                   |
| AUT07  | /recovery-code   | Pass reachable default result                                                  | Fail H02                   |
| AUT08  | /passkey/setup   | Pass reachable unsupported/degraded result                                     | Fail H02                   |
| AUT09  | /oauth/consent   | Pass reachable default result                                                  | Fail H02                   |
| AUT10A | /oauth/result    | Pass reachable default result                                                  | Fail H02                   |
| AUT10B | /session-expired | Pass reachable default result                                                  | Fail H02                   |
| AUT10C | /access-denied   | Pass reachable default result                                                  | Fail H02                   |

### Account routes

| ID    | Route                         | Runtime result                                     |
| ----- | ----------------------------- | -------------------------------------------------- |
| ACT01 | /account                      | Dark degraded state passes; light scheme fails H01 |
| ACT02 | /account/licence              | Dark degraded state passes; light scheme fails H01 |
| ACT03 | /account/devices              | Dark degraded state passes; light scheme fails H01 |
| ACT04 | /account/downloads            | Dark degraded state passes; light scheme fails H01 |
| ACT05 | /account/billing              | Dark degraded state passes; light scheme fails H01 |
| ACT06 | /account/security             | Dark degraded state passes; light scheme fails H01 |
| ACT07 | /account/profile              | Dark degraded state passes; light scheme fails H01 |
| ACT08 | /account/organisation         | Dark degraded state passes; light scheme fails H01 |
| ACT09 | /account/organisation/billing | Dark degraded state passes; light scheme fails H01 |

No sanctioned authenticated fixture or credential was supplied. Success,
populated, empty, provisioning, forbidden, recalled, fresh-auth, billing,
organisation-role, and destructive-confirmation projections remain open.
The fake mode exposed safe degraded account content without vendor writes;
that does not approve the unrendered states.

### System and recovery states

| State                                         | Result                                                                                                              |
| --------------------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| Custom direct/nested 404                      | Pass: actual HTTP 404, branded explanation and Home/Product/Support/Account recovery links, including no-JavaScript |
| Client-route loading                          | Pass at tested scope: the previous page remains stable during delayed product navigation                            |
| Auth provider degraded                        | Pass at V01/V09: specific safe message, no false success, no overflow                                               |
| Auth offline                                  | Pass at V01/V09: actionable reconnect message, no overflow                                                          |
| Pricing provider degraded                     | Pass at V01/V09 in three engines: no purchase enabled, truthful message                                             |
| Support delivery disabled                     | Pass: truthful no-collection explanation; success/pending send states not reachable                                 |
| Global error boundary                         | Open: no sanctioned throw fixture or candidate URL                                                                  |
| Authenticated forbidden/provisioning/recalled | Open: no sanctioned state fixture                                                                                   |
| Available/paused/recalled release projections | Open: I1 is prelaunch and exposes no approved release fixture                                                       |

## Findings

### High

#### H01 — All account routes become materially unreadable in the light scheme

| Field                 | Detail                                                                                                                                                                              |
| --------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Location              | src/components/account/account.module.css:3–10, 26–30, 49–70, 122–145, 179–210, 249–253, 309–311; src/styles/semantic.css:61–89; src/app/globals.css:4–34; src/app/layout.tsx:37–40 |
| Selectors             | .shell, .navLink, .pageDeck, .surface, .notice, .textLink, .muted                                                                                                                   |
| Routes/states         | ACT01–ACT09, fake-provider degraded account projections                                                                                                                             |
| Viewports             | V03 390 × 844 and V09 1440 × 900 for all routes; ACT01 also V01, V05, B01, and B02 in system Chrome                                                                                 |
| Browsers              | Playwright Chromium 151, Firefox 153, WebKit 26.5; system Chrome 151; system Firefox 154                                                                                            |
| Severity / confidence | High / high                                                                                                                                                                         |
| Gate                  | Launch blocker                                                                                                                                                                      |

Issue: the account stylesheet consumes legacy custom properties such as
--color-text, --color-surface, --font-heading, and --radius-group. The
integrated design system defines --ipx-color-* and related tokens instead.
When light preference changes the IPXEase page/surface tokens, the account
fallbacks resolve through system colours while the global root, body, and
viewport metadata still force a dark scheme and dark shell. The result is a
mixed theme with white text, borders, selected navigation, notices, cards,
links, and controls on white or near-white account surfaces.

Runtime corroboration on ACT01 at V09 in Chromium:

- prefers-colour-scheme light was active and --ipx-color-page was #f7f6f2;
- computed root color-scheme remained dark;
- body remained rgb(244, 247, 251) on rgb(8, 11, 15);
- the current Overview navigation was rgb(255, 255, 255) on
  rgb(255, 255, 255);
- the Temporarily unavailable alert and heading were rgb(255, 255, 255) on
  rgb(255, 255, 255).

WebKit Axe reported eight serious contrast nodes on ACT01. The light-rendering
Firefox pass reported 25 nodes, including 1.03:1 white-on-white account
notices/navigation and 1.13:1 content/links on the light account surface.
System Firefox 154 independently shows the forced-light failure; its normal
dark-host capture remains legible.

Reproduction:

1. Start I1 in fake vendor mode and request any /account route.
2. Set a light colour preference.
3. Inspect the account rail, selected navigation item, degraded alert,
   release/licence facts, and action links at V03 or V09.
4. Compare computed foreground/background colours or switch back to dark.

Representative evidence:

- W22-6570e80a1aa4-chromium-ACT01-default-V03-light-account-state.png
- W22-6570e80a1aa4-chromium-ACT01-default-V09-light-account-state.png
- W22-6570e80a1aa4-webkit-ACT01-default-V03-light-account-state.png
- W22-6570e80a1aa4-webkit-ACT01-default-V09-light-account-state.png
- W22-6570e80a1aa4-firefox-ACT01-default-V09-light-account-state.png
- W22-6570e80a1aa4-system-chrome-ACT01-default-V09-light-top.png
- W22-6570e80a1aa4-system-firefox-ACT01-default-V09-light-top.png
- supplemental ledger account entries and main-ledger Axe entries

Impact: primary account content, status explanations, selected location, and
recovery actions disappear or become extremely difficult to read for users
whose browser requests light appearance. The defect spans every account
route and multiple viewport classes and engines.

Recommended fix: migrate the shared account module to the canonical semantic
token contract, make root/body/viewport scheme metadata agree with the
resolved theme, and add actual-route light/dark regression coverage for all
nine account routes. Verify native form controls, focus, notices, links, and
all account state projections after remediation. Do not hide the defect by
forcing dark preference if light remains advertised or detected.

#### H02 — All twelve authentication routes are indefinite no-JavaScript dead ends

| Field                 | Detail                                                                         |
| --------------------- | ------------------------------------------------------------------------------ |
| Location              | src/app/(auth)/loading.tsx:5–15; src/app/(auth)/login/page.tsx:37–40           |
| Visible selectors     | h1 with One moment; paragraph with Loading account access…                     |
| Routes/states         | AUT01–AUT10C, initial no-JavaScript navigation                                 |
| Viewports             | V01 320 × 568 and V09 1440 × 900                                               |
| Browsers              | Playwright Chromium 151, Firefox 153, WebKit 26.5; system Chrome corroboration |
| Severity / confidence | High / high                                                                    |
| Gate                  | Launch blocker                                                                 |

Every one of the 72 route/viewport/engine combinations returned HTTP 200 but
left the streamed authentication loading boundary visible forever. The
rendered heading was One moment, Loading account access… remained visible,
and the visible form count was zero. The final route heading exists in the
response/streamed document but never replaces the fallback when scripting is
disabled. System Chrome found one form in the complete streamed DOM on the
login route, but it was not visible; the user-visible form count is still
zero.

The complete matrix is:

| Route            | V01 Chromium / Firefox / WebKit   | V09 Chromium / Firefox / WebKit   | Minimum acceptable fallback                                                          |
| ---------------- | --------------------------------- | --------------------------------- | ------------------------------------------------------------------------------------ |
| /login           | Fail: One moment, 0 visible forms | Fail: One moment, 0 visible forms | Real password action required; source explicitly promises it                         |
| /register        | Fail: One moment, 0 visible forms | Fail: One moment, 0 visible forms | Real registration action required                                                    |
| /verify-email    | Fail: One moment, 0 visible forms | Fail: One moment, 0 visible forms | Stable truthful state and usable resend/recovery route                               |
| /forgot-password | Fail: One moment, 0 visible forms | Fail: One moment, 0 visible forms | Real recovery-request action required                                                |
| /reset-password  | Fail: One moment, 0 visible forms | Fail: One moment, 0 visible forms | Real reset action required                                                           |
| /two-factor      | Fail: One moment, 0 visible forms | Fail: One moment, 0 visible forms | Real factor-submit action required                                                   |
| /recovery-code   | Fail: One moment, 0 visible forms | Fail: One moment, 0 visible forms | Real recovery-code action required                                                   |
| /passkey/setup   | Fail: One moment, 0 visible forms | Fail: One moment, 0 visible forms | Stable truthful disabled explanation and alternate route; passkeys require scripting |
| /oauth/consent   | Fail: One moment, 0 visible forms | Fail: One moment, 0 visible forms | Real approve/deny action required                                                    |
| /oauth/result    | Fail: One moment, 0 visible forms | Fail: One moment, 0 visible forms | Stable truthful result and recovery links                                            |
| /session-expired | Fail: One moment, 0 visible forms | Fail: One moment, 0 visible forms | Stable truthful expiry explanation and sign-in route                                 |
| /access-denied   | Fail: One moment, 0 visible forms | Fail: One moment, 0 visible forms | Stable truthful denial explanation and safe recovery links                           |

Where this table calls for a real action, the action must work without client
script rather than merely expose its controls. For the five result or
script-dependent routes, a stable truthful disabled explanation with useful
recovery is the minimum. An indefinite loading message is unacceptable in
either category.

The login source makes the contradiction explicit: its noscript copy says
that passkeys need scripting but password sign-in above continues to work
without it. The promised password form is never visible.

Reproduction:

1. Disable JavaScript before navigation.
2. Directly open any authentication route at V01 or V09.
3. Wait beyond normal streaming/hydration time.
4. Observe the persistent loading fallback and zero visible forms/actions.

Representative evidence:

- W22-6570e80a1aa4-chromium-AUT01-default-V01-no-js-auth-stalled.png
- W22-6570e80a1aa4-chromium-AUT01-default-V09-no-js-auth-stalled.png
- W22-6570e80a1aa4-firefox-AUT01-default-V01-no-js-auth-stalled.png
- W22-6570e80a1aa4-firefox-AUT01-default-V09-no-js-auth-stalled.png
- W22-6570e80a1aa4-webkit-AUT01-default-V01-no-js-auth-stalled.png
- W22-6570e80a1aa4-webkit-AUT01-default-V09-no-js-auth-stalled.png
- W22-6570e80a1aa4-system-chrome-AUT01-default-V09-no-js-auth-stalled.png
- supplemental ledger noJsAuth entries for all 72 combinations

Impact: users cannot sign in, register, recover access, complete MFA, review
OAuth consent, or even receive truthful expired/denied result content when
scripting is unavailable, blocked, or fails before hydration.

Recommended fix: ensure the server response exposes the final route content
without depending on client-side reveal. Bind conventional form flows to
server-capable actions where required; for inherently script-dependent
passkey and result flows, render stable noscript content and recovery links.
Add all twelve routes to an actual-route, two-viewport, three-engine
no-JavaScript gate.

### Medium

#### M01 — The decorative signal field collides with the mobile hero statement

| Field                 | Detail                                                                                                                          |
| --------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| Location              | src/components/marketing/home/home.module.css:47–71, 87–129, 171–213, 904–940; src/components/marketing/home/HomeHero.tsx:32–60 |
| Selector              | .heroSignalField against .heroTitle, .heroSummary, and .releaseTruth                                                            |
| Route/state           | PUB01 default hero, light and dark                                                                                              |
| Viewports             | V01 320 × 568, V03 390 × 844, V04 430 × 932                                                                                     |
| Browsers              | Playwright Chromium, Firefox, and WebKit                                                                                        |
| Severity / confidence | Medium / high                                                                                                                   |

The absolutely positioned 82vw circular topology field starts at 14% of the
hero and has no portrait recomposition in the max-width 30rem media query.
Although copy has the higher stacking level, the visible grid, trace,
coordinate label, and mark run through the title, summary, and release-truth
region. The result is visual interference through the first-viewport product
statement, especially the body line about preparation, publication, and
boot evidence.

Geometry proved DOM intersections in all 18 conditions. In Chromium dark
captures the overlap areas were approximately:

| Viewport | Title overlap | Summary overlap | Release overlap |
| -------- | ------------: | --------------: | --------------: |
| V01      |     4,382 px² |      12,194 px² |       8,783 px² |
| V03      |     6,658 px² |      13,926 px² |       9,854 px² |
| V04      |     8,158 px² |      16,759 px² |       9,384 px² |

Reproduction: open / at V01, V03, or V04 in either scheme and inspect the
hero before scrolling. The signal field crosses all three copy regions in
each engine.

Representative evidence:

- W22-6570e80a1aa4-chromium-PUB01-default-V01-dark-hero-overlap.png
- W22-6570e80a1aa4-chromium-PUB01-default-V03-light-hero-overlap.png
- W22-6570e80a1aa4-firefox-PUB01-default-V04-dark-hero-overlap.png
- W22-6570e80a1aa4-webkit-PUB01-default-V01-light-hero-overlap.png
- supplemental ledger heroOverlap entries for all 18 combinations

Impact: the opening statement remains technically present but is less calm,
legible, and intentional at the highest-risk mobile widths. This weakens
first-viewport clarity and makes evidence-led decoration look like accidental
copy interference.

Recommended fix: recompose, relocate, or suppress the signal field and its
small topology labels for portrait layouts so the complete statement,
release truth, and actions occupy an uncontested reading plane. Merely
reducing opacity is insufficient if geometry still crosses words.

#### M02 — The integrated visual-regression gate has no accepted baseline and covers only the home route

| Field                 | Detail                                                                                                                                                             |
| --------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Location              | tests/foundation/config/playwright.config.ts:21–35, 55–67; tests/foundation/playwright/visual.spec.ts:3–16; tests/foundation/playwright/accessibility.spec.ts:6–20 |
| Coverage target       | Actual I1 route/theme/no-JavaScript visual regression                                                                                                              |
| Severity / confidence | Medium / high                                                                                                                                                      |

The visual specification captures only / and expects
foundation-page.png. No file exists under the configured screenshots tree.
Running that test against I1 with snapshot updates disabled fails immediately:

    A snapshot doesn't exist at
    tests/foundation/playwright/__screenshots__/darwin/
    chromium-desktop-light/foundation-page.png

The default browser server is explicitly the synthetic fixture at
tests/foundation/fixtures/site/server.mjs:48–54. Supplying
PLAYWRIGHT_BASE_URL correctly binds the Axe/keyboard test to I1, but that
test still opens only /; it passed 21 checks with one expected no-JavaScript
Axe skip. It cannot detect the account light-scheme failure or the twelve
authentication no-JavaScript failures. The missing integrated baselines also
mean W22 could perform current-candidate screenshot review but no accepted
candidate-to-baseline pixel diff.

Impact: material route/theme/static-fallback regressions can pass the current
green browser gate, and future candidates have no approved visual reference
for automatic comparison.

Evidence:

- exact failing visual command in the command ledger below;
- tests/foundation/playwright/visual.spec.ts:3–16;
- tests/foundation/config/playwright.config.ts:23–35 and 58–66;
- tests/foundation/fixtures/site/server.mjs:48–54;
- the 224 current-candidate screenshots in the W22 evidence manifest.

Recommended fix: after H01, H02, and M01 are resolved, establish human-
reviewed actual-route baselines from a named integrated candidate. Cover all
route families and at least compact/wide, light/dark, no-JavaScript, reduced-
motion, and WebKit representative states. Keep snapshot updates disabled in
normal gates and require intentional review for baseline changes.

This blocks a claim of automated integrated visual-regression coverage. It is
not counted as a third runtime launch blocker independent of H01/H02.

### Low

No low-severity issue met the materiality threshold. Small telemetry was
reviewed but remained readable in tested screenshots; pure polish preferences
were not promoted to findings.

## Passed areas

Pass statements are bounded to the exact lab conditions above.

- No tested document produced horizontal scrolling: zero failures across 724
  default-route renders, 210 mode renders, 108 account-theme renders, and 72
  system-Chrome renders.
- The mobile menu opened by keyboard at V01, V03, and V05 in Chromium,
  Firefox, and WebKit. All seven links fitted the panel, the focus outline was
  visible, and no target was smaller than 24 CSS px.
- Desktop navigation fitted at the 1025 px and 1100 px boundary checks.
- Mobile and short-height Boot Signal layouts were static and unpinned.
  V10 and V11 created one pin spacer, retained stable page height through five
  stepped captures, and exposed all four stages. Resizing to 844 × 390 and
  navigating away removed the spacer and retained all content.
- Reduced-motion, animation-disabled, and public no-JavaScript captures kept
  all product/workflow chapters in document flow. No observer-created blank
  viewport-height gap or content-dependent transition was found.
- The custom 404 returned a real 404, remained branded and useful, and worked
  without JavaScript.
- Long public, product, workflow, legal, support, and technical-token content
  recomposed rather than desktop-shrinking. No distinct clipping,
  microscopic account table, fixed-widget obstruction, or orientation-only
  assumption was observed beyond the reported findings.
- Auth provider-degraded, offline, passkey-unavailable, and registration
  failure feedback remained visible and stable at V01 and V09 with scripting
  enabled.
- Pricing monthly/annual controls and truthful prelaunch/degraded-price copy
  remained stable at V01/V09 in all three engines.
- Product media is DOM/vector evidence, clearly labelled Product preview,
  claim-linked, concept-only, reviewed, expiry-bound, and represented in the
  future-redesign manifest. The public asset directory is approximately
  144 KiB and contains no unlabelled external product screenshot.
- Manual visual review found a distinct technical/editorial cyan-and-ink
  system with asymmetry, explanatory depth, commanding evidence media, and
  information-led section changes. It does not reproduce the named reference
  sites' palette, slabs, scenes, geometry, copy, type crops, or section
  sequence. No generic blob, glass, bento, fake dashboard, or fabricated
  social-proof pattern was found.

## Cross-workstream observations

- Axe reported landmark-unique on PUB01, PUB02, and PUB05 in all three
  Playwright engines. W23 owns the semantic/accessibility adjudication; it is
  not duplicated as a W22 visual finding.
- Firefox and WebKit emitted report-only Content Security Policy warnings for
  framework inline scripts. The current policy is report-only and caused no
  observed visual failure. W24/W27 should retain the console evidence before
  any enforcement decision.
- No field Core Web Vitals, first-party telemetry, or real-device animation
  trace was available. W25 retains measured performance ownership.

## Real-device and external gaps

| Gate                                 | Status and remaining requirement                                                                                                                                                                  |
| ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Real Safari 27                       | Open. Installed identity was recorded, but no authorised automation/session was used. Verify native forms, password manager/passkeys, sticky/backdrop, true zoom, and dynamic viewport behaviour. |
| Previous Safari                      | Open; requires an authorised device/service.                                                                                                                                                      |
| iOS Safari, small and modern phone   | Open; verify safe areas, dynamic browser chrome, software keyboard, orientation, touch, and text scaling.                                                                                         |
| iPadOS Safari portrait/landscape     | Open; verify split/tablet layout, keyboard, orientation, and sticky behaviour.                                                                                                                    |
| Android Chrome compact/common        | Open; verify software keyboard, OEM text scaling, dynamic viewport, and touch.                                                                                                                    |
| Windows Chrome/Firefox/high contrast | Open; verify platform fonts, native controls, OS forced colours, and browser zoom.                                                                                                                |
| True browser 200/400% zoom           | Open. Lab reflow equivalents and 130/200% text expansion passed; they do not approve browser UI zoom.                                                                                             |
| VoiceOver                            | Open for W22 visual order/focus spot; W23 owns full assistive-technology evidence.                                                                                                                |
| Authenticated account fixtures       | Open; success/empty/provisioning/forbidden/recalled/destructive states need sanctioned synthetic fixtures.                                                                                        |
| Global error fixture                 | Open; no safe throw URL or fixture was supplied.                                                                                                                                                  |

Playwright WebKit and device emulation are useful engine/lab evidence, not
approval of Safari, passkeys, software keyboard, safe-area, dynamic-browser-
chrome, or physical touch behaviour.

## Commands and exact results

All candidate commands ran in the disposable detached I1 checkout. The exact
npm 12.0.2 CLI path was used for install, build, and package-backed checks.

| Command/check                                                                        | Result                                                                                                                                        |
| ------------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------- |
| git rev-parse HEAD                                                                   | 6570e80a1aa471feca71cd2551d391c11934be38                                                                                                      |
| git status --short --branch before audit                                             | Detached I1, clean                                                                                                                            |
| node --version                                                                       | v26.8.1                                                                                                                                       |
| exact npm CLI --version                                                              | 12.0.2                                                                                                                                        |
| IPXEASE_VENDOR_MODE=fake exact-npm ci                                                | Pass; 1,284 packages, 0 vulnerabilities                                                                                                       |
| IPXEASE_VENDOR_MODE=fake exact-npm run build                                         | Pass; Next 16.3.3 compile, type check, static generation of 30 pages                                                                          |
| exact-npm ls for locked stack                                                        | Pass; all mandated exact versions present                                                                                                     |
| node w22-runtime-audit.mjs                                                           | Pass; 724 default, 210 mode, 9 navigation, 16 Boot Signal, 33 Axe entries                                                                     |
| node w22-supplemental-audit.mjs                                                      | Completed; 108 account, 72 auth no-JavaScript, 18 hero, 4 wide-Boot entries; H01/H02/M01 reproduced                                           |
| node w22-state-audit.mjs                                                             | Pass at reachable scope; 8 auth-state and 12 route-state entries, zero overflow                                                               |
| node w22-system-chrome-audit.mjs                                                     | Completed in Chrome 151; 72 route/mode entries, zero overflow; H01/H02 corroborated                                                           |
| exact-npm run test:axe with `PLAYWRIGHT_BASE_URL=http://127.0.0.1:4177`              | Pass: 21 passed, 1 expected no-JavaScript Axe skip                                                                                            |
| Playwright visual.spec.ts, I1 base URL, Chromium desktop light, updateSnapshots none | Expected evidence failure: 1 failed because foundation-page.png baseline does not exist; M02                                                  |
| Evidence manifest generation and SHA-256 verification                                | Pass; counts and hashes match the inventory above                                                                                             |
| git diff --check                                                                     | Pass after report update                                                                                                                      |
| markdownlint-cli2 on this report                                                     | Pass after report update                                                                                                                      |
| cspell 10.1.1 with project configuration on this report                              | Pass after report update                                                                                                                      |
| Owned-scope legacy-brand/task-name search                                            | Three intentionally retained traceability-only hits: the candidate branch, report branch, and task evidence path; no legacy product-brand hit |
| Candidate git status after audit                                                     | Clean tracked candidate before disposable-worktree removal                                                                                    |
| W22 git status after final commit                                                    | Clean                                                                                                                                         |

The exact report-validation commands are:

    git diff --check
    npx --yes markdownlint-cli2@0.23.2 docs/reviews/W22-RESPONSIVE-VISUAL.md
    npx --yes cspell@10.1.1 --config .cspell.json docs/reviews/W22-RESPONSIVE-VISUAL.md
    rg -ni '\b(PXEa[s]e|Code[x])\b' docs/reviews/W22-RESPONSIVE-VISUAL.md

## Launch blockers

1. H01: every account route is materially unreadable in the light scheme
   across multiple engines and compact/desktop viewports.
2. H02: every authentication route is an indefinite no-JavaScript loading
   dead end; the login route contradicts its own password-fallback claim.
3. External approval remains open for real Safari/iOS/iPadOS/Android/Windows,
   software keyboard, safe areas, dynamic browser chrome, true browser zoom,
   and VoiceOver evidence.

M01 should be remediated for first-viewport mobile clarity. M02 must be closed
before claiming automated integrated visual-regression protection.

## W28 handoff

The report is ready for common A1 assembly, but I1 is not ready for launch
acceptance. W28 should remediate H01, H02, and M01 without changing the
evidence record, then establish approved actual-route visual baselines for
M02. The remediation candidate must be re-audited at the same viewports and
browser engines, with the H01 nine-route theme matrix and H02 twelve-route
no-JavaScript matrix repeated in full.

Handoff identity:

- candidate: 6570e80a1aa471feca71cd2551d391c11934be38;
- report: docs/reviews/W22-RESPONSIVE-VISUAL.md;
- evidence root and manifest: listed above;
- finding count: two high, two medium, zero low, zero critical;
- launch decision: fail;
- implementation changes by W22: none.

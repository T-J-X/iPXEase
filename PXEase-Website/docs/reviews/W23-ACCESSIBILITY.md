# W23 IPXEase accessibility audit

<!-- cspell:words alnum Avenir axe BrowserStack Chromium colour colorway dialogs emulated enrolment Firefox hoverable Idcx macOS notarisation odex oxlint passkeys pcre Playwright prereveal prelaunch pseudonymous TalkBack textzoom tsgolint VoiceOver WebAuthn WebKit -->

## Status and verdict

| Field                    | Value                                                                                                        |
| ------------------------ | ------------------------------------------------------------------------------------------------------------ |
| Packet                   | W23                                                                                                          |
| Status                   | `phase_b_complete_launch_blocked`                                                                            |
| Review mode              | Read-only WCAG 2.2 AA and practical assistive-technology review                                              |
| Canonical product name   | IPXEase                                                                                                      |
| Immutable candidate      | `6570e80a1aa471feca71cd2551d391c11934be38` (`I1`)                                                            |
| Candidate source         | `codex/website-w00-programme-coordinator`                                                                    |
| Candidate release state  | `prelaunch`                                                                                                  |
| Candidate checkout       | Fresh detached disposable worktree at exact `I1`; no merge or rebase into W23                                |
| Candidate environment    | Local macOS 27.0 `26A5421a`, arm64; production build on `http://127.0.0.1:43823`                             |
| Vendor and data boundary | `IPXEASE_VENDOR_MODE=fake`; no credentials, production data, deployment, email send or vendor write          |
| Report branch            | `codex/website-w23-accessibility-audit`, rooted at immutable `P0` `275b000c155a097966ef8503d9f633d9c84f308a` |
| Exclusive writable path  | `PXEase-Website/docs/reviews/W23-ACCESSIBILITY.md`                                                           |
| Report date              | 29 August 2026, Europe/London                                                                                |

The candidate is **not ready for common A1 acceptance**. Finding W23-F01 is a high, launch-blocking WCAG 2.2 AA contrast failure across every principal account route in ordinary light mode. W23-F02 is a separate reflow and text-spacing failure in the home workflow chapter. Three lower-severity material issues remain. The mandatory VoiceOver and real-mobile manual gates are also open.

I1 is frozen. W23 made no implementation, package, configuration, snapshot or suppression change. The report is complete as review input for W00 and W28, but A1 must remain unset until remediation is integrated into a new immutable candidate, affected checks are rerun, and the manual gates are closed or explicitly adjudicated by the owner.

## Standards and decision policy

- [WCAG 2.2](https://www.w3.org/TR/WCAG22/), Level A and AA, is the conformance target.
- [WCAG-EM 2.0](https://www.w3.org/TR/WCAG-EM/) supplies the representative-sample and complete-process method.
- The living [WAI-ARIA Authoring Practices Guide](https://www.w3.org/WAI/ARIA/apg/) supplies expected interaction patterns where native HTML is not sufficient.
- [Web Authentication Level 3](https://www.w3.org/TR/webauthn-3/) governs passkey observations. Browser automation is supporting evidence, not a platform-passkey or assistive-technology pass.
- The product contract adds practical gates for VoiceOver, real mobile hardware, text-only zoom, forced colours, reduced motion, safe session expiry and secret handling.
- Automated axe and Lighthouse results support, but never establish, conformance. Rendered user impact and complete manual journeys control the verdict.

The complete Phase A methodology and linked architecture set were read before candidate work. The selected accessibility, web design, web application testing, web quality, frontend, performance, authentication, security and review instructions were applied. Independent multi-agent reviewer capability was not available in this worker, so no review-swarm pass is claimed; that remains an independence gap.

The fresh Vercel Web Interface Guidelines were bound to commit `e3d624baaf29dc1fc645aff3e38f03e564d2d6b1` dated 18 August 2026, content SHA-256 `5a775e6411f790f518dbc9c1fa7c50a89e6873502d9a3530a6eb223a590bcfe8`. Official OWASP ASVS 5.0.0 chapters V6, V7, V8, V14 and V16 supplied the limited authentication, session, data-protection and logging boundary because detailed references named by the installed security instruction package were absent.

### Severity calibration

| Severity | Meaning in this report                                                                                                          |
| -------- | ------------------------------------------------------------------------------------------------------------------------------- |
| Critical | Complete loss of a primary journey for a disability group, persistent trap with no recovery, or unintended full-secret exposure |
| High     | Launch-blocking barrier in a primary journey with no reasonable equivalent path                                                 |
| Medium   | Material loss of understanding, efficiency or independent completion with a burdensome or incomplete alternative                |
| Low      | Localised practical friction with limited scope and no blocked outcome; never a theoretical lint nit                            |

## Candidate, lock and tool identity

The detached candidate checkout resolved exactly to `6570e80a1aa471feca71cd2551d391c11934be38`. Before and after the audit, `git status --short --branch` returned only `## HEAD (no branch)`; both tracked and staged diffs were empty. Build products, browser artifacts and dependencies stayed ignored or outside the repository.

The host's default npm was not used as candidate evidence. All npm commands were invoked through an isolated exact npm 12.0.2 CLI with Node.js 26.8.1. Candidate installation printed `Toolchain verified: Node v26.8.1, npm 12.0.2.`

| Runtime or package           | Resolved candidate version | Drift decision             |
| ---------------------------- | -------------------------- | -------------------------- |
| Node.js                      | 26.8.1                     | Exact owner mandate        |
| npm                          | 12.0.2                     | Exact owner mandate        |
| Next.js                      | 16.3.3                     | Exact owner mandate        |
| React / React DOM            | 19.2.8 / 19.2.8            | Exact owner mandate        |
| Tailwind CSS                 | 4.3.3                      | Exact owner mandate        |
| TypeScript                   | 7.0.2                      | Exact owner mandate        |
| `oxlint` / `oxlint-tsgolint` | 1.80.0 / 7.0.2001          | Exact owner mandate        |
| `better-auth` / `auth`       | 1.7.2 / 1.7.2              | Exact owner mandate        |
| `react-email`                | 6.9.3                      | Exact owner mandate        |
| `server-only`                | 0.0.1                      | Exact owner mandate        |
| Playwright                   | 1.62.1                     | Exact integrated test lock |
| `@axe-core/playwright`       | 4.13.0                     | Exact integrated test lock |
| Vitest                       | 4.1.11                     | Exact integrated test lock |
| Lighthouse                   | 13.4.1                     | Exact resolved audit tool  |

`eslint`, `eslint-config-next`, `typescript-eslint` and direct `@typescript-eslint/*` parser or plugin packages are intentionally absent. No dependency drift or peer-resolution failure was observed, and W23 requests no package change.

### Browser, device and assistive-technology coverage

| Capability                 | Exact coverage                                                                      | Result classification                                                                  |
| -------------------------- | ----------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| Playwright Chromium        | Chrome for Testing 151.0.7922.34, revision 1234                                     | 39 rendered route runs; axe, keyboard, layout, colour modes and CDP accessibility tree |
| Playwright Firefox         | Firefox 153.0, revision 1538                                                        | 10 representative route runs; axe, semantics and layout                                |
| Playwright WebKit          | WebKit 26.5, revision 2336                                                          | 10 representative route runs; axe, semantics and layout                                |
| macOS                      | 27.0, build `26A5421a`, arm64                                                       | Host identity                                                                          |
| Safari                     | Installed 27.0, build `22625.1.29.11.25`                                            | Not exercised manually against I1                                                      |
| Chrome desktop             | Installed 151.0.7922.170                                                            | Playwright binary used instead; no separate manual pass                                |
| Firefox desktop            | Installed 154.0                                                                     | Playwright Firefox 153 used; no separate manual pass                                   |
| Accessibility tree         | Chromium DevTools Protocol, rendered and no-JavaScript samples                      | Virtual semantic evidence only; not a screen-reader pass                               |
| Keyboard-only              | Playwright keyboard plus focused manual-style probes                                | 16-route broad pass plus targeted skip, form and disclosure checks                     |
| VoiceOver macOS/iOS        | Utility and simulator runtimes present, but no reliable candidate session available | **OPEN launch-blocking manual gate**                                                   |
| Physical iPhone/iPad       | No device connected                                                                 | **OPEN launch-blocking real-device gate**                                              |
| Physical Android/TalkBack  | Unavailable                                                                         | **OPEN real-device/AT gate**                                                           |
| Windows/NVDA/High Contrast | Unavailable on this host                                                            | **OPEN cross-platform manual gate**                                                    |

Emulation, browser accessibility trees and forced-colour emulation do not close the real assistive-technology or real-device gates.

## Route and state coverage

Chromium covered all 39 representative public, auth, account, organisation and error routes:

`/`, `/product`, `/workflow`, `/pricing`, `/business`, `/download`, `/release-notes`, `/security`, `/support`, `/support/licensing`, `/support/contact`, `/legal/privacy`, `/legal/terms`, `/legal/eula`, `/legal/refunds`, `/register`, `/verify-email`, `/login`, `/forgot-password`, `/reset-password`, `/two-factor`, `/two-factor/setup`, `/recovery-code`, `/passkey/setup`, `/passkey/manage`, `/oauth/consent`, `/oauth/result`, `/session-expired`, `/access-denied`, `/account`, `/account/profile`, `/account/licence`, `/account/devices`, `/account/downloads`, `/account/billing`, `/account/security`, `/account/organisation`, `/account/organisation/billing` and a guaranteed-unknown route.

Firefox and WebKit each covered `/`, `/product`, `/pricing`, `/support/contact`, `/legal/privacy`, `/login`, `/two-factor`, `/account`, `/account/licence` and the guaranteed-unknown route. All expected candidate routes returned HTTP 200; the unknown route returned a true HTTP 404. `/release-notes/0.1.0` returned 404 because that version does not exist in the prelaunch candidate.

### Critical journeys

| ID                                              | Journey result on I1          | Decision and evidence                                                                                                                                                          |
| ----------------------------------------------- | ----------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| J01 Understand IPXEase and act on release state | **FAIL**                      | Purpose, router authority, prelaunch truth and CTA were exposed, but W23-F02 clips the text-rich workflow product preview at 320 px and with user text spacing.                |
| J02 Register and verify email                   | **OPEN**                      | Initial labels, autocomplete, required validation and safe degraded alert passed. Email delivery, pending, expired and success states had no fixture.                          |
| J03 Passkey/password sign-in                    | **OPEN**                      | Password reveal/hide and degraded passkey fallback passed. Platform passkey, password manager, autofill and success/cancel flows require manual fixtures and devices.          |
| J04 TOTP or recovery challenge                  | **OPEN**                      | Routes and pre-secret states rendered safely; active challenge, one-time-code autofill, paste and error states were unavailable.                                               |
| J05 Enrol passkey, TOTP and recovery codes      | **OPEN**                      | No active enrolment fixture; QR alternative, one-time secret handling and ceremony completion remain untested.                                                                 |
| J06 Recover from session timeout                | **OPEN**                      | Static session-expired route passed structure and keyboard checks; warning timing, extension, re-authentication and safe-form preservation were unavailable.                   |
| J07 Reveal, copy and rotate a licence key       | **OPEN**                      | Pre-reveal secret boundary passed. No entitlement or fresh-auth fixture exposed reveal/copy/rotate controls.                                                                   |
| J08 Deactivate a device                         | **OPEN**                      | Degraded device summary rendered; confirmation, cancel, error and focus restoration controls were unavailable.                                                                 |
| J09 Pricing and checkout/billing handoff        | **OPEN**                      | Monthly/annual radio state, live-output error and prelaunch disabled handoff passed. Successful preview, checkout and billing portal states were unavailable.                  |
| J10 Organisation roles                          | **OPEN**                      | Degraded organisation routes rendered; role, invitation, transfer and destructive states had no fixtures.                                                                      |
| J11 Entitled download                           | **OPEN**                      | Prelaunch/no-release status and textual security evidence rendered. Entitled, recalled and download-action states were unavailable.                                            |
| J12 Support request                             | **OPEN**                      | Candidate intentionally withholds the form while privacy/delivery state is unapproved; validation, retry, expiry and acknowledgement could not be completed.                   |
| J13 Long security/legal reading                 | **OPEN**                      | Public security and unpublished legal-state shells passed structure, keyboard and reflow samples. Approved long legal bodies, contents navigation and print state were absent. |
| J14 404/global/degraded/no-entitlement recovery | **PASS for reachable states** | True 404, degraded auth/account, access-denied and no-entitlement states had a title/H1, explanation and recovery path. Unforced global failures remain open.                  |
| J15 Product chapters without animation          | **PASS**                      | Public chapters remained in logical order with JavaScript disabled, IntersectionObserver unavailable and reduced motion enabled; CDP exposed one active main tree.             |

### WCAG 2.2 A/AA criterion sample

These are results for the rendered sample and reachable states, not a full conformance claim.

| Criteria                  | Sample result | Evidence or remaining gate                                                                                                                                                               |
| ------------------------- | ------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1.1.1                     | PASS / OPEN   | Rendered product graphics had text alternatives or were decorative with adjacent equivalents; active TOTP QR remains open.                                                               |
| 1.2.1-1.2.5               | N/A           | No timed audio or video was present in the sampled candidate routes.                                                                                                                     |
| 1.3.1-1.3.5               | FAIL / OPEN   | Core structure, labels, autocomplete and reading order passed; W23-F04 duplicates landmark names, while authenticated form states remain open.                                           |
| 1.4.1-1.4.5               | FAIL          | W23-F01 fails 1.4.3 and W23-F03 fails 1.4.1. Text-only 200% at a 1280 px starting viewport passed without document overflow.                                                             |
| 1.4.10-1.4.13             | FAIL          | Native 320 px document reflow generally passed, but W23-F02 clips text at 320 px and under required spacing. W23-F05 is a separate compact-device text-scaling defect.                   |
| 2.1.1, 2.1.2, 2.1.4       | PASS / OPEN   | Reachable controls and 16 sampled routes had no keyboard trap; authenticated dialogs and destructive controls remain open.                                                               |
| 2.2.1, 2.2.2              | OPEN          | No timed authenticated session or verification fixture was available. No autonomous moving content was present in reachable routes.                                                      |
| 2.3.1                     | PASS          | No flash sequence or active candidate animation was observed.                                                                                                                            |
| 2.4.1-2.4.7, 2.4.11       | PASS / LOW    | Skip bypass, titles, focus order, descriptive headings, visible focus and unobscured focus passed reachable samples; W23-F04 reduces landmark-navigation clarity.                        |
| 2.5.1-2.5.4, 2.5.7, 2.5.8 | PASS / OPEN   | Reachable controls used native alternatives and adequate target sizes; unavailable destructive and platform-passkey states remain open.                                                  |
| 3.1.1, 3.1.2              | PASS          | `en-GB` and no unmarked language change in the sample.                                                                                                                                   |
| 3.2.1-3.2.4, 3.2.6        | PASS          | No unexpected focus/input changes; navigation and help remained consistent.                                                                                                              |
| 3.3.1-3.3.4, 3.3.7, 3.3.8 | PASS / OPEN   | Native required errors focused the first field and degraded auth alerts received focus; field-specific server errors, redundant-entry and transactional confirmation states remain open. |
| 4.1.2, 4.1.3              | PASS / OPEN   | Reachable native controls, reveal state, selection and degraded alerts exposed names/roles/values; active copy, timeout, provisioning and role announcements remain open.                |

## Material findings

| Severity | Count |
| -------- | ----- |
| Critical | 0     |
| High     | 1     |
| Medium   | 1     |
| Low      | 3     |

### W23-F01 — Principal account content is unreadable in ordinary light mode

| Field      | Value                                                                                                                                 |
| ---------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| Severity   | **High — launch blocker**                                                                                                             |
| Confidence | High                                                                                                                                  |
| WCAG       | 1.4.3 Contrast (Minimum), Level AA                                                                                                    |
| Axe        | `color-contrast`, impact `serious`                                                                                                    |
| Journeys   | J07-J11 and principal account recovery/navigation                                                                                     |
| Routes     | `/account`, `/account/profile`, `/account/licence`, `/account/devices`, `/account/downloads`, `/account/billing`, `/account/security` |

**Location and root cause.** `src/components/account/account.module.css` uses obsolete, unresolved `--color-*` references rather than the integrated `--ipx-color-*` semantic contract. Exact colour-token lines are 10, 29, 63-64, 68-69, 78, 124, 142, 144, 183, 186, 208, 229, 232, 250, 275, 277 and 310. They affect `.shell`, `.brandLabel`, `.eyebrow`, navigation states, focus, `.pageDeck`, `.surface`, `.notice`, definition terms, records, `.textLink`, `.secret` and `.muted`.

The integrated light palette is defined at `src/styles/semantic.css:32-48`, including surface `#eeede8`, text `#111821` and muted text `#485668`. Because the account module does not resolve those names, CSS system fallbacks are selected under the root dark colour scheme while the surrounding route is light:

- normal account text and inherited links compute to `#ffffff` on `#eeede8`: **1.17:1**;
- muted copy and definition terms compute to `#808080` on `#eeede8`: **3.36:1**;
- both are below the required 4.5:1 for the measured normal-size text.

Affected axe selectors include `.statusText > p`, `.bodyCopy`, `.muted`, `.definitionGroup > dt`, `.definitionGroup > dd`, `.sectionHeading`, `.surfaceTitle`, `.recordTitle` and `.textLink`. The rendered light screenshot appears almost blank inside white/light account cards, so users with low vision or contrast sensitivity cannot read status, plan, licence, device, billing, download or security information and action links.

**Cross-browser and mode evidence.** Chromium 151, Firefox 153 and WebKit 26.5 all reproduced `color-contrast` on representative account routes. A targeted Chromium sweep reproduced it on all seven routes. Ordinary dark mode produced zero account axe violations. Forced colours also produced zero account violations and computed to the emulated system palette, including black `CanvasText` on white `Canvas`. This is an ordinary light-mode token integration defect, not a forced-colour defect.

**Recommended fix.** Replace the obsolete account colour references with the integrated `--ipx-color-*` semantic names and retest every affected selector/route in ordinary light and dark modes. Preserve the intentional system-colour mapping in `src/styles/semantic.css:125-152`; do not weaken or disable forced-colour support. W23 did not patch this issue.

**Retest gate.** New immutable candidate; Chromium, Firefox and WebKit axe; computed light/dark contrast; forced-colour regression; keyboard focus indicator; visual account sweep.

### W23-F02 — A text-rich product preview is clipped at 320 px and with user text spacing

| Field      | Value                                           |
| ---------- | ----------------------------------------------- |
| Severity   | Medium                                          |
| Confidence | High                                            |
| WCAG       | 1.4.10 Reflow and 1.4.12 Text Spacing, Level AA |
| Journey    | J01 and J15                                     |
| Route      | `/`, `#boot-signal-narrative`                   |

**Location and root cause.** `src/app/(marketing)/(home)/page.tsx:39-49` supplies `HomeProductPreviewPanel`, a text-rich `div`, as `productMedia`. `src/components/motion/BootSignalNarrative.module.css:248-255` constrains every `.mediaFrame` to a 16:10 aspect ratio and `overflow: clip`, a treatment appropriate for replaced media but not this text panel. The panel's actual content is rendered by `src/components/marketing/home/HomeProductPreview.tsx:45-76`.

At a 320 px viewport, the inner panel has a 176 px client height but 481 px scroll height. Only “Product preview”, “CONTROL / EVIDENCE”, the heading and part of its first sentence are visible; both definition-list facts are clipped. After the WCAG spacing override, client height remains 176 px while scroll height grows to 612 px, and even the summary is no longer visible. Waiting two seconds does not change the geometry. The content remains in the accessibility tree and a duplicate full preview appears earlier on the page, but sighted users at reflow cannot consume this representation and the required deliberate-crop rule is violated.

**Reproduction.** Open `/` at 320 by 900 CSS px, scroll to the Boot Signal product preview and compare `clientHeight` with `scrollHeight`. Then apply line height 1.5, paragraph spacing 2em, letter spacing 0.12em and word spacing 0.16em. The retained screenshots `home-boot-preview-default.png` and `home-boot-preview-text-spacing.png` visibly show the cut text.

**Recommended fix.** Let text media grow naturally at compact widths and under text-spacing overrides, or render a genuinely image-like crop with a complete adjacent visible text equivalent. Keep the fixed aspect ratio only for replaced media that can safely use `object-fit`.

**Retest gate.** 320 px, 400% browser reflow, WCAG spacing, font failure, 30% expansion, no JavaScript, reduced motion and observer-disabled states.

### W23-F03 — Auth footer links rely on colour alone

| Field      | Value                                                         |
| ---------- | ------------------------------------------------------------- |
| Severity   | Low                                                           |
| Confidence | High                                                          |
| WCAG       | 1.4.1 Use of Color, Level A                                   |
| Axe        | `link-in-text-block`, impact `serious`                        |
| Routes     | `/register` “Sign in”; `/forgot-password` “Return to sign-in” |

`src/components/auth/auth-shell.module.css:92-102` assigns footer link colour and underline offset but no persistent underline or other non-colour cue. Tailwind's reset removes the browser's default underline. The links are composed at `src/app/(auth)/register/page.tsx:22-29` and `src/app/(auth)/forgot-password/page.tsx:22-29`.

In light mode, link `#006b80` differs from surrounding `#485668` text by only **1.21:1**; in dark mode, `#35c7e6` differs from `#aab6c5` by **1.02:1**. Both are below axe's 3:1 surrounding-text alternative, and there is no persistent non-colour distinction. Users who cannot perceive the colour change can miss auth/recovery navigation even though the sentence wording and keyboard semantics provide a limited alternative.

Add a persistent underline or comparably clear non-colour treatment, retain visible focus, and rerun `link-in-text-block` in light, dark and forced-colour modes.

### W23-F04 — Repeated landmark names make regions indistinguishable

| Field      | Value                                                        |
| ---------- | ------------------------------------------------------------ |
| Severity   | Low                                                          |
| Confidence | High                                                         |
| Reference  | Practical landmark navigation; related WCAG 1.3.1 and 2.4.6  |
| Axe        | `landmark-unique`, impact `moderate`, tagged `best-practice` |
| Routes     | `/`, `/product`, `/business`                                 |

Rendered accessibility trees contain region landmarks with the same role/name combination:

- `/`: `src/components/motion/BootSignalNarrative.tsx:63-77` and `src/components/marketing/home/HomeSections.tsx:49-56` are both named “Discover, prepare, publish, observe, then diagnose”.
- `/product`: `src/components/marketing/product-workflow/product-experience.tsx:91` and line 174 both use `content.routePurpose`, “Explain capabilities, control boundaries, evidence, and limitations.”
- `/business`: `src/components/marketing/business/BusinessPageShell.tsx:47-52` and lines 94-105 resolve to “A planned organisation licence with explicit boundaries”.

Chromium reproduced all three; Firefox and WebKit reproduced `/` and `/product`. Screen-reader region or landmark navigation presents indistinguishable choices. Give each meaningful region a concise purpose-specific name, or remove unnecessary region semantics where a named landmark does not help navigation.

### W23-F05 — Compact-device text scaling creates site-wide horizontal scrolling

| Field      | Value                                                               |
| ---------- | ------------------------------------------------------------------- |
| Severity   | Low                                                                 |
| Confidence | High                                                                |
| Reference  | Practical text-zoom/mobile usability; related WCAG 1.4.4 and 1.4.10 |
| Routes     | Site-wide sampled on `/`, `/pricing`, `/login`, `/account/licence`  |

`src/app/globals.css:27-30` sets `html { min-width: 20rem; }`. Because the minimum is root-font-relative, a 130% text-only setting at a 320 px viewport raises the document minimum to 416 px and produces 96 px of horizontal overflow on every sampled route. At 200%, it raises the document to 640 px and produces 320 px of overflow. The header and closed mobile-menu control move partly outside the initial viewport.

This is not recorded as a standalone WCAG 1.4.4 failure: text-only 200% from a 1280 px starting viewport passed with no document overflow, and native 320 px reflow passed apart from W23-F02. It is a measured practical barrier for users who combine a compact device with larger default text. Remove the root-font-relative page minimum or constrain it in CSS pixels while preserving the 320 px responsive contract, then retest mobile navigation with 130% and 200% text-only scaling.

## Automated and browser results

| Check                              | Exact result                                                                                                                                                                                                                  | Decision                                                                                |
| ---------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------- |
| Install                            | `npm ci --no-audit`; 1,284 locked packages; strict Node/npm preinstall passed                                                                                                                                                 | PASS                                                                                    |
| Static/type                        | Prettier, markdownlint over 92 files, cspell over 1,036 files, type-aware Oxlint and `tsc --noEmit`                                                                                                                           | PASS                                                                                    |
| Stock browser accessibility        | `npm run test:axe`: 21 passed, 1 expected no-JavaScript axe-injection skip                                                                                                                                                    | PASS for the stock fixture only                                                         |
| Production build                   | Next.js 16.3.3 Turbopack; 30 static pages                                                                                                                                                                                     | PASS                                                                                    |
| W00 integrated gate                | 2,199 unit tests plus 1 intentional skip; integration 12/12; contract 7/7; foundation 5/5; coverage 91.53% statements, 87.84% branches, 96.49% functions, 93.35% lines; bundle isolation, source/build secret scans and SCA 0 | Accepted coordinator evidence; not independently rerun in full by W23                   |
| Rendered product axe/structure     | Chromium 39 routes, Firefox 10, WebKit 10; all axe rules enabled                                                                                                                                                              | FAIL: `color-contrast`, `link-in-text-block`, `landmark-unique` as recorded above       |
| Chromium product result            | 12/39 routes had violations; 12 rule instances, 75 affected nodes                                                                                                                                                             | FAIL                                                                                    |
| Firefox product result             | 4/10 routes had violations; 4 rule instances, 60 affected nodes                                                                                                                                                               | FAIL                                                                                    |
| WebKit product result              | 4/10 routes had violations; 4 rule instances, 44 affected nodes                                                                                                                                                               | FAIL                                                                                    |
| Lighthouse Accessibility           | Lighthouse 13.4.1; `/`, `/product`, `/legal/privacy`; 3 runs each                                                                                                                                                             | Accessibility 100 in all 9 runs; supporting evidence only                               |
| Lighthouse command status          | Overall command exited 1 for out-of-scope LCP/SEO assertions                                                                                                                                                                  | Not an accessibility failure; retained without suppression                              |
| 320 px document overflow           | 10 representative routes                                                                                                                                                                                                      | PASS except the inner clipped-text failure W23-F02                                      |
| 30% content expansion              | 6 representative routes at 320 px                                                                                                                                                                                             | PASS for document overflow; W23-F02 remains clipped                                     |
| Font failure                       | 10 representative routes at 320 px                                                                                                                                                                                            | PASS for document overflow; W23-F02 remains clipped                                     |
| WCAG text spacing                  | 10 representative routes at 320 px                                                                                                                                                                                            | FAIL W23-F02                                                                            |
| Text-only 200% at 1280 px          | `/`, `/pricing`, `/login`, `/account/licence`                                                                                                                                                                                 | PASS for document overflow                                                              |
| Compact text-only scaling          | 130% and 200% at 320 px                                                                                                                                                                                                       | Practical FAIL W23-F05                                                                  |
| Portrait/touch                     | 390 px, coarse pointer, no hover, 6 routes                                                                                                                                                                                    | PASS for document overflow and touch media conditions                                   |
| Landscape/touch                    | 844 by 390 px, coarse pointer, no hover, 6 routes                                                                                                                                                                             | PASS for document overflow and touch media conditions                                   |
| Reduced motion / observer disabled | `/`, `/product`, `/workflow`                                                                                                                                                                                                  | PASS: static mode, no hidden meaningful sections or active animations                   |
| Forced colours                     | Public/auth/error sample plus all 7 principal account routes                                                                                                                                                                  | PASS for measured system-palette rendering; does not excuse W23-F01 ordinary light mode |
| Accessibility tree                 | 9 representative rendered routes plus no-JavaScript public/auth probes                                                                                                                                                        | PASS for reachable names/roles/order; FAIL W23-F04; manual AT still open                |
| Secret scan                        | `security:secrets`: 1,074 text files                                                                                                                                                                                          | PASS                                                                                    |
| Build secret scan                  | `security:secrets:build`: 1,307 text files                                                                                                                                                                                    | PASS                                                                                    |
| SCA                                | Candidate audit script                                                                                                                                                                                                        | PASS: 0 vulnerabilities                                                                 |
| Candidate tree                     | Detached exact SHA; empty tracked/staged diffs after audit                                                                                                                                                                    | PASS                                                                                    |

Lighthouse accessibility scores did not detect W23-F01 because the three Lighthouse routes did not include account pages. The aggregate scores therefore do not override the product-route axe and manual evidence.

## Executed keyboard, semantic and safety passes

- All 16 broad keyboard routes exposed the skip link first. Recorded focus stops were in the viewport, unobscured and had a computed outline or box-shadow indicator.
- Targeted skip-link activation focused `main#main-content` on `/`, `/login` and `/account`. On `/product`, `/pricing` and the 404, browser focus fell to `body`, but the next Tab moved directly to the first main-content control and bypassed the global header. VoiceOver announcement remains open.
- The login password control changed `password` to `text` and back, changed “Show password”/`aria-pressed=false` to “Hide password”/`true`, and retained focus on the same control.
- Empty register, login and forgot-password submissions invoked native validation and focused the first invalid field. The reachable fake-provider register and passkey failures focused a `role=alert`, `tabindex=-1` message: “Account access is temporarily unavailable. Your details weren’t changed.”
- The dependency failure occurred before a field-mismatch server response, so field-specific server error association remains open rather than passed.
- Pricing selection changed annual to checked and monthly to unchecked; the safe live output reported that no purchase or billing change had occurred when the vendor was unavailable.
- Native mobile `<details>/<summary>` navigation opened and closed with focus retained on “Menu”. Escape does not close native details, which is not reported as a dialog/menu-pattern failure.
- Public no-JavaScript routes exposed one active main/H1 in the Chromium accessibility tree and retained complete logical chapter content. React streaming also retained a hidden zero-size payload tree with duplicate IDs; because it was not rendered or exposed as a second accessibility subtree, this is not elevated as a theoretical finding.
- No-JavaScript login/register exposed only the “One moment” fallback while the form remained in an inert streaming payload. The candidate does not claim a no-JavaScript auth workflow, so this remains an unsupported-state note, not a WCAG finding.
- Before reveal, `/two-factor/setup`, `/recovery-code`, `/account/licence` and `/account/security` contained zero licence-like or recovery-like secret patterns in HTML, visible text, title, URL, local/session storage or query state. Storage was empty. This passes only the reachable degraded/pre-reveal boundary.
- The true 404 exposed an H1, explanatory text and Home, Product, Support and Account recovery links.
- The candidate server emitted one scrubbed internal fallback error after a deliberately invalid auth probe; no key, code, email, credential or production identifier appeared.

## Evidence identifiers and artifacts

Evidence IDs contain no person, organisation, key, TOTP seed or recovery code. All generated artifacts were transient and outside the repository under `/tmp/ipxease-w23-evidence-6570e80`.

| Evidence ID                                          | Contents                                                            |
| ---------------------------------------------------- | ------------------------------------------------------------------- |
| `W23-6570e80a1aa4-account-all-light-multi-AXE-01`    | Cross-engine `color-contrast` routes, selectors and node summaries  |
| `W23-6570e80a1aa4-account-licence-light-CONTRAST-01` | Computed `#ffffff`/`#808080` on `#eeede8`, ratios 1.17:1 and 3.36:1 |
| `W23-6570e80a1aa4-account-all-dark-FORCED-01`        | Ordinary dark and forced-colour isolation, zero account violations  |
| `W23-6570e80a1aa4-home-boot-preview-320-REFLOW-01`   | 176/481 px clipping and default screenshot                          |
| `W23-6570e80a1aa4-home-boot-preview-spacing-TEXT-01` | 176/612 px clipping and text-spacing screenshot                     |
| `W23-6570e80a1aa4-auth-footer-both-colour-AXE-01`    | Light/dark `link-in-text-block` output and ratios                   |
| `W23-6570e80a1aa4-public-regions-multi-TREE-01`      | Duplicate region names and `landmark-unique` evidence               |
| `W23-6570e80a1aa4-site-compact-textzoom-REFLOW-01`   | 130%/200% compact text-only overflow measurements                   |
| `W23-6570e80a1aa4-routes-keyboard-KB-01`             | 16-route focus sequence and visibility evidence                     |
| `W23-6570e80a1aa4-secrets-prereveal-STORAGE-01`      | Pre-reveal DOM/history/storage secret-boundary scan                 |

Key retained artifact names are `product-audit.json`, `targeted-probe.json`, `interaction-probe.json`, `clipping-probe.json`, `preview-probe.json`, the three account colour-mode screenshots, the two clipped-preview screenshots and nine Lighthouse JSON/HTML reports. No artifact is tracked by git.

## Manual and external evidence gaps

| ID  | Open gate                                                                        | Effect and closure                                                                                                                                                                  |
| --- | -------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| G01 | W23-F01 ordinary light-mode account contrast                                     | **Launch blocker.** W28 remediates integrated tokens; W00 produces a new immutable candidate; W23 reruns light/dark/forced and cross-engine checks.                                 |
| G02 | VoiceOver on macOS Safari                                                        | **Launch-blocking manual gate under the W23 stop condition.** Complete J01-J15 reachable states and record announcements, rotor/landmark behaviour and exact Safari/macOS versions. |
| G03 | VoiceOver on physical iPhone/iPad and real mobile reflow/touch/software keyboard | **Launch-blocking real-device gate.** Supply physical or approved remote-device evidence bound to the remediated candidate.                                                         |
| G04 | Android Chrome/TalkBack and Windows/NVDA/High Contrast                           | Cross-platform manual matrix is incomplete; supply evidence or obtain explicit owner adjudication before launch.                                                                    |
| G05 | Authenticated synthetic identities and entitlement/vendor fixtures               | Blocks passkey success/cancel, TOTP, recovery, session timeout, key reveal/copy/rotation, device deactivation, billing, organisation and download completion.                       |
| G06 | Approved support and long legal states                                           | Candidate intentionally withholds the support form and approved long legal body; J12 and full J13 remain open.                                                                      |
| G07 | Platform password manager, autofill and browser text zoom                        | Emulated semantics passed, but real Safari/Firefox text zoom, credential manager, paste and passkey prompts require manual execution.                                               |
| G08 | Independent specialist review                                                    | No independent review-swarm result can be claimed from this worker; run read-only lanes on the remediated candidate or retain the independence gap.                                 |

No critical secret exposure was found in reachable states. This does not close the full secret gate because reveal ceremonies and active authenticated state were unavailable.

## Command and result ledger

All candidate npm entries below used:

```text
node /tmp/ipxease-w23-runtime.Idcx9P/node_modules/npm/bin/npm-cli.js
```

| Command or check                                                                       | Result                                                                                                                   |
| -------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| `git worktree add --detach <disposable-path> 6570e80a1aa471feca71cd2551d391c11934be38` | Fresh detached candidate created at exact I1                                                                             |
| `git rev-parse HEAD`; `git status --short --branch`; tracked/staged diff checks        | Exact SHA; `## HEAD (no branch)`; no tracked or staged changes before/after audit                                        |
| `npm ci --no-audit` with fake vendor mode                                              | PASS; 1,284 packages; exact toolchain guard passed                                                                       |
| `npm run check:static`                                                                 | PASS: formatting, Markdown, spelling, type-aware Oxlint and TypeScript                                                   |
| `npm run test:axe`                                                                     | PASS: 21 tests plus 1 intentional no-JavaScript skip                                                                     |
| `npm run build`                                                                        | PASS: Next.js 16.3.3 production build, 30 static pages                                                                   |
| `npm run start -- --hostname 127.0.0.1 --port 43823`                                   | PASS: local production server bound only to loopback                                                                     |
| External read-only Playwright product harness                                          | 39 Chromium + 10 Firefox + 10 WebKit route runs; findings preserved without suppression                                  |
| External targeted mode and interaction probes                                          | Light/dark/forced colours, skip, validation, reveal, pricing, touch, motion, no-JavaScript and secret evidence completed |
| External 320 px clipping probe and focused preview probe                               | W23-F02 reproduced visually and geometrically                                                                            |
| Lighthouse runner with routes `/`, `/product`, `/legal/privacy`, three runs each       | Accessibility 100 in 9/9; overall exit 1 for non-accessibility LCP/SEO assertions                                        |
| `npm run security:secrets`                                                             | PASS: 1,074 text files                                                                                                   |
| `npm run security:secrets:build`                                                       | PASS: 1,307 build text files                                                                                             |
| `npm run security:sca`                                                                 | PASS: 0 vulnerabilities                                                                                                  |
| Exact direct dependency `npm ls --depth=0`                                             | PASS; owner-mandated stack and accessibility tools resolved exactly                                                      |

## Branding and ownership verification

W23 changed only this report. The required final owned-scope scan is:

```text
rg -ni --pcre2 '(?<![[:alnum:]_])PXEase(?![[:alnum:]_])|[Cc]odex' docs/reviews/W23-ACCESSIBILITY.md
```

The only intentional matches after finalisation are traceability infrastructure: the historical filesystem path `PXEase-Website` and the `codex/website-w23-accessibility-audit` / `codex/website-w00-programme-coordinator` branch names. Neither is presented as product branding. All product references in the report use IPXEase. Immutable P0 documents, historical commit identities and packet-owned paths were not rewritten.

## W28 and W00 handoff

W28 should remediate W23-F01 first, replacing obsolete account colour-token references with the integrated semantic names while preserving system-colour support. W23-F02 then requires a content-aware media-frame treatment. W23-F03 through W23-F05 should be handled without weakening focus, forced colours, responsive semantics or native disclosure behaviour.

Required retest input is a new immutable integrated candidate, not a patch on I1 or a merge into this P0-rooted report branch. The affected browser/axe/reflow matrix and the open assistive-technology gates must be rerun against that exact identity. W23 hands off findings and evidence only; it does not patch implementation.

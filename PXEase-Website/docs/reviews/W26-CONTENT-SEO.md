# W26 IPXEase content, claims, pricing, and SEO audit

- **Packet:** W26
- **Status:** `phase_b_complete_ready_for_a1_assembly`
- **Planning baseline:** `275b000c155a097966ef8503d9f633d9c84f308a` (`P0`)
- **Integrated candidate:** `6570e80a1aa471feca71cd2551d391c11934be38` (`I1`)
- **Candidate parent:** `f6231209451e0e00113f434c49472feb3f79bdac`
- **Candidate subject:** `fix: degrade unavailable account dependencies`
- **Canonical product name:** `IPXEase`
- **Audit date:** 29 August 2026, Europe/London
- **Audit environment:** local production build, fake vendors, no credentials
- **Writable scope:** this report only

<!-- cspell:words IPXEase JSDOM lastmod noarchive nocache nofollow noindex oxlint PricePreview proxydhcp pxease tsgolint userconfig WebKit wimboot -->

## Decision

The report is complete and ready for common A1 assembly. The I1 candidate is
not ready for public launch.

No critical content, price, legal-publication, or fabricated-claim defect was
found. Four high-severity launch blockers remain:

1. `/robots.txt` returns a branded HTML 404.
2. `/sitemap.xml` returns a branded HTML 404.
3. Home, Product, and Workflow emit no canonical link.
4. Public origin identity still needs an owner-authorised launch decision, and
   the candidate currently mixes the frozen `pxease.com` infrastructure host
   with an unapproved `ipxease.app` problem namespace.

The current public state is otherwise truthfully prelaunch. The locked prices
and rights match the owner-approved source, checkout and downloads remain
closed, legal drafts remain unpublished and `noindex`, and no planned or
unavailable capability is presented as verified.

## Candidate, environment, and crawl scope

| Item                             | Exact value or result                                                                           |
| -------------------------------- | ----------------------------------------------------------------------------------------------- |
| Candidate checkout               | Fresh disposable detached worktree at exact I1                                                  |
| Candidate identity               | `6570e80a1aa471feca71cd2551d391c11934be38`; detached; clean before audit                        |
| Local origin                     | `http://127.0.0.1:41736`; production `next start`; not a deployment or public preview           |
| Runtime mode                     | `IPXEASE_VENDOR_MODE=fake`; no credentials, email, vendor write, deployment, or production data |
| Host                             | macOS 27.0 build `26A5421a`, arm64                                                              |
| Node/npm                         | Node.js `26.8.1`; npm `12.0.2`                                                                  |
| Browser tools                    | Playwright `1.62.1`; Chromium `151.0.7922.34`; Firefox `153.0`; WebKit `26.5`                   |
| Laboratory tool                  | Lighthouse `13.4.1`                                                                             |
| Retained browser-evidence window | 29 August 2026, 14:45:18 to 15:08:22 BST                                                        |
| Release API                      | `200`, `{"state":"prelaunch"}`                                                                  |
| Public pricing API               | Safe fake-mode `503`; no purchase or billing mutation                                           |
| Authentication                   | Public crawl only; no test account or credentials supplied                                      |
| Evidence root                    | `/private/tmp/ipxease-w26-i1.HMdcJy/evidence` outside the repository                            |
| Mutations                        | None outside transient dependency/build/browser evidence and this report                        |

The exact owner-mandated stack is present: Next.js `16.3.3`, React and React
DOM `19.2.8`, Tailwind CSS `4.3.3`, TypeScript `7.0.2`, `oxlint` `1.80.0`,
`oxlint-tsgolint` `7.0.2001`, `better-auth` and `auth` `1.7.2`,
`react-email` `6.9.3`, and `server-only` `0.0.1`. `eslint`,
`eslint-config-next`, `typescript-eslint`, and direct `@typescript-eslint/*`
parser/plugin packages are absent as required. W26 did not edit shared stack or
lint configuration.

## Method and authority

The audit applied the frozen Phase A method to exact I1:

1. Bind source, build, runtime, browser, release state, and evidence identity.
2. Inspect typed route, claim, evidence, media, price, release, legal, and SEO
   registries.
3. Build and run the production server in fake-vendor mode.
4. Crawl public, auth/account sample, API, asset, malformed, and unavailable
   routes by direct HTTP.
5. Parse status, headers, title, description, canonical, robots, Open Graph,
   JSON-LD, headings, links, and visible copy.
6. Check six first-scan routes across 11 viewports and three browser engines.
7. Repeat the required core and recovery routes without JavaScript.
8. Compare all claims, previews, offers, rights, CTA states, and legal gates
   with their authoritative sources.
9. Validate links, source spelling, structured-data syntax, Lighthouse SEO and
   Best Practices, and current official source URLs.
10. Run four independent read-only review roles and accept only reproduced,
    deduplicated findings.

P0 docs 00, 02, 03, 06, 09, and 11 through 15; W02, W03, W08 through W10, and
W18 through W21 handoffs; and the canonical native status, architecture,
security, limitations, release, and Windows evidence were read in full during
Phase A. The selected writing, design, accessibility, best-practice, SEO,
structured-data, web-quality, Paddle catalogue/pricing, and review-swarm skill
sources were also read in full. Phase B additionally applied the local
release-evidence skill because release truth cannot be promoted from source
inspection. No new skill, package, MCP, or lock entry was installed.

Authority order was rendered I1 response, typed I1 source, accepted native
evidence, owner/P0 contract, fresh official guidance, then qualified review.
Source-only evidence never promoted a public release, checkout, legal approval,
or broad compatibility gate to PASS.

### Skill and guidance provenance

| Source                                                                 | Frozen identity read in full                                                                                           | Use in W26                                                                 |
| ---------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------- |
| [Vercel agent skills](https://github.com/vercel-labs/agent-skills)     | `063bee94c3f4df8453406c830b0a7df0f2860278`                                                                             | Writing and web-design guidance                                            |
| [Anthropic skills](https://github.com/anthropics/skills)               | `3b3fad96af16a10759d930941b4520ba0c40edae`                                                                             | Frontend-design guidance                                                   |
| [Web Quality Skills](https://github.com/addyosmani/web-quality-skills) | `afa8da942115f2961fdbfa80807ea0b232ff6c00`                                                                             | Accessibility, Best Practices, SEO, structured data, and web-quality audit |
| [Paddle agent skills](https://github.com/PaddleHQ/paddle-agent-skills) | `de7fcd3f6cc43bf87a65d6b2e65067611b47353c`                                                                             | Catalogue and pricing-page review                                          |
| Local `review-swarm`                                                   | `/Users/terry/.codex/skills/review-swarm/SKILL.md`                                                                     | Four independent read-only review roles                                    |
| Local release evidence                                                 | `/Users/terry/.agents/skills/pxease-release-evidence/SKILL.md`                                                         | PASS/SUBSET/OPEN and public-release boundaries                             |
| [Oxc](https://github.com/oxc-project/oxc) migration guidance           | `784e9faad2a5e65e063f3e1f2f448203675909ec`; SHA-256 `3d2d8a2e3b57118819270689fdd32dfcd8f86edc68f2044f7f84f61282960536` | Exact lint-lock assessment only; no config change                          |

No selected guidance produced package or implementation writes. Fresh official
source checks on 29 August 2026 produced:

| Official source                                                                                                                                                                                                              | Direct result                               | Audit consequence                                                                         |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------- | ----------------------------------------------------------------------------------------- |
| [Paddle PricePreview](https://developer.paddle.com/api-reference/pricing-preview/preview-prices/) and [pricing page](https://developer.paddle.com/build/checkout/build-pricing-page/)                                        | 200                                         | Paddle remains local-total/tax display authority; no catalogue credentials were available |
| [Google SoftwareApplication](https://developers.google.com/search/docs/appearance/structured-data/software-app)                                                                                                              | 200                                         | No eligible public release, offer plus rating/review; markup remains disabled             |
| [Google Product](https://developers.google.com/search/docs/appearance/structured-data/product-snippet)                                                                                                                       | 200                                         | No live catalogue offer; Product/Offer markup remains disabled                            |
| [Google FAQ URL](https://developers.google.com/search/docs/appearance/structured-data/faqpage)                                                                                                                               | Redirects to the maintained removal notice  | No FAQ markup remains correct; recorded research wording is stale under W26-L01           |
| [Schema.org WebSite](https://schema.org/WebSite) and Validator                                                                                                                                                               | 200; source object has zero errors/warnings | Minimal source is valid; runtime omission is W26-M02                                      |
| [GOV.UK distance selling](https://www.gov.uk/online-and-distance-selling-for-businesses), [ICO UK GDPR](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/), and [WCAG 2.2](https://www.w3.org/TR/WCAG22/) | 200                                         | Qualified legal/accessibility gates remain external; no legal determination made          |

## Findings

### Critical

None found.

### High

#### W26-H01 — Production robots route is missing (P1)

- **Location:** `/robots.txt`; crawl source at `src/content/seo.ts:215`.
- **Evidence:** `W26_6570e80a1aa4_robots_default_http_direct_status_01`.
- **Observed:** `HTTP 404`, `Content-Type: text/html; charset=utf-8`.
- **Conflict:** docs 03 lines 188–196 and docs 09 lines 150–159 require a
  generated robots file and working crawl controls. `robotsSource` already
  declares the intended policy and sitemap URL, but no App Router or static
  route publishes it.
- **Impact:** crawlers receive a branded error instead of crawl policy, private
  and API exclusions are not communicated, and sitemap discovery cannot occur.
- **Correction:** W28 should publish the existing reviewed policy through the
  framework robots route, verify production content type and status, and rerun
  private/API exclusion checks. Do not invent a new origin while W26-H04 is
  open.
- **Confidence:** high.

#### W26-H02 — Production sitemap route is missing (P1)

- **Location:** `/sitemap.xml`; builder at `src/content/seo.ts:246`.
- **Evidence:** `W26_6570e80a1aa4_sitemap_default_http_direct_status_01`.
- **Observed:** `HTTP 404`, `Content-Type: text/html; charset=utf-8`.
- **Conflict:** docs 03 lines 188–196 and docs 09 lines 150–159 require a
  sitemap containing canonical, indexable public routes only. Source has a
  `buildSitemapEntries()` function, but no route serialises it.
- **Impact:** search discovery and canonical inventory are incomplete; the
  robots source points to a sitemap that does not exist.
- **Correction:** W28 should expose the existing builder through the framework
  sitemap route, exclude auth/account/API/draft legal/invalid release routes,
  and validate every emitted URL against the owner-authorised origin decision.
- **Confidence:** high.

#### W26-H03 — Home, Product, and Workflow omit canonical links (P1)

- **Location:** `/`, `/product`, `/workflow`;
  `src/app/(marketing)/(home)/page.tsx:24`,
  `src/app/(marketing)/product/page.tsx:5`, and
  `src/app/(marketing)/workflow/page.tsx:5`.
- **Evidence:**
  `W26_6570e80a1aa4_home_default_http_direct_canonical_01`,
  `W26_6570e80a1aa4_product_default_http_direct_canonical_01`, and
  `W26_6570e80a1aa4_workflow_default_http_direct_canonical_01`.
- **Observed:** all three are `200` and `index, follow`, but each returns
  `canonical=MISSING`. Home manually maps metadata without
  `alternates.canonical`; Product and Workflow export a source object whose
  custom `canonical` field is not Next's canonical field.
- **Conflict:** docs 03 line 190 and docs 09 line 154 require unique canonical
  metadata on every public route.
- **Impact:** the three highest-value discovery pages have no duplicate-URL
  consolidation signal.
- **Correction:** W28 should use one typed Next metadata adapter and map the
  owner-authorised canonical to `alternates.canonical` and `openGraph.url`.
  Keep the origin unresolved until W26-H04 is adjudicated.
- **Confidence:** high.

#### W26-H04 — Public canonical-origin identity needs owner authority

- **Location:** `src/content/seo.ts:9`; emitted canonical/Open Graph metadata;
  `src/features/billing/server/http.ts:82`, `:98`, and `:108`.
- **Evidence:**
  `W26_6570e80a1aa4_canonical-origin_default_http_direct_identity_01` and
  `W26_6570e80a1aa4_api-public-pricing_default_http_direct_problem-type_01`.
- **Observed:** published canonical and Open Graph URLs use the frozen external
  infrastructure host, for example
  `<link rel="canonical" href="https://pxease.com/pricing">`. Public billing
  failures instead emit
  `"type":"https://ipxease.app/problems/billing-unavailable"`.
- **Authority:** `pxease.com` is the programme's frozen external infrastructure
  host until the owner supplies a controlled replacement. It is not treated as
  a prohibited product-name token. No worker may assume or invent
  `ipxease.com`, and `ipxease.app` is not an approved substitute.
- **Impact:** public metadata and machine-readable errors currently advertise
  two authorities, while the owner has not approved the final public canonical
  identity. Launching that split would make later canonical migration and
  problem-document ownership ambiguous.
- **Correction:** owner decision required. If no public domain is approved,
  W28 should omit origin-bearing public metadata/problem links that cannot be
  made authoritative. Otherwise use only the owner-supplied controlled domain
  across canonicals, Open Graph, sitemap, robots, auth, and problem types. Do
  not replace the frozen host with a guessed domain.
- **Classification:** high-severity owner-authority launch blocker; distinct
  from an old-product-name defect.
- **Confidence:** high for the split; owner decision remains open.

### Medium

#### W26-M01 — Product and Workflow expose repetitive registry internals

- **Location:** `/product`, `/workflow`;
  `src/components/marketing/product-workflow/evidence-references.tsx:11` and
  `src/components/marketing/product-workflow/content-seams.ts:39`.
- **Evidence:**
  `W26_6570e80a1aa4_product_default_chromium_390x844_first-scan_01` and
  `W26_6570e80a1aa4_workflow_default_chromium_390x844_first-scan_01`.
- **Excerpt:** Product opens its evidence block with three separate
  `Native on macOS` rows followed by
  `evidence-owner-brand-name`, `evidence-website-product-contract`, and
  `evidence-native-consolidated-status`. Workflow repeats
  `Readiness is not one state` with raw evidence IDs. Hidden text also repeats
  values such as `Claim claim-current-evidence-only`.
- **Impact:** internal registry IDs dominate the first scan, repeat identical
  labels, inflate static output, and make the intended short answer and control
  boundary harder for a technical buyer to parse.
- **Correction:** retain auditable source links/data attributes, but present one
  concise human label per claim, deduplicate evidence at section level, and
  move raw IDs to a bounded disclosure or non-visible diagnostic field. Preserve
  the required Product and Workflow section order.
- **Confidence:** high.

#### W26-M02 — Social and auxiliary SEO publication is incomplete

- **Location:** public route metadata; `src/content/seo.ts:118`, `:200`, and
  `:270`; root title template at `src/app/layout.tsx:31`.
- **Evidence:**
  `W26_6570e80a1aa4_public-routes_default_http_direct_metadata_01`.
- **Observed:** no crawled public route emits `og:image`; Pricing, Business,
  Download, and Release Notes omit `og:url`; no public route emits JSON-LD even
  though the source policy enables only `WebSite`; `/manifest.webmanifest` and
  `/release-notes/feed.xml` return 404. Several titles duplicate the brand, for
  example `IPXEase support — IPXEase` and
  `Route not found | IPXEase — IPXEase`.
- **Conflict:** docs 03 lines 190–196 and docs 09 lines 150–159 require complete
  per-route Open Graph data, social cards, web manifest, valid structured data,
  and a release feed generated from reviewed source.
- **Impact:** shared links have incomplete identity/context, the source and
  rendered schema policies drift, and auxiliary discovery assets are missing.
- **Correction:** after W26-H04, map Open Graph URL consistently, approve and
  publish a truthful social image, render the validated minimal `WebSite`
  JSON-LD, expose the reviewed manifest/feed, and remove double-brand title
  suffixes. Do not add Product, Offer, rating, review, or FAQ markup.
- **Confidence:** high.

#### W26-M03 — Pricing first scan contains no offer amount

- **Location:** `/pricing` at 390 × 844 and 1440 × 900.
- **Evidence:**
  `W26_6570e80a1aa4_pricing_default_chromium_390x844_first-scan_01`.
- **Observed:** the 390 × 844 first viewport contains the headline, term
  selector, and update button, but the first price (`£0`) begins at approximately
  `y=1325.8`, below the `844` pixel fold. At 1440 × 900, `£0` begins at
  approximately `y=840.6`; other paid prices remain below the fold.
- **Impact:** a commercial-route visitor cannot identify an applicable amount
  in the first scan despite the route's primary comparison job.
- **Correction:** show a compact owner-approved price anchor beside the term
  selector or reduce pre-plan vertical space. Keep the unavailable live preview
  and tax qualification visible and do not enable checkout.
- **Confidence:** high.

#### W26-M04 — Public pricing JSON lacks an indexing header

- **Location:** `/api/public/pricing`;
  `src/features/billing/server/http.ts:50` and
  `src/app/api/public/pricing/route.ts:4`.
- **Evidence:**
  `W26_6570e80a1aa4_api-public-pricing_default_http_direct_robots_01`.
- **Observed:** fake mode correctly returns `503`, JSON, `private, no-store`, and
  no sensitive values, but no `X-Robots-Tag`. The adjacent release API emits
  `X-Robots-Tag: noindex, nofollow, noarchive`.
- **Impact:** while W26-H01 leaves API crawl policy unpublished, a crawler can
  encounter indexable machine-readable pricing errors.
- **Correction:** apply the reviewed non-indexing response policy to every
  public pricing success and failure response, and add a direct header test.
- **Confidence:** high.

#### W26-M05 — Two production-disabled routes give a blank no-JavaScript 404

- **Location:** `/component-catalogue` and `/foundation-smoke`;
  `src/app/component-catalogue/page.tsx:19` and
  `src/app/foundation-smoke/page.tsx:17`.
- **Evidence:**
  `W26_6570e80a1aa4_dev-404_no-js_chromium_1440x900_recovery_01`.
- **Observed:** both return a true `404` and `noindex`, but with JavaScript
  disabled each has no `lang`, `main`, H1, links, or body text. The ordinary
  unknown route returns the complete branded 404 without JavaScript.
- **Impact:** a person or crawler reaching either production-disabled path gets
  no recovery message or safe navigation.
- **Correction:** ensure environment-gated `notFound()` uses the same static
  root-layout/not-found response as an unknown route, or prevent these routes
  from entering the production route manifest.
- **Confidence:** high.

#### W26-M06 — Decorative Home signal obscures first-scan copy on mobile

- **Location:** `/` at 390 × 844; `src/components/marketing/home/HomeHero.tsx:34`
  and `src/components/marketing/home/home.module.css:171`.
- **Evidence:**
  `W26_6570e80a1aa4_home_default_chromium_390x844_first-scan_01`.
- **Observed:** the decorative signal field crosses the summary and prelaunch
  copy with opaque grey stage bars. The content remains in the DOM and the
  decoration is `aria-hidden`, but parts of the visible words are obscured.
- **Impact:** the key product and availability statements become harder to read
  in the smallest high-value first scan.
- **Correction:** W28/W22 should clip, move, fade, or layer the decorative field
  behind an opaque copy surface at compact widths; preserve the text and its
  static no-JavaScript reading order.
- **Confidence:** high.

#### W26-M07 — Workflow omits its requirements/support next-step section

- **Location:** `/workflow`; `src/content/workflow.ts:36` and
  `src/components/marketing/product-workflow/workflow-experience.tsx:41`.
- **Evidence:**
  `W26_6570e80a1aa4_workflow_default_chromium_1440x900_section-order_01`.
- **Observed:** the route renders its statement, complete operational ledger,
  repeated evidence chapters, and release action, but no explicit
  Requirements/support section. The source model exposes only an introduction
  and ledger; the rendered heading sequence has no requirements heading or link
  to current support evidence.
- **Conflict:** docs 03 lines 86–94 require a
  “Requirements/next step” linking current support evidence and the release
  action. W09 lines 41 and 44 require claim-derived requirements/supported-state
  panels and honest limitations/recovery links.
- **Impact:** a technical buyer can understand the workflow mechanics but
  cannot finish the route by identifying current environment requirements,
  support evidence, or the bounded path for release-specific limitations.
- **Correction:** add a claim-derived Requirements/support transcript after the
  evidence chapters and before the release action, with links to current support,
  release, and limitation sources. Do not duplicate the Product capability grid
  or imply exact macOS/client support.
- **Confidence:** high.

### Low

#### W26-L01 — The recorded Google FAQ source statement is stale

- **Location:** `content/research/2026-08-29-official-sources.md:16`.
- **Evidence:**
  `W26_6570e80a1aa4_google-faq_default_http_direct_source-drift_01`.
- **Observed:** the recorded source says FAQ rich results are limited to
  authoritative government and health sites. The maintained FAQ URL now
  redirects to Google's update entry stating that the feature is no longer
  shown and its documentation was removed after the May 2026 deprecation.
- **Impact:** research provenance is stale, although the candidate's decision
  to emit no `FAQPage` markup remains correct and conservative.
- **Correction:** update the research note to the current deprecation/removal
  source without changing the no-FAQ-schema policy.
- **Confidence:** high.

## Claim and evidence matrix

### Claim disposition

Every one of the 30 claim records parsed, every referenced repository evidence
path exists, and every selector succeeded for every allowed route at the audit
date. All claims and evidence expire on 29 September 2026 and require review
before later publication.

| Disposition                          | Count | Claim IDs                                                                                                                                                                                                                                                                                                                                             | Result                                                                                                                                            |
| ------------------------------------ | ----: | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| Verified capability                  |    10 | `claim-native-macos-app`; `claim-proxydhcp-router-authority`; `claim-explicit-service-control`; `claim-state-separation`; `claim-discovery-is-not-admission`; `claim-managed-preparation`; `claim-immutable-active-menu`; `claim-current-evidence-only`; `claim-user-media-preserved`; `claim-unqualified-paths-fail-closed`                          | PASS: wording matches accepted native boundaries; no broad outcome promotion                                                                      |
| Verified release/commercial decision |     7 | `claim-release-prelaunch`; `claim-paused-release-unavailable`; `claim-recalled-release-unavailable`; `claim-trial-launch-terms`; `claim-personal-launch-terms`; `claim-pro-launch-terms`; `claim-business-launch-terms`                                                                                                                               | PASS: current state and locked offer decisions render truthfully                                                                                  |
| Planned                              |     3 | `claim-source-in-place-publication`; `claim-business-organisation-controls`; `claim-business-offline-licence`                                                                                                                                                                                                                                         | PASS: visibly planned; never rendered as current capability                                                                                       |
| Unavailable/limitation               |    10 | `claim-release-brand-identity`; `claim-public-download-available`; `claim-signed-notarised-public-release`; `claim-broad-client-compatibility`; `claim-windows-q2-qualified`; `claim-secure-boot-qualified`; `claim-automated-install-qualified`; `claim-live-checkout-available`; `claim-support-service-level`; `claim-exact-macos-release-support` | PASS: limitations remain explicit; no download, notarisation, compatibility, automation, Secure Boot, checkout, SLA, or exact macOS support claim |

### Evidence register

| Evidence ID                              | Authority/source                   | Revision                                   | Result                                                           |
| ---------------------------------------- | ---------------------------------- | ------------------------------------------ | ---------------------------------------------------------------- |
| `evidence-owner-brand-name`              | Product-name decision record       | Current repository                         | PASS                                                             |
| `evidence-website-product-contract`      | Website doc 00                     | P0                                         | PASS                                                             |
| `evidence-website-routes-pricing-claims` | Website doc 03                     | P0                                         | PASS                                                             |
| `evidence-website-commerce-contract`     | Website doc 06                     | P0                                         | PASS                                                             |
| `evidence-native-consolidated-status`    | Native consolidated status/handoff | `abe3c5a0acf78c8d70aa65245ca3f268ee0a8e03` | PASS as status authority; not release proof                      |
| `evidence-native-architecture`           | Native architecture                | P0-bound source                            | PASS as architecture authority                                   |
| `evidence-native-known-limitations`      | Native known limitations           | P0-bound source                            | PASS                                                             |
| `evidence-native-release-checkpoint`     | Native development checkpoint      | P0-bound source                            | PASS as local checkpoint; not public-release proof               |
| `evidence-native-windows-q2-build91`     | Windows Q2 build 91 handoff        | `d3bb0bbc91ccdfda3f4c006ed1bba04b4beadd34` | PASS as open/failed-boundary evidence; not Windows qualification |

### Media

Six media records are reviewed `product-preview` concepts at generation
`website-preview-2026-08-29-a`: control room, Discover, Prepare, Publish,
Observe, and Diagnose/Recover. Each has claim IDs, allowed routes, review and
expiry dates, visible `Product preview` wording, no native-version claim, and
no sensitive or impossible UI. There are no candidate records claiming to be
verified screenshots. Result: PASS, subject to W26-M01 presentation and
W26-M06 mobile layering.

## Price, rights, and catalogue matrix

| Offer              | Source and rendered anchor | Exact rights/boundary                                                                                                                                    | Publication result                                             |
| ------------------ | -------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------- |
| Trial              | `£0` for 14 days; no card  | One verified person, one active Mac; starts on first successful activation; expiry does not delete user media/data                                       | PASS; checkout disabled                                        |
| Personal Perpetual | `£99` one time             | Personal/non-commercial; one person; two active Macs; current major version; 12 months of updates                                                        | PASS; no “lifetime” claim; qualified legal review remains open |
| Pro monthly        | `£15` per month            | Commercial use by one person; five active Macs; updates while active; standard email support with no response-time promise                               | PASS; checkout disabled                                        |
| Pro annual         | `£150` per year            | Same Pro rights; source and rendered copy state a £30, 16.7% comparison against 12 monthly payments                                                      | PASS; arithmetic matches `12 × £15 − £150 = £30`               |
| Business           | `from £749` per year       | Base of five members and ten active Macs; organisation ownership, transfers, procurement, offline licence, and priority handling are all visibly planned | PASS for source/render parity; not available for sale          |

UK consumer anchors say applicable VAT is included; Business tax treatment is
explicitly pending catalogue and qualified review. The browser performs no tax
arithmetic. `Paddle PricePreview` is the declared local-total authority.

Both sandbox and live product/price IDs are `null` with `not-configured`
placeholders; the tax category is `null`. No Paddle environment, API key, or
webhook secret was present. Therefore catalogue mapping, localisation, tax,
checkout, refund, cancellation, entitlement, and recovery are `HUMAN_GATE` or
`OPEN`, not PASS. No catalogue read or write was attempted.

## Route, metadata, schema, link, and status matrix

| Surface                                              | Direct result                                                                                                                                           | Metadata/indexing result                                                            | Disposition                                |
| ---------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------- | ------------------------------------------ |
| `/`                                                  | `200`, truthful prelaunch Home                                                                                                                          | Unique title/description; indexable; canonical and OG URL/image absent              | FAIL: W26-H03, W26-M02; W26-M06 visual     |
| `/product`                                           | `200`; required source sections present                                                                                                                 | Indexable; canonical and OG URL/image absent                                        | FAIL: W26-H03, W26-M01, W26-M02            |
| `/workflow`                                          | `200`; all five ledger stages expose input, authority, action, evidence, blocked/degraded state, next action; final requirements/support section absent | Indexable; canonical and OG URL/image absent                                        | FAIL: W26-H03, W26-M01, W26-M02, W26-M07   |
| `/pricing`                                           | `200`; all locked prices/rights; safe `503` live preview fallback                                                                                       | Canonical on frozen host; OG URL/image absent                                       | FAIL: W26-M02, W26-M03                     |
| `/business`                                          | `200`; base and planned boundaries truthful                                                                                                             | Canonical on frozen host; OG URL/image absent                                       | FAIL: W26-M02; content PASS                |
| `/download`                                          | `200`; “not available to download yet”; no artifact                                                                                                     | Canonical on frozen host; OG URL/image absent                                       | FAIL: W26-M02; release truth PASS          |
| `/release-notes`                                     | `200`; empty approved-release ledger                                                                                                                    | Canonical on frozen host; OG URL/image absent                                       | FAIL: W26-M02; publication truth PASS      |
| `/security`                                          | `200`; boundaries and unqualified claims explicit                                                                                                       | Canonical and OG URL on frozen host; no OG image                                    | FAIL: W26-M02; content PASS                |
| `/support`, `/support/licensing`, `/support/contact` | All `200`; bounded routing; no SLA or live-delivery promise                                                                                             | Canonical and OG URL on frozen host; no OG image                                    | FAIL: W26-M02; content PASS                |
| Four `/legal/*` routes                               | All `200`; clear unavailable draft shells                                                                                                               | `noindex, follow, nocache`; canonical/OG URL on frozen host; no legal body invented | PASS for draft gate; qualified review open |
| `/login`                                             | `200`                                                                                                                                                   | `noindex, nofollow, nocache`; no canonical                                          | PASS                                       |
| `/account`                                           | `200`; safe dependency-degraded view                                                                                                                    | `noindex, nofollow`; no canonical                                                   | PASS under fake/no-credential scope        |
| Unknown and invalid release-note paths               | True `404`; branded H1; Home/Product/Support/Account links                                                                                              | `noindex`; no canonical                                                             | PASS                                       |
| Production-disabled development routes               | True `404`                                                                                                                                              | `noindex`, but blank without JavaScript                                             | FAIL: W26-M05                              |
| `/robots.txt`                                        | `404` HTML                                                                                                                                              | No crawl policy                                                                     | FAIL: W26-H01                              |
| `/sitemap.xml`                                       | `404` HTML                                                                                                                                              | No sitemap                                                                          | FAIL: W26-H02                              |
| Web manifest and release feed                        | `404` HTML                                                                                                                                              | Not published                                                                       | FAIL: W26-M02                              |
| Favicons and web-app icon                            | All reviewed paths `200` with correct image media types                                                                                                 | Present in root metadata                                                            | PASS                                       |
| `/api/public/releases/current`                       | `200`, prelaunch; no-store edge policy                                                                                                                  | `X-Robots-Tag: noindex, nofollow, noarchive`                                        | PASS                                       |
| `/api/public/pricing`                                | Safe fake-mode `503`, JSON, private no-store                                                                                                            | No `X-Robots-Tag`; mixed problem origin                                             | FAIL: W26-M04 and W26-H04                  |

No rendered page contains JSON-LD. This avoids fabricated Product, Offer,
rating, review, or FAQ data, but conflicts with the source policy to publish
minimal `WebSite` data. The source `websiteJsonLd` object received HTTP 200 with
zero errors and zero warnings from Schema.org Validator; runtime publication
remains W26-M02. Official Google online rich-results and Search Console checks
against the local origin are `OPEN` until a safe public preview exists.

The public crawl used 16 seeds. After excluding same-document recovery links,
23 unique internal navigation destinations returned 2xx; no public external
links were emitted. The repository Markdown checker inspected 91 links with
zero failures. Fresh official Paddle, Google, Schema.org, GOV.UK, ICO, and WCAG
starting URLs returned 200 after redirects. The FAQ guidance drift is W26-L01.

## Browser, no-JavaScript, and first-scan results

- Six first-scan routes × 11 viewports from 320 × 568 to 2560 × 1440 produced
  66/66 status/H1/readability/overflow checks with no structural failure.
- Chromium, Firefox, and WebKit produced 18/18 representative route parity
  checks with readable content and expected status.
- Home, Product, Workflow, Pricing, Download, Support, draft Privacy, and the
  generic 404 remained readable without JavaScript. The two development-route
  exceptions are W26-M05.
- Product implements its required source sequence. Workflow's operational
  ledger is complete, but its required final requirements/support next step is
  absent under W26-M07. Both routes' first-scan evidence treatment is W26-M01.
- Pricing contains every correct amount and right, but W26-M03 keeps actual
  amounts below the first viewport.
- Home states native Mac scope, prelaunch, and the trial-list action; its compact
  visual overlap is W26-M06. Business and Download first scans state planned or
  unavailable status truthfully.
- Four mobile Lighthouse runs for Home, Product, Pricing, and Download each
  scored SEO `1.00` and Best Practices `0.96`. All meet the configured ≥0.90
  SEO and ≥0.95 Best Practices gates. The sole scored Best Practices deduction
  was a Chrome CSP inspector issue, which belongs to the security review; a
  perfect Lighthouse SEO score does not detect the missing robots, sitemap, or
  canonical coverage above.

## Release, legal, and publication gates

| Gate/state                                                                  | Evidence                                                                                    | Decision                                                             |
| --------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------- | -------------------------------------------------------------------- |
| Current `prelaunch`                                                         | Direct API, Home, Product, Workflow, Pricing, Business, Download, Release Notes             | PASS                                                                 |
| `private_beta`, `public_trial`, `available`, `paused`, `recalled` selectors | Source schemas and locked unit tests                                                        | SUBSET; not runtime-injected into immutable I1                       |
| Public artifact/download                                                    | Approved release is `null`; native signing/notarisation and compatibility gates open        | BLOCKED                                                              |
| Live checkout                                                               | All offer `checkoutEnabled` values false; catalogue/tax/legal/licensing gates open          | BLOCKED                                                              |
| Legal publication                                                           | Privacy, terms, EULA, and refund records are `0.0-draft.1`, with no approver/effective date | HUMAN_GATE; candidate correctly keeps them unavailable and `noindex` |
| Support delivery                                                            | Provider/address not configured; no response-time promise                                   | OPEN; candidate correctly avoids a live-delivery claim               |

The source tests cover verified/planned/unavailable claims, stale and missing
evidence rejection, media publication gates, legal draft rejection, pricing
preview states, checkout-disabled states, release routes, and support failure
copy. The correctly configured focused unit run passed 43 files and 610 tests.
An exploratory raw Vitest invocation omitted the repository's required config
and therefore produced alias-resolution suite errors; it is invalid evidence.
Rerunning with `tests/foundation/config/vitest.unit.config.ts` passed 610/610.

## Legal-review flags, not implementation defects

- UK consumer VAT presentation and Business tax treatment.
- Digital-content cancellation consent, refund policy, and chargeback handling.
- Privacy notice, website/product terms, EULA, and Business procurement terms.
- Definitions of person, member, active Mac/device, commercial use, transfer,
  current major version, updates, offline/grace, standard support, and priority
  handling.
- Paddle merchant-of-record responsibilities versus IPXEase controller,
  licensing, and support obligations.
- Any future support response target, availability warranty, compatibility
  warranty, security assurance, certification, or vulnerability programme.

W26 makes no legal determination. These gates remain qualified-review work even
though the candidate correctly blocks publication and checkout.

## Passed areas

- Exact stack/runtime lock and fake-vendor environment identity.
- 30/30 claims and 9/9 evidence records parse and remain current on the audit
  date; source paths and route selectors resolve.
- Capability, limitation, planned, release, support, compatibility, and security
  wording matches accepted evidence boundaries.
- No fabricated testimonials, logos, ratings, counts, badges, customers,
  adoption metrics, AI filler, “revolutionise”, or “seamless” marketing copy is
  published. Terminology-policy occurrences only define forbidden terms.
- Six conceptual media records are visibly labelled and claim-bound; no capture
  exposes sensitive or impossible product state.
- Locked Trial, Personal, Pro, and Business prices and rights match source and
  rendered output; checkout and tax arithmetic remain closed.
- Prelaunch CTA and no-download wording match the current manifest state.
- Draft legal routes remain unavailable, versioned, and `noindex`; no legal text
  is invented.
- Generic 404 and invalid release routes return true 404 responses with useful
  recovery links and noindex.
- Auth/account sample routes are excluded from indexing and expose no credential
  or production customer data.
- 23 navigational link destinations, 91 Markdown links, official source status,
  favicon media types, and source structured-data syntax passed.
- CSpell `10.1.1` checked 102 content/marketing/brand files with zero issues.
- 66 responsive, 18 cross-engine, core no-JavaScript, and four Lighthouse runs
  passed their recorded structural thresholds, apart from accepted findings.
- Four independent review roles produced no additional material finding after
  deduplication; they reconfirmed W26-H01 through W26-H04.

## External and manual limits

- No immutable public preview or deployment identity was supplied; public
  search-engine validators, Search Console, social-card fetchers, CDN headers,
  and production redirects remain `OPEN`.
- No Paddle sandbox/live credentials or catalogue IDs were supplied; catalogue,
  local tax, checkout, webhook, entitlement, cancellation, refund, and recovery
  remain `OPEN`/`HUMAN_GATE`.
- Real Safari/iOS, VoiceOver, external assistive-technology, and qualified legal
  evidence remain owned by W22/W23 or named reviewers.
- Only the current prelaunch runtime was exercised. Alternative release states
  have source/test evidence, not live I1 proof.
- Native source/checkpoint evidence is not a signed, notarised, installed,
  working public candidate. Public release remains `BLOCKED`.

## Launch blockers

1. Fix W26-H01 and publish a real production robots route.
2. Fix W26-H02 and publish a real production sitemap.
3. Fix W26-H03 on Home, Product, and Workflow.
4. Obtain and apply the W26-H04 owner-authorised canonical-origin decision
   without inventing a replacement domain.
5. Complete W26-M02 social/manifest/feed/schema publication before the SEO gate.
6. Resolve the qualified legal/tax, Paddle catalogue/checkout, licensing, and
   public-release evidence gates before sale or download.

The remaining medium content/recovery findings should be corrected before
public launch under the docs 09 rule that medium issues require an owner,
rationale, and due date.

## Reproducible commands and evidence

The disposable checkout root used below was
`/private/tmp/ipxease-w26-i1.HMdcJy/checkout/PXEase-Website`. Commands were
read-only with respect to I1 except transient ignored dependencies/build output.

```sh
SITE=/private/tmp/ipxease-w26-i1.HMdcJy/checkout/PXEase-Website
git rev-parse HEAD
git status --short --branch
git show -s --format='%H%n%P%n%cI%n%s' HEAD

node --version
/Users/terry/.npm/_npx/92aea20eff85f4be/node_modules/.bin/npm --version
env -u npm_config_allow_scripts \
  /Users/terry/.npm/_npx/92aea20eff85f4be/node_modules/.bin/npm \
  --userconfig=/dev/null --prefix "$SITE" ci
IPXEASE_VENDOR_MODE=fake \
  /Users/terry/.npm/_npx/92aea20eff85f4be/node_modules/.bin/npm \
  --userconfig=/dev/null --prefix "$SITE" run build
IPXEASE_VENDOR_MODE=fake node scripts/foundation/run-next.mjs start \
  --hostname 127.0.0.1 --port 41736

node_modules/.bin/vitest run \
  --config tests/foundation/config/vitest.unit.config.ts \
  src/content src/components/marketing src/features/releases src/features/support
node scripts/quality/check-links.mjs --path .
node_modules/.bin/cspell --no-progress --config .cspell.json \
  'src/content/**/*.{ts,md}' 'src/components/marketing/**/*.{ts,tsx}' \
  'content/**/*.{md,ts}' 'public/brand/**/*.json'

curl -sS -o /dev/null -D - http://127.0.0.1:41736/robots.txt
curl -sS -o /dev/null -D - http://127.0.0.1:41736/sitemap.xml
curl -sS -o /dev/null -D - http://127.0.0.1:41736/api/public/pricing
curl -sS http://127.0.0.1:41736/api/public/pricing
curl -sS http://127.0.0.1:41736/api/public/releases/current

node_modules/.bin/lighthouse http://127.0.0.1:41736/ \
  --only-categories=seo,best-practices --output=json \
  --chrome-flags="--headless --no-sandbox --disable-gpu" --quiet
```

The direct JSDOM and Playwright audit scripts were inline Node modules. They
iterated the route and viewport matrices in this report, used `fetch()` for
status/header/DOM parsing, launched all three Playwright engines, repeated the
no-JavaScript matrix, and wrote only the 12 screenshots and four Lighthouse
JSON files to the external evidence root.

Representative retained hashes:

| Evidence file                 | SHA-256                                                            |
| ----------------------------- | ------------------------------------------------------------------ |
| Home 390 × 844 first scan     | `e6b80b52125464eb491be785af7a4953ad083fe283d146377a3c98aa095d2ca9` |
| Product 390 × 844 first scan  | `ac6bde5c3e7ea5dc2296bef2e14c349ccd74e326db5f0a6641b2db4fb318c54a` |
| Workflow 390 × 844 first scan | `39ee76397d0323aa769f89e6f9025aac110e2c1be320bd4a26b42531eee3e55b` |
| Pricing 390 × 844 first scan  | `302cfa00006dc9f1dcb9b7ed68cb3e86fa515b2499010857b936e2dd692ac19a` |
| Home Lighthouse JSON          | `7ab79c526f456835f3ead436d4b63341a03e08096c0d9743770328158b178b10` |
| Product Lighthouse JSON       | `5fac6a193b49e83075bea64e168672d224c946bbdcc4e25aceb2170ebf227f96` |
| Pricing Lighthouse JSON       | `2b8a653a5a667ce53e9879fa4566b03365e9ac5063784992fd428eefd908063f` |
| Download Lighthouse JSON      | `f519a9671bc5e5be112d6800a878c8d4d3c82fcad07a2045c5b12634db93b759` |

W00 separately supplied the common integrated gate: static/type green; 2,199
unit tests plus one intentional skip; integration 12/12; contract 7/7;
foundation 5/5; coverage 91.53% statements, 87.84% branches, 96.49%
functions, and 93.35% lines; Next build; route-aware bundle isolation;
browser axe/keyboard 21 pass plus one expected no-JavaScript skip; source/build
secret scans; and SCA with zero findings. Those results are coordination
evidence supplied by W00, distinct from W26's independent build, 610 focused
tests, crawl, and browser checks.

## Naming and coordination scan

The handoff scan is:

```sh
rg -n -i -P '(?<![A-Za-z])pxease(?![A-Za-z])|\bcodex\b' \
  src public content emails --glob '!**/__tests__/**' \
  --glob '!**/__fixtures__/**' --glob '!**/*.test.*'
```

No coordination-name occurrence appears in shipped/runtime scope. Retained old
token matches are traceability or infrastructure only: the frozen
`pxease.com` host, repository/native evidence paths, accepted problem namespace,
an auth source dictionary word, and local skill/project paths. Report-local
coordination-name matches are the local skill path and the literal scan
expression above; neither ships. `ipxease.app` is not classified as an old
product token; its authority conflict is W26-H04. All user-facing product copy,
metadata, accessible names, and media labels observed by W26 say `IPXEase`.
The task branch prefix and project directory remain coordination infrastructure,
not product branding.

## W28 handoff

W28 should apply, without broadening claims or prices:

1. W26-H01 through W26-H03 exactly as specified.
2. W26-H04 only after owner domain authority; never infer a replacement.
3. Deduplicate and humanise Product/Workflow evidence presentation while
   retaining claim traceability.
4. Complete Open Graph URL/image, minimal `WebSite` JSON-LD, manifest, feed,
   and title mapping from reviewed sources.
5. Move a truthful price anchor into the Pricing first scan.
6. Add public-pricing `X-Robots-Tag` coverage and restore static branded 404
   recovery for production-disabled routes.
7. Add the missing claim-derived Workflow requirements/support next step.
8. Correct the compact Home decorative layering and refresh the Google FAQ
   research citation.

Rerun the exact direct HTTP, route metadata, 11-viewport, three-engine,
no-JavaScript, link, schema, source-spelling, and Lighthouse checks on the common
remediated candidate. Do not mark public release, live sale, catalogue, tax,
legal, support-delivery, or broad compatibility gates passed without their
required external evidence.

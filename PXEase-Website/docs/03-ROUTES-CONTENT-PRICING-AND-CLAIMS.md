# Routes, content, pricing, and claims

## Information architecture

### Public routes

| Route                      | Purpose                                                       | Primary CTA            |
| -------------------------- | ------------------------------------------------------------- | ---------------------- |
| `/`                        | understand the product and its point of view                  | release-state CTA      |
| `/product`                 | capabilities, boundaries, evidence, and screenshots           | view workflow / trial  |
| `/workflow`                | Discover → Prepare → Publish → Observe → Diagnose             | start trial            |
| `/pricing`                 | compare trial, perpetual, Pro, and Business                   | choose plan            |
| `/business`                | organisations, roles, activations, procurement, offline needs | contact sales / trial  |
| `/download`                | current verified release, requirements, hashes, release state | authenticated download |
| `/release-notes`           | version index                                                 | view release           |
| `/release-notes/[version]` | reviewed changes and known limitations                        | download / support     |
| `/security`                | trust boundaries, signing, privacy, reporting                 | security contact       |
| `/support`                 | common routes to help                                         | relevant support path  |
| `/support/licensing`       | activation, reveal, reset, and recovery guidance              | account                |
| `/support/contact`         | bounded support form                                          | submit request         |
| `/legal/privacy`           | privacy notice                                                | none                   |
| `/legal/terms`             | website/product terms                                         | none                   |
| `/legal/eula`              | product licence terms                                         | none                   |
| `/legal/refunds`           | trial/cancellation/refund policy                              | account/billing        |

### Authentication routes

`/login`, `/register`, `/verify-email`, `/forgot-password`, `/reset-password`, `/two-factor`, `/recovery-code`, `/passkey/setup`, `/oauth/consent`, and explicit callback/result states.

### Account routes

| Route                           | Contents                                               | Sensitive action gate                  |
| ------------------------------- | ------------------------------------------------------ | -------------------------------------- |
| `/account`                      | account summary, plan, licence status, current release | authentication                         |
| `/account/licence`              | masked key, policy, expiry/updates, reveal/rotate      | fresh auth + MFA for full key/rotation |
| `/account/devices`              | authorised device labels, platform, last seen, state   | fresh auth for deactivation            |
| `/account/downloads`            | eligible releases and verified metadata                | authentication + entitlement           |
| `/account/billing`              | plan, invoices, portal action, cancel/change previews  | fresh auth for mutation                |
| `/account/security`             | passkeys, password, TOTP, recovery codes, sessions     | fresh auth; MFA change ceremony        |
| `/account/profile`              | name, email, communication preferences                 | password/passkey step-up for email     |
| `/account/organisation`         | active organisation, members, roles, invitations       | role-specific                          |
| `/account/organisation/billing` | business plan and invoices                             | owner/billing role + fresh auth        |

Auth/account routes are `noindex`. API paths are not content routes and are excluded from the sitemap.

## Home-page content outline

### Hero

**Direction headline:** “Make network boot make sense.”  
**Support line:** PXEase is a native Mac control room that keeps preparation, publication, and boot evidence explicit.

The exact line is published only after claims review. The hero shows one useful product state or a clearly labelled preview, not a wall of unverified feature chips.

### Proof sequence

1. Existing router authority stays visible.
2. PXEase starts network services only through an explicit command.
3. Media and publication readiness remain separate.
4. Observed outcomes can be ready, blocked, degraded, or failed with a reason.

### Objection handling

- “Will it take over DHCP?”: explain ProxyDHCP and link to requirements.
- “What can I boot?”: link to the verified support matrix; never summarise planned families as shipped.
- “Can I try it safely?”: explain no-card trial, activation start, and bounded removal/recovery.
- “What happens offline?”: distinguish local app operation, licence grace, and air-gapped business licensing.
- “Is the app signed?”: show current release signature/notarisation evidence only when available.

## Product and workflow content architecture

The owner’s preferred structural reference is the Bolder Apps React Native technology page, refined substantially for PXEase. Retain its progression from an immediate answer through situations, inner workings, comparisons, and questions. Replace its generic agency cards, decorative metrics, phone mock-up, coloured-word repetition, and sales overlays with a quieter editorial system backed by native evidence.

### `/product`: what it is and where it fits

1. **Product statement:** one complete outcome-led headline, release truth, release-state CTA, and useful-scale verified app window or labelled preview.
2. **The short answer:** a concise technical explanation of PXEase’s role, ProxyDHCP boundary, and explicit service control.
3. **Evidence ribbon:** claim-backed facts or current states only. No invented adoption, speed, client, compatibility, or success-rate numbers.
4. **Situations, not personas:** concrete claim-safe jobs such as preparing media, publishing a bounded boot choice, observing a client request, and diagnosing why a path is blocked. Present them as an editorial index or route map, not a six-card carpet.
5. **Control-boundary matrix:** “PXEase controls”, “your router controls”, and “PXEase never changes silently”.
6. **Verified capability index:** grouped by Prepare, Publish, Observe, and Recover; each entry derives from the claims ledger and links to evidence/requirements.
7. **Requirements and support:** current macOS, network, firmware/client, media, and release qualification only where verified; planned and unknown states stay explicit.
8. **Limitations and recovery:** prominent fail-closed boundaries and useful next actions.
9. **Questions:** visible, concise FAQ content sourced from approved claims and support copy.

### `/workflow`: how it works

1. **Workflow statement:** a compact route diagram and one labelled media frame.
2. **Operational ledger:** numbered stages Discover, Prepare, Publish, Observe, Diagnose/Recover. Every stage exposes input, authority, action, evidence emitted, blocked/degraded state, and next action.
3. **Evidence chapters:** large verified Mac app windows or labelled previews alternate with anchored explanation and first-party topology fields. The sequence uses no device mock-up and remains complete without animation.
4. **Desired → active → observed:** show why configured intent, immutable running state, and network evidence are distinct.
5. **Readiness is plural:** media, publication, service, firmware/client, and observed outcome do not collapse into one green badge.
6. **Failure route:** trace one representative blocked path without pretending that the unfinished app has proven unsupported cases.
7. **Requirements/next step:** link to current support evidence and release-state trial/download action.

### Section and typography quality contract

- Use a small set of named compositions: signal aperture, short-answer slab, operational ledger, evidence chapter, control-boundary matrix, requirements transcript, and release CTA.
- No two consecutive sections use the same card/grid treatment. Alternating fields communicate a change in information mode, not decoration.
- Large type is optically spaced and deliberately broken per breakpoint. Body copy retains comfortable contrast, leading, and measure; mono labels are functional rather than ornamental.
- Colour does not highlight arbitrary marketing words. Accent follows the active route/evidence state.
- Icons come from the PXEase topology grammar or approved utility set; never place unrelated icons in identical grey circles merely to fill cards.
- Product media is claim-linked, useful at its rendered size, and replaceable through the versioned manifest.
- Scroll enhancement never owns content visibility. Animation-disabled, no-JS, reduced-motion, and full-page captures show every section without blank trigger fields.

## Pricing architecture

The following is the owner-approved **launch recommendation**. Prices are shown in GBP as the home-market anchor; Paddle’s price preview supplies local currency, tax, and totals. The structure still requires catalogue, legal, and working-release validation before payment is enabled.

| Offer              |       Recommended price | Customer                                 | Licence/activation                                            | Updates and support                                                                   |
| ------------------ | ----------------------: | ---------------------------------------- | ------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| Trial              | £0 for 14 days, no card | evaluation                               | 1 person, 1 active Mac; starts on first successful activation | current trial build; community/email triage                                           |
| Personal Perpetual |            £99 one time | home lab and personal/non-commercial use | 1 person, 2 active Macs; current major-version right          | 12 months of updates; paid major upgrades after coverage                              |
| Pro                |  £15/month or £150/year | independent/commercial operator          | 1 person, up to 5 active Macs                                 | all updates while active; standard email support                                      |
| Business           |          from £749/year | teams and managed environments           | 5 members, 10 active Macs; transferable activations           | organisation controls, invoice/PO path, priority support, offline licence-file option |

Commercial-use language, seat definitions, transfer limits, update rights, support response targets, offline grace, and refunds require final product/legal approval. Do not call the perpetual offer “lifetime.”

### Pricing UX rules

- Annual subscription savings are stated as an exact computed comparison, never a fake crossed-out price.
- “From” is used only when a genuine minimum configuration is purchasable.
- Tax language comes from Paddle and the customer’s location.
- The checkout button receives a server-created price/transaction reference; it never trusts an amount from the browser.
- Each plan has a clear best-for statement and a full comparison below the summary.
- Unshipped differentiators remain hidden or visibly marked “planned”; they cannot sell a higher tier.
- Cancellation defaults to end-of-period unless the customer explicitly chooses and is eligible for immediate cancellation.

### Post-decision sanity check

Before enabling live payment:

- interview 5–8 home-lab users, 5–8 independent operators, and 3–5 small-team buyers;
- test comprehension of “perpetual current major + 12 months updates”;
- compare willingness to pay against direct alternatives and the cost of manual deployment time;
- verify that real users understand the difference between £99 Personal, £15/£150 Pro, and £749+ Business without sales assistance;
- record demand for Windows/Linux servers separately; PXEase is currently Mac-native;
- make no price change based solely on a cheaper competitor because product scope, polish, support, and commercial rights differ; any later change is an explicit owner decision and catalogue migration.

## Trial contract

- One trial per verified person, with reasonable fraud controls and a support override.
- Trial duration starts at first successful licence activation, not account creation or download.
- No payment card is required.
- Trial expiry never deletes user-owned media or application data.
- The account shows the exact start/end time, remaining devices, and conversion options.
- Offline trial behaviour is bounded and shorter than paid grace; clock tamper and reinstall abuse are handled by the licensing authority, not bespoke obfuscation.
- A failed provisioning event does not consume the trial. Reconciliation repairs it.

## Claims ledger

Every feature statement is a typed record:

```ts
type ClaimStatus = "verified" | "planned" | "unavailable";

interface ProductClaim {
  id: string;
  short: string;
  detail: string;
  status: ClaimStatus;
  evidencePaths: string[];
  nativeVersion?: string;
  reviewedAt: string;
  reviewer: string;
  allowedRoutes: string[];
  expiresAt?: string;
}
```

Rules:

- Only `verified` renders as current product capability.
- `planned` may appear only in a clearly labelled roadmap context approved for publication.
- `unavailable` is useful for explicit limitations, not hidden.
- Claims with expired evidence fail the build for routes that attempt to publish them.
- Screenshots reference the same claim IDs.
- Green/ready language requires accepted native evidence, not an implementation file or local unit test alone.

## Content system

- Core marketing, plan, FAQ, navigation, and claims data use typed TypeScript modules for compile-time checks.
- Release notes use reviewed MDX with a strict component allowlist and no arbitrary scripts.
- Legal copy is versioned separately and requires named approval.
- No headless CMS at launch. Add one only when non-developers have a demonstrated publishing workflow that justifies another trust boundary.
- All copy uses UK English unless product terms require a protocol spelling.

## SEO and structured data

- Unique title/description/canonical/Open Graph data per public route.
- `SoftwareApplication` and `Product` JSON-LD only when values are accurate.
- `Offer` values are generated from active catalogue projections, including currency and availability.
- No `AggregateRating`, testimonial, or review markup without real public evidence.
- FAQ markup is used only for visible FAQ content and only if current search guidance permits it.
- Release notes include `SoftwareSourceCode` only if source is actually public; otherwise use article/software release semantics.
- Generate `sitemap.xml`, `robots.txt`, favicons, web manifest, Open Graph images, and a release-note feed from reviewed source data.

## Error-state content

| State                        | Required message                                         | Required actions                                            |
| ---------------------------- | -------------------------------------------------------- | ----------------------------------------------------------- |
| 404                          | No boot route for this address                           | Home, Product, Support, Account                             |
| global 500                   | The control path failed safely                           | retry, status/support reference, request ID                 |
| session expired              | Your secure session ended                                | sign in; preserve safe form data only                       |
| no entitlement               | This account has no active PXEase entitlement            | pricing, restore purchase, support                          |
| licence provisioning delayed | Payment is confirmed; licence setup is still reconciling | refresh status, email confirmation, support after threshold |
| release paused/recalled      | This release is not available                            | reason/security note, prior safe release if approved        |
| offline/vendor degraded      | Live account data is temporarily unavailable             | retry; explain what remains safe locally                    |
| access denied                | You do not have permission for this organisation action  | return to account; request owner help                       |

Messages do not reveal whether another account, licence, organisation, or email exists.

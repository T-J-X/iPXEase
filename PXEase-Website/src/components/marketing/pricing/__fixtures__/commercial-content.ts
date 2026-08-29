/**
 * integration-seam: test-only double for W03 `@/content/pricing`.
 * It is never imported by production code and contains no vendor identifier.
 */
import type {
  BusinessPageContent,
  PricingPageContent,
} from "../pricing-view-model";

export const pricingContentFixture = {
  metadata: {
    title: "Pricing | IPXEase",
    description: "Compare the owner-approved IPXEase launch offers and rights.",
  },
  eyebrow: "Plans and rights",
  title: "Choose by how you work",
  introduction:
    "Start with evaluation, personal use, independent commercial work, or a planned organisation licence. Each route keeps its ownership and update boundaries visible.",
  termSelector: {
    legend: "Show Pro price",
    monthlyLabel: "Monthly",
    annualLabel: "Annual",
    submitLabel: "Update comparison",
  },
  annualComparison: {
    label: "Annual comparison",
    detail:
      "Pay annually and save £30, an explicit 16.7% against 12 monthly payments.",
  },
  previewMessages: {
    loading: {
      label: "Checking local price",
      message:
        "Static catalogue prices are visible while Paddle PricePreview is checked.",
      announcement: "Local price preview is loading.",
    },
    authoritative: {
      label: "Local price preview",
      message:
        "Paddle PricePreview supplied the formatted totals and tax disclosures below.",
      announcement: "Local prices are available.",
    },
    fallback: {
      label: "Catalogue projection",
      message:
        "Paddle PricePreview is not available, so the approved GBP planning anchors are shown. Checkout remains unavailable.",
      announcement: "Static catalogue prices are shown.",
    },
    "unsupported-locale": {
      label: "Locale not supported",
      message:
        "A local preview is not available for this locale. The approved GBP planning anchors are shown and checkout remains unavailable.",
      announcement:
        "The requested pricing locale is unsupported; static catalogue prices are shown.",
    },
    error: {
      label: "Price preview unavailable",
      message:
        "The local price service did not return a complete safe preview. Static catalogue prices are shown and checkout remains unavailable.",
      announcement:
        "The local price preview failed; static catalogue prices are shown.",
    },
  },
  fallbackPrices: {
    trial: {
      formattedTotal: "£0",
      cadence: "for 14 days, no card",
      taxDisclosure: "No payment card is required.",
    },
    personal: {
      formattedTotal: "£99",
      cadence: "one time",
      taxDisclosure:
        "UK consumer price includes applicable VAT. Paddle PricePreview supplies local currency, applicable tax, and the checkout total.",
    },
    "pro-monthly": {
      formattedTotal: "£15",
      cadence: "per month",
      taxDisclosure:
        "UK consumer price includes applicable VAT. Paddle PricePreview supplies local currency, applicable tax, and the checkout total.",
    },
    "pro-annual": {
      formattedTotal: "£150",
      cadence: "per year",
      taxDisclosure:
        "UK consumer price includes applicable VAT. Paddle PricePreview supplies local currency, applicable tax, and the checkout total.",
    },
    business: {
      formattedTotal: "£749",
      cadence: "per year",
      qualifier: "from",
      taxDisclosure:
        "Business tax treatment is pending catalogue and qualified legal review. Paddle PricePreview will show applicable tax and the checkout total.",
    },
  },
  fallbackTaxDisclosure:
    "These are GBP planning anchors. UK consumer prices include applicable VAT; Business tax treatment is pending catalogue and qualified legal review. Paddle PricePreview is the localisation and total authority.",
  priceSourceLabels: {
    paddle: "Formatted total from Paddle PricePreview.",
    catalogue: "Static GBP planning anchor.",
  },
  plans: [
    {
      id: "trial",
      routeLabel: "01 / Evaluate",
      name: "Trial",
      bestFor: "One person evaluating IPXEase on one Mac.",
      description:
        "A free 14-day evaluation with no payment card. Time starts at the first successful licence activation.",
      entitlements: [
        { label: "Use", value: "Evaluation by one verified person." },
        { label: "Active Macs", value: "One active Mac." },
        {
          label: "Updates",
          value: "The current trial build during the evaluation.",
        },
        {
          label: "Support",
          value: "Community and email triage; no response-time promise.",
        },
      ],
      action: {
        kind: "link",
        href: "/",
        label: "Join the trial list",
        supportingText:
          "IPXEase is prelaunch; no public trial is available yet.",
      },
    },
    {
      id: "personal",
      routeLabel: "02 / Keep",
      name: "Personal Perpetual",
      bestFor: "One person using IPXEase for personal, non-commercial work.",
      description:
        "A perpetual right to the current major version, with 12 months of updates from purchase.",
      entitlements: [
        { label: "Use", value: "Personal and non-commercial use." },
        { label: "People", value: "One person." },
        { label: "Active Macs", value: "Up to two active Macs." },
        {
          label: "Coverage",
          value:
            "Current major version; updates released in the first 12 months.",
        },
      ],
      action: {
        kind: "checkout",
        label: "Buy Personal",
        offerKey: "personal",
        supportingText: "Checkout is not available during prelaunch.",
      },
    },
    {
      id: "pro",
      routeLabel: "03 / Operate",
      name: "Pro",
      bestFor: "One commercial operator working across up to five active Macs.",
      description:
        "Commercial use with continuous upgrades while the subscription is active.",
      entitlements: [
        { label: "Use", value: "Commercial use by one person." },
        { label: "Active Macs", value: "Up to five active Macs." },
        { label: "Coverage", value: "All updates while subscribed." },
        {
          label: "Support",
          value: "Standard email support; no response-time promise.",
        },
      ],
      action: {
        kind: "checkout",
        label: "Choose Pro",
        offerKey: "pro",
        supportingText: "Checkout is not available during prelaunch.",
      },
    },
    {
      id: "business",
      routeLabel: "04 / Organise",
      name: "Business",
      bestFor:
        "A team that needs shared ownership, procurement, or offline licensing.",
      description:
        "The owner-approved base is five members and ten active Macs. Organisation features remain planned until their gates pass.",
      entitlements: [
        {
          label: "Ownership",
          value: "Planned — commercial use owned by one organisation.",
        },
        { label: "Members", value: "Planned — five in the base plan." },
        {
          label: "Active Macs",
          value: "Planned — ten in the base plan.",
        },
        {
          label: "Operations",
          value:
            "Planned — transfers, invoice/PO path, offline file, and priority handling without an SLA.",
        },
      ],
      action: {
        kind: "link",
        href: "/support/contact",
        label: "Discuss Business",
        supportingText: "Business is not yet available to buy.",
      },
    },
  ],
  comparison: {
    title: "The rights, line by line",
    introduction:
      "Compare who owns the licence, where it can be active, what work it permits, and what remains planned.",
    caption:
      "Comparison of Trial, Personal Perpetual, Pro, and the planned Business offer.",
    rows: [
      {
        id: "people",
        label: "People or members",
        values: {
          trial: { value: "1 verified person" },
          personal: { value: "1 person" },
          pro: { value: "1 person" },
          business: { value: "5 members", detail: "Planned base" },
        },
      },
      {
        id: "macs",
        label: "Active Macs",
        values: {
          trial: { value: "1" },
          personal: { value: "2" },
          pro: { value: "5" },
          business: { value: "10", detail: "Planned base" },
        },
      },
      {
        id: "commercial",
        label: "Commercial rights",
        values: {
          trial: { value: "Evaluation only" },
          personal: { value: "Not included" },
          pro: { value: "Included" },
          business: { value: "Planned" },
        },
      },
      {
        id: "updates",
        label: "Version and update coverage",
        values: {
          trial: { value: "Current trial build" },
          personal: {
            value: "Current major",
            detail: "12 months of updates",
          },
          pro: { value: "All updates", detail: "While subscribed" },
          business: {
            value: "All updates",
            detail: "Planned; while subscribed",
          },
        },
      },
      {
        id: "organisation",
        label: "Organisation ownership",
        values: {
          trial: { value: "Not included" },
          personal: { value: "Not included" },
          pro: { value: "Not included" },
          business: { value: "Planned" },
        },
      },
      {
        id: "activation-transfers",
        label: "Activation transfers",
        values: {
          trial: { value: "Not specified" },
          personal: { value: "Not specified" },
          pro: { value: "Not specified" },
          business: { value: "Audited and rate-limited (planned)" },
        },
      },
      {
        id: "offline",
        label: "Signed offline licence file",
        values: {
          trial: { value: "Not included" },
          personal: { value: "Not included" },
          pro: { value: "Not included" },
          business: { value: "Optional and planned" },
        },
      },
      {
        id: "support",
        label: "Support",
        values: {
          trial: { value: "Not specified" },
          personal: { value: "Not specified" },
          pro: { value: "Standard email; no promised response time" },
          business: {
            value: "Priority handling planned; no promised response time",
          },
        },
      },
      {
        id: "procurement",
        label: "Procurement",
        values: {
          trial: { value: "Not included" },
          personal: { value: "Not included" },
          pro: { value: "Not included" },
          business: { value: "Invoice and purchase-order path (planned)" },
        },
      },
    ],
  },
  terms: {
    title: "Before you choose",
    introduction:
      "The short version of activation, cancellation, updates, refunds, and tax. Draft legal pages remain visibly subject to qualified review.",
    items: [
      {
        id: "trial-start",
        title: "Trial activation",
        description:
          "The 14 days start at first successful licence activation. A failed provisioning event does not consume the trial.",
      },
      {
        id: "personal-right",
        title: "Personal version right",
        description:
          "Personal keeps the current major version. Its 12-month update window does not make later major upgrades free.",
        href: "/legal/eula",
        linkLabel: "Read the draft EULA status",
      },
      {
        id: "subscription-cancel",
        title: "Subscription cancellation",
        description:
          "Pro cancellation defaults to the end of the paid period. The account must show the exact access end date before confirmation.",
        href: "/account/billing",
        linkLabel: "Go to account billing",
      },
      {
        id: "changes-refunds",
        title: "Changes and refunds",
        description:
          "Paddle previews plan changes and proration. Refund and digital-content terms remain draft pending qualified review.",
        href: "/legal/refunds",
        linkLabel: "Read the draft refunds status",
      },
    ],
  },
  faq: {
    title: "Pricing questions",
    introduction:
      "Answers about trial timing, Personal version rights, the Pro annual comparison, and tax authority.",
    items: [
      {
        id: "trial-start",
        question: "When does the 14-day trial start?",
        answer:
          "At first successful licence activation, not account creation or download. No payment card is required.",
        href: "/support/licensing",
        linkLabel: "Open Licensing Help",
      },
      {
        id: "personal-perpetual",
        question: "What does Personal Perpetual include?",
        answer:
          "Current-major use for one person's non-commercial work on two active Macs, with 12 months of updates. Final wording needs qualified review.",
      },
      {
        id: "pro-annual",
        question: "How does Pro annual compare with monthly?",
        answer:
          "The owner-approved annual price is £150. It saves £30, or 16.7%, against 12 payments of £15.",
      },
      {
        id: "tax",
        question: "Does the displayed price include tax?",
        answer:
          "GBP is the planning anchor. Paddle PricePreview must provide local currency, applicable tax, and the checkout total.",
      },
    ],
  },
  commerceMode: "disabled",
  commerceUnavailableReason:
    "IPXEase is prelaunch. Live checkout is disabled and no purchase can be started.",
} as const satisfies PricingPageContent;

export const businessContentFixture = {
  metadata: {
    title: "Business | IPXEase",
    description:
      "Review the planned IPXEase organisation, procurement, and offline licensing boundaries.",
  },
  eyebrow: "Planned organisation licence",
  title: "Shared ownership, with the boundaries visible",
  introduction:
    "Business is the owner-approved shape for teams that need managed ownership, activations, procurement, or signed offline licensing. It is not yet available to buy.",
  priceContext:
    "The planned base covers five members and ten active Macs. Tax, checkout, account, licensing, and legal gates must pass before sale.",
  values: {
    title: "What the Business premium is for",
    introduction:
      "The near-Pro price floor exchanges individual ownership for planned organisation controls and operational buying paths.",
    items: [
      {
        id: "organisation",
        label: "01 / Ownership",
        title: "One organisation, not five loose accounts",
        description:
          "The planned owner is the organisation, with five members in the base plan.",
      },
      {
        id: "activation",
        label: "02 / Devices",
        title: "Ten managed active Macs",
        description:
          "The planned base includes ten active Macs and audited, rate-limited transfers.",
      },
      {
        id: "procurement",
        label: "03 / Buying",
        title: "A procurement path",
        description:
          "Invoice and purchase-order handling is planned, subject to approved business and tax terms.",
      },
      {
        id: "offline",
        label: "04 / Offline",
        title: "A signed licence-file option",
        description:
          "An optional signed offline workflow is planned; its lifecycle policy is not approved.",
      },
    ],
  },
  controlLedger: {
    title: "The base-plan control ledger",
    introduction:
      "These are plan directions, not shipped capability claims. Each remains gated by account, licensing, commerce, and legal evidence.",
    rows: [
      { label: "Owner", value: "One organisation (planned)" },
      { label: "Members", value: "Five in the base plan (planned)" },
      { label: "Active Macs", value: "Ten in the base plan (planned)" },
      { label: "Transfers", value: "Audited and rate limited (planned)" },
      {
        label: "Support",
        value: "Priority handling; no response time or uptime promise",
      },
    ],
  },
  procurement: {
    title: "A procurement conversation, not a fake funnel",
    introduction:
      "No instant quote or invented sales promise. The contact path collects enough context for a reviewed response.",
    steps: [
      {
        id: "context",
        label: "01",
        title: "Describe the operating context",
        description:
          "Share member, Mac, ownership, network, offline, and purchasing requirements without sending secrets.",
      },
      {
        id: "review",
        label: "02",
        title: "Review fit and open terms",
        description:
          "IPXEase can identify planned coverage, unresolved capability, and the legal or catalogue decisions still required.",
      },
      {
        id: "confirm",
        label: "03",
        title: "Confirm only approved terms",
        description:
          "A purchase path appears only after product, tax, account, licensing, and business-term gates pass.",
      },
    ],
  },
  offline: {
    title: "Offline does not mean unbounded",
    description:
      "The planned option uses signed licence material that IPXEase can verify without a live vendor call.",
    limitation:
      "Issuance, renewal, expiry, recovery, transfer, grace, and air-gapped support policy are not approved. No current offline availability is promised.",
  },
  faq: {
    title: "Business questions",
    introduction:
      "Straight answers about availability, the base configuration, offline operation, and support.",
    items: [
      {
        id: "buy-now",
        question: "Can my organisation buy IPXEase now?",
        answer:
          "No. IPXEase is in prelaunch, live checkout is disabled, and Business account and licensing controls remain planned.",
        href: "/support/contact",
        linkLabel: "Contact support",
      },
      {
        id: "included",
        question: "What is the planned base configuration?",
        answer:
          "Five members and ten active Macs from £749 per year. Transfer, procurement, offline, tax, and support terms still need implementation and qualified review.",
        href: "/pricing",
        linkLabel: "Compare all plans",
      },
      {
        id: "air-gapped",
        question: "Does Business work in an air-gapped environment?",
        answer:
          "A signed offline licence-file option is planned. Its lifecycle policy is not approved, so current air-gapped availability is not promised.",
        href: "/support/licensing",
        linkLabel: "Review licensing help",
      },
      {
        id: "priority",
        question: "What does priority support guarantee?",
        answer:
          "No service level is published. Response targets and exclusions need operational and legal approval.",
        href: "/legal/terms",
        linkLabel: "Read the draft terms status",
      },
    ],
  },
  cta: {
    title: "Bring the requirements, not a purchase order",
    description:
      "Tell IPXEase what your team needs. The response will separate planned fit from unresolved terms without promising a sale.",
    href: "/support/contact?topic=business",
    label: "Discuss Business",
    supportingText:
      "No response time, availability date, or service level is promised.",
  },
} as const satisfies BusinessPageContent;

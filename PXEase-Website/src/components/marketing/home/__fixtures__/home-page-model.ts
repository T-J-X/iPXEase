import type { HomePageModel } from "../home-page-model";

// integration-seam: This synthetic model is test-only. W03 remains the sole
// production owner of route copy, claims, media, pricing, and release state.
export const prelaunchHomePageModelFixture: HomePageModel = {
  bootSignal: {
    claimIds: ["separate-evidence"],
    eyebrow: "Synthetic narrative",
    stages: [
      {
        description:
          "Read the selected interface and existing router boundary.",
        evidence: "Interface and authority remain explicit.",
        evidenceLabel: "Input",
        id: "discover",
        label: "Discover",
      },
      {
        description:
          "Prepare media without treating preparation as publication.",
        evidence: "Prepared state is recorded separately.",
        evidenceLabel: "Readiness",
        id: "prepare",
        label: "Prepare",
      },
      {
        description: "Publish a bounded boot choice through explicit control.",
        evidence: "The service state has a named owner.",
        evidenceLabel: "Control",
        id: "publish",
        label: "Publish",
      },
      {
        description:
          "Wait for a real client request before claiming an outcome.",
        evidence: "Observed evidence remains distinct from readiness.",
        evidenceLabel: "Proof",
        id: "observe",
        label: "Observe",
      },
    ],
    summary: "Test-only copy exercises the W11 composition slot.",
    title: "A request crosses explicit control boundaries.",
  },
  disclosedClaimIds: ["release-prelaunch", "public-download-unavailable"],
  finalCta: {
    claimIds: ["public-download-unavailable"],
    heading: "Follow the release evidence.",
    summary: "No download is presented before an artifact is verified.",
  },
  hero: {
    claimIds: ["release-prelaunch"],
    eyebrow: "Native network boot control",
    heading: "Make network boot make sense.",
    secondaryAction: {
      href: "/workflow",
      label: "Inspect the workflow",
    },
    summary: "Test-only copy for the complete first-viewport contract.",
  },
  preview: {
    alt: "",
    claimIds: ["explicit-control", "separate-evidence"],
    facts: [
      {
        label: "Router authority",
        state: "neutral",
        value: "Explicit",
      },
      {
        label: "Service control",
        state: "proved",
        value: "Start and Stop",
      },
      {
        label: "Observed evidence",
        state: "blocked",
        value: "Awaiting a client request",
      },
    ],
    id: "synthetic-home-preview",
    kind: "product-preview",
    label: "Product preview",
    longDescription:
      "A synthetic control surface separates router authority, explicit service control, and observed evidence.",
    status: "approved",
    summary: "A conceptual treatment, not a native product screenshot.",
    title: "Control and evidence stay separate.",
  },
  pricing: {
    claimIds: ["commercial-terms"],
    eyebrow: "Catalogue preview",
    heading: "Choose only when the release path is clear.",
    offers: [
      {
        bestFor: "Evaluation after a verified release exists.",
        cadence: "test-only cadence",
        claimIds: ["commercial-terms"],
        id: "synthetic-trial",
        name: "Trial",
        price: "£0",
        statusLabel: "Catalogue proposal",
        summary: "Synthetic offer detail exercises the pricing record.",
      },
    ],
    pricingHref: "/pricing",
    pricingLabel: "Review pricing",
    summary: "Synthetic pricing copy exercises the summary composition.",
  },
  productTruths: {
    claimIds: ["router-authority", "explicit-control", "separate-evidence"],
    eyebrow: "Product truth",
    heading: "Authority, action, and proof are distinct.",
    items: [
      {
        claimIds: ["router-authority"],
        detail: "The existing router remains the DHCP authority.",
        evidenceLabel: "Authority named",
        title: "Router authority is explicit.",
      },
      {
        claimIds: ["explicit-control"],
        detail: "Service control is an intentional Start or Stop action.",
        evidenceLabel: "Action named",
        title: "Start and Stop stay visible.",
      },
      {
        claimIds: ["separate-evidence"],
        detail: "Prepared state is not presented as observed network proof.",
        evidenceLabel: "Evidence bounded",
        title: "Readiness is not proof.",
      },
    ],
    summary: "Synthetic copy exercises three verified product truths.",
  },
  proof: {
    claimIds: ["release-prelaunch", "public-download-unavailable"],
    eyebrow: "Release proof",
    heading: "Evidence constrains the next action.",
    items: [
      {
        claimIds: ["bounded-failure"],
        detail: "The preview names the blocked state and next action.",
        id: "synthetic-bounded-failure",
        label: "Failure boundary",
        stateLabel: "Visible",
      },
    ],
    securityHref: "/security",
    securityLabel: "Read the security model",
    summary: "Synthetic proof copy does not imply a public release.",
  },
  release: {
    artifactVerified: false,
    claimIds: ["release-prelaunch", "public-download-unavailable"],
    detail: "No public artifact has been verified for this test fixture.",
    label: "Prelaunch",
    primaryAction: {
      disabled: false,
      href: "/release-updates",
      intent: "trial-list",
      label: "Join release updates",
    },
    state: "prelaunch",
  },
  useCases: {
    claimIds: ["router-authority"],
    eyebrow: "Use cases",
    heading: "The operator stays in control.",
    items: [
      {
        claimIds: ["router-authority"],
        fit: "Existing network",
        id: "synthetic-existing-router",
        job: "Add a bounded network boot path.",
        proofNeeded: "Confirm router authority before any service starts.",
      },
    ],
    summary: "Synthetic use-case copy is grounded in a verified boundary.",
  },
  verifiedClaimIds: [
    "bounded-failure",
    "commercial-terms",
    "explicit-control",
    "router-authority",
    "separate-evidence",
  ],
  workflow: {
    claimIds: [
      "router-authority",
      "explicit-control",
      "separate-evidence",
      "bounded-failure",
    ],
    eyebrow: "Operational ledger",
    heading: "Each stage names its evidence.",
    stages: [
      {
        action: "Prepare the bounded service configuration.",
        authority: "Operator and existing router",
        blocked: "Router authority is not confirmed.",
        claimIds: ["router-authority", "bounded-failure"],
        degraded: "Incomplete preparation remains visibly incomplete.",
        evidence: "A reviewed configuration state",
        id: "synthetic-prepare",
        input: "Interface and router authority",
        label: "Prepare",
        nextAction: "Start explicitly when the boundary is understood.",
      },
      {
        action: "Start the service explicitly.",
        authority: "Operator",
        blocked: "A required listener is unavailable.",
        claimIds: ["explicit-control", "separate-evidence"],
        degraded: "Stale evidence cannot remain presented as current.",
        evidence: "Observed request evidence remains separate.",
        id: "synthetic-observe",
        input: "Prepared configuration",
        label: "Observe",
        nextAction: "Inspect the first network object or stop safely.",
      },
    ],
    summary:
      "Synthetic stages exercise input, authority, action, evidence, failure, and next action.",
    workflowHref: "/workflow",
    workflowLabel: "See the complete workflow",
  },
};

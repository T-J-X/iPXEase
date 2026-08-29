import type {
  EvidenceReference,
  ExperienceHero,
  OperationalStage,
  ProductPreviewMedia,
  SectionHeading,
} from "./content-contract";
import type {
  ProductRouteDocument,
  WorkflowRouteDocument,
} from "./route-document-contract";

// Integration seam: W03 owns the production records exported by
// `@/content/routes`. These synthetic records remain test-only and deliberately
// carry no IPXEase claim, release, vendor, or native-build identifiers.

function evidence(
  id: string,
  disposition: EvidenceReference["disposition"] = "verified",
): readonly EvidenceReference[] {
  return [
    {
      claimId: `fixture-claim-${id}`,
      evidenceId: `FIXTURE-EVIDENCE-${id}`,
      disposition,
      label: `Fixture evidence ${id}`,
      href: "#fixture-evidence",
    },
  ];
}

function heading(id: string, title: string): SectionHeading {
  return {
    id,
    eyebrow: "Fixture section",
    title,
    introduction: "Synthetic explanatory copy for component contract tests.",
  };
}

function preview(id: string, title: string): ProductPreviewMedia {
  return {
    id: `fixture-media-${id}`,
    kind: "product-preview",
    label: "Product preview",
    uiGeneration: "fixture-only",
    appearance: "light",
    alt: `${title} fixture preview`,
    longDescription: "A synthetic two-field preview used only by render tests.",
    caption: "Fixture preview; not a product screenshot.",
    approval: "approved",
    evidence: evidence(`media-${id}`),
    windowTitle: title,
    stateLabel: "Fixture state",
    panels: [
      {
        label: "Fixture panel",
        title: "Synthetic values",
        fields: [
          { label: "Input", value: "Fixture input" },
          { label: "Result", value: "Fixture result", tone: "verified" },
        ],
      },
    ],
  };
}

function hero(route: "/product" | "/workflow"): ExperienceHero {
  return {
    eyebrow: "Fixture experience",
    title: `${route.slice(1)} route fixture`,
    summary: "Synthetic summary used to verify complete server rendering.",
    releaseTruth: "Fixture release state",
    primaryAction: { label: "Read fixture", href: "#fixture-evidence" },
    secondaryAction: { label: "Open support", href: "/support" },
    media: preview(`${route.slice(1)}-hero`, "Fixture overview"),
    evidence: evidence(`${route.slice(1)}-hero`),
  };
}

const trustDestinations = [
  {
    label: "Fixture support",
    href: "/support",
    description: "Synthetic trust destination for navigation tests.",
  },
] as const;

const releaseAction = {
  eyebrow: "Fixture release",
  title: "Check the fixture state",
  summary: "Synthetic release copy for composition tests.",
  statusLabel: "Fixture only",
  tone: "neutral",
  primaryAction: { label: "View fixture evidence", href: "#fixture-evidence" },
  secondaryAction: { label: "Read support", href: "/support" },
  evidence: evidence("release"),
} as const;

export const productFixtureDocument = {
  metadata: {
    title: "Product fixture",
    description: "Test-only product route document.",
  },
  structuredData: [
    {
      "@context": "https://schema.org",
      "@type": "WebPage",
      name: "Product fixture",
    },
  ],
  content: {
    route: "/product",
    hero: hero("/product"),
    shortAnswer: {
      heading: heading("fixture-short-answer", "A short fixture answer"),
      paragraphs: ["Synthetic short-answer paragraph."],
      evidence: evidence("short-answer"),
    },
    evidenceRibbon: {
      heading: heading("fixture-evidence", "Fixture evidence ribbon"),
      items: [
        {
          label: "Fixture signal",
          statement: "Synthetic evidence statement",
          detail: "No public claim is represented by this record.",
          tone: "verified",
          evidence: evidence("ribbon"),
        },
      ],
    },
    situations: {
      heading: heading("fixture-situations", "Fixture situations"),
      items: [
        {
          id: "fixture-situation",
          index: "01",
          title: "Inspect a synthetic situation",
          summary: "Navigate to the matching fixture section.",
          destinationId: "fixture-boundaries",
          evidence: evidence("situation"),
        },
      ],
    },
    boundaries: {
      heading: heading("fixture-boundaries", "Fixture control boundaries"),
      items: [
        {
          subject: "Fixture subject",
          productAuthority: "Synthetic product authority",
          routerAuthority: "Synthetic external authority",
          silentChangeBoundary: "No silent fixture change",
          evidence: evidence("boundary"),
        },
      ],
    },
    capabilityIndex: {
      heading: heading("fixture-capabilities", "Fixture capability index"),
      groups: [
        {
          label: "Fixture group",
          introduction: "Synthetic grouping copy.",
          capabilities: [
            {
              id: "fixture-capability",
              title: "Render a fixture capability",
              detail: "This is not a public product capability.",
              requirementHref: "#fixture-requirements",
              evidence: evidence("capability"),
            },
          ],
        },
      ],
    },
    requirements: {
      heading: heading("fixture-requirements", "Fixture requirements"),
      items: [
        {
          label: "Fixture prerequisite",
          value: "Synthetic value",
          detail: "Test-only requirement copy.",
          tone: "attention",
          evidence: evidence("requirement"),
        },
      ],
    },
    limitations: {
      heading: heading("fixture-limitations", "Fixture limitations"),
      items: [
        {
          title: "Fixture limitation",
          statusLabel: "Unavailable in fixture",
          detail: "Synthetic limitation copy.",
          impact: "Used to verify fail-closed presentation.",
          nextAction: {
            label: "Read fixture evidence",
            href: "#fixture-evidence",
          },
          tone: "unavailable",
          evidence: evidence("limitation", "unavailable"),
        },
      ],
    },
    questions: {
      heading: heading("fixture-questions", "Fixture questions"),
      items: [
        {
          question: "Is this fixture a public product claim?",
          answer: ["No. It exists only inside the W09 test subtree."],
          evidence: evidence("question"),
        },
      ],
    },
    trustDestinations,
    releaseAction,
  },
} satisfies ProductRouteDocument;

const stageNames = [
  ["discover", "Discover"],
  ["prepare", "Prepare"],
  ["publish", "Publish"],
  ["observe", "Observe"],
  ["diagnose-recover", "Diagnose / Recover"],
] as const;

const stages: readonly OperationalStage[] = stageNames.map(
  ([id, name], index) => ({
    id,
    index: String(index + 1).padStart(2, "0"),
    name,
    summary: `Synthetic ${name} summary.`,
    packetLabel: `Fixture ${name} packet`,
    input: "Fixture input",
    authority: "Fixture authority",
    action: "Fixture action",
    evidenceEmitted: "Fixture evidence output",
    blockedState: "Fixture blocker",
    nextAction: "Fixture next action",
    evidence: evidence(`stage-${id}`),
  }),
);

export const workflowFixtureDocument = {
  metadata: {
    title: "Workflow fixture",
    description: "Test-only workflow route document.",
  },
  structuredData: [
    {
      "@context": "https://schema.org",
      "@type": "HowTo",
      name: "Workflow fixture",
    },
  ],
  content: {
    route: "/workflow",
    hero: hero("/workflow"),
    ledger: {
      heading: heading("fixture-ledger", "Fixture operational ledger"),
      stages,
    },
    chapters: {
      heading: heading("fixture-chapters", "Fixture evidence chapters"),
      items: stageNames.map(([stageId, name], index) => ({
        id: `fixture-chapter-${stageId}`,
        stageId,
        eyebrow: `Fixture chapter ${index + 1}`,
        title: `${name} fixture chapter`,
        paragraphs: [`Synthetic ${name} explanatory paragraph.`],
        topologyLabel: `Fixture topology for ${name}`,
        media: preview(`chapter-${stageId}`, `${name} fixture window`),
        detailSummary: `Inspect synthetic ${name} detail`,
        details: [{ label: "Fixture field", value: `Fixture ${name} value` }],
        evidence: evidence(`chapter-${stageId}`),
      })),
    },
    stateModel: {
      heading: heading("fixture-state", "Fixture state distinctions"),
      items: ["Desired", "Active", "Observed"].map((label, index) => ({
        index: String(index + 1).padStart(2, "0"),
        label,
        definition: `Synthetic ${label.toLowerCase()} definition.`,
        consequence: `Synthetic ${label.toLowerCase()} consequence.`,
        evidence: evidence(`state-${label.toLowerCase()}`),
      })),
    },
    readiness: {
      heading: heading("fixture-readiness", "Fixture readiness facets"),
      items: ["Media", "Firmware", "Client"].map((label) => ({
        label,
        status: "Fixture status",
        explanation: `Synthetic ${label.toLowerCase()} readiness copy.`,
        tone: "attention" as const,
        evidence: evidence(`readiness-${label.toLowerCase()}`),
      })),
    },
    failureRoute: {
      heading: heading("fixture-failure", "Fixture failure route"),
      items: [
        {
          index: "01",
          observation: "Fixture observation",
          interpretation: "Fixture interpretation",
          nextAction: "Fixture recovery action",
          evidence: evidence("failure-step"),
        },
      ],
    },
    requirements: {
      heading: heading("fixture-workflow-requirements", "Fixture requirements"),
      items: [
        {
          label: "Fixture workflow prerequisite",
          value: "Synthetic value",
          detail: "Test-only requirement copy.",
          tone: "attention",
          evidence: evidence("workflow-requirement"),
        },
      ],
    },
    trustDestinations,
    releaseAction,
  },
} satisfies WorkflowRouteDocument;

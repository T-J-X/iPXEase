// Integration seam: test-only structural double for W03 `@/content/routes`.
// Production code derives its types from the canonical producer values.
export type EvidenceDisposition = "verified" | "unavailable";

export type EvidenceReference = Readonly<{
  claimId: string;
  evidenceId: string;
  disposition: EvidenceDisposition;
  label: string;
  href?: string;
}>;

export type StatusTone =
  "neutral" | "verified" | "attention" | "blocked" | "unavailable";

export type ActionLink = Readonly<{
  label: string;
  href: string;
  description?: string;
}>;

export type PreviewField = Readonly<{
  label: string;
  value: string;
  tone?: StatusTone;
}>;

export type PreviewPanel = Readonly<{
  label: string;
  title: string;
  fields: readonly PreviewField[];
}>;

type MediaManifestBase = Readonly<{
  id: string;
  label: string;
  uiGeneration: string;
  appearance: "dark" | "light";
  alt: string;
  longDescription: string;
  caption: string;
  approval: "approved";
  evidence: readonly EvidenceReference[];
}>;

export type ProductPreviewMedia = MediaManifestBase &
  Readonly<{
    kind: "product-preview" | "diagram";
    windowTitle: string;
    stateLabel: string;
    panels: readonly PreviewPanel[];
  }>;

export type VerifiedScreenshotMedia = MediaManifestBase &
  Readonly<{
    kind: "verified-screenshot";
    sourcePath: string;
    width: number;
    height: number;
    nativeCommit: string;
    nativeVersion: string;
    capturedAt: string;
    capturedLabel: string;
    priority?: boolean;
  }>;

export type ProductMedia = ProductPreviewMedia | VerifiedScreenshotMedia;

export type SectionHeading = Readonly<{
  id: string;
  eyebrow: string;
  title: string;
  introduction: string;
}>;

export type ExperienceHero = Readonly<{
  eyebrow: string;
  title: string;
  summary: string;
  releaseTruth: string;
  primaryAction: ActionLink;
  secondaryAction?: ActionLink;
  media: ProductMedia;
  evidence: readonly EvidenceReference[];
}>;

export type EvidenceRibbonItem = Readonly<{
  label: string;
  statement: string;
  detail: string;
  tone: StatusTone;
  evidence: readonly EvidenceReference[];
}>;

export type Situation = Readonly<{
  id: string;
  index: string;
  title: string;
  summary: string;
  destinationId: string;
  evidence: readonly EvidenceReference[];
}>;

export type ControlBoundary = Readonly<{
  subject: string;
  productAuthority: string;
  routerAuthority: string;
  silentChangeBoundary: string;
  evidence: readonly EvidenceReference[];
}>;

export type Capability = Readonly<{
  id: string;
  title: string;
  detail: string;
  requirementHref?: string;
  evidence: readonly EvidenceReference[];
}>;

export type CapabilityGroup = Readonly<{
  label: string;
  introduction: string;
  capabilities: readonly Capability[];
}>;

export type Requirement = Readonly<{
  label: string;
  value: string;
  detail: string;
  tone: StatusTone;
  evidence: readonly EvidenceReference[];
}>;

export type Limitation = Readonly<{
  title: string;
  statusLabel: string;
  detail: string;
  impact: string;
  nextAction: ActionLink;
  tone: "attention" | "blocked" | "unavailable";
  evidence: readonly EvidenceReference[];
}>;

export type Question = Readonly<{
  question: string;
  answer: readonly string[];
  evidence: readonly EvidenceReference[];
}>;

export type TrustDestination = Readonly<{
  label: string;
  href: string;
  description: string;
}>;

export type ReleaseCallToAction = Readonly<{
  eyebrow: string;
  title: string;
  summary: string;
  statusLabel: string;
  tone: StatusTone;
  primaryAction: ActionLink;
  secondaryAction?: ActionLink;
  evidence: readonly EvidenceReference[];
}>;

export type ProductExperienceModel = Readonly<{
  route: "/product";
  hero: ExperienceHero;
  shortAnswer: Readonly<{
    heading: SectionHeading;
    paragraphs: readonly string[];
    evidence: readonly EvidenceReference[];
  }>;
  evidenceRibbon: Readonly<{
    heading: SectionHeading;
    items: readonly EvidenceRibbonItem[];
  }>;
  situations: Readonly<{
    heading: SectionHeading;
    items: readonly Situation[];
  }>;
  boundaries: Readonly<{
    heading: SectionHeading;
    items: readonly ControlBoundary[];
  }>;
  capabilityIndex: Readonly<{
    heading: SectionHeading;
    groups: readonly CapabilityGroup[];
  }>;
  requirements: Readonly<{
    heading: SectionHeading;
    items: readonly Requirement[];
  }>;
  limitations: Readonly<{
    heading: SectionHeading;
    items: readonly Limitation[];
  }>;
  questions: Readonly<{
    heading: SectionHeading;
    items: readonly Question[];
  }>;
  trustDestinations: readonly TrustDestination[];
  releaseAction: ReleaseCallToAction;
}>;

export type OperationalStage = Readonly<{
  id: string;
  index: string;
  name: string;
  summary: string;
  packetLabel: string;
  input: string;
  authority: string;
  action: string;
  evidenceEmitted: string;
  blockedState: string;
  nextAction: string;
  evidence: readonly EvidenceReference[];
}>;

export type EvidenceChapter = Readonly<{
  id: string;
  stageId: string;
  eyebrow: string;
  title: string;
  paragraphs: readonly string[];
  topologyLabel: string;
  media: ProductMedia;
  detailSummary: string;
  details: readonly PreviewField[];
  evidence: readonly EvidenceReference[];
}>;

export type StateDistinction = Readonly<{
  index: string;
  label: string;
  definition: string;
  consequence: string;
  evidence: readonly EvidenceReference[];
}>;

export type ReadinessFacet = Readonly<{
  label: string;
  status: string;
  explanation: string;
  tone: StatusTone;
  evidence: readonly EvidenceReference[];
}>;

export type FailureStep = Readonly<{
  index: string;
  observation: string;
  interpretation: string;
  nextAction: string;
  evidence: readonly EvidenceReference[];
}>;

export type WorkflowExperienceModel = Readonly<{
  route: "/workflow";
  hero: ExperienceHero;
  ledger: Readonly<{
    heading: SectionHeading;
    stages: readonly OperationalStage[];
  }>;
  chapters: Readonly<{
    heading: SectionHeading;
    items: readonly EvidenceChapter[];
  }>;
  stateModel: Readonly<{
    heading: SectionHeading;
    items: readonly StateDistinction[];
  }>;
  readiness: Readonly<{
    heading: SectionHeading;
    items: readonly ReadinessFacet[];
  }>;
  failureRoute: Readonly<{
    heading: SectionHeading;
    items: readonly FailureStep[];
  }>;
  requirements: Readonly<{
    heading: SectionHeading;
    items: readonly Requirement[];
  }>;
  trustDestinations: readonly TrustDestination[];
  releaseAction: ReleaseCallToAction;
}>;

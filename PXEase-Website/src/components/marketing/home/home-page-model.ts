export const HOME_RELEASE_STATES = [
  "prelaunch",
  "private_beta",
  "public_trial",
  "available",
  "paused",
  "recalled",
] as const;

export type HomeReleaseState = (typeof HOME_RELEASE_STATES)[number];

export type HomeActionIntent =
  | "trial-list"
  | "request-access"
  | "start-trial"
  | "download"
  | "release-updates"
  | "security-notice";

export interface HomeAction {
  readonly disabled: boolean;
  readonly href?: string;
  readonly intent: HomeActionIntent;
  readonly label: string;
}

export interface HomeReleasePresentation {
  readonly artifactVerified: boolean;
  readonly claimIds: readonly string[];
  readonly detail: string;
  readonly label: string;
  readonly primaryAction: HomeAction;
  readonly state: HomeReleaseState;
}

export interface HomeProductMedia {
  readonly alt: string;
  readonly capturedAt?: string;
  readonly claimIds: readonly string[];
  readonly facts: readonly {
    readonly label: string;
    readonly state: "neutral" | "blocked" | "degraded" | "proved";
    readonly value: string;
  }[];
  readonly id: string;
  readonly kind: "product-preview" | "verified-screenshot" | "unavailable";
  readonly label: string;
  readonly longDescription: string;
  readonly nativeCommit?: string;
  readonly nativeVersion?: string;
  readonly sourcePath?: string;
  readonly status: "approved" | "unavailable";
  readonly summary: string;
  readonly title: string;
}

export interface HomeProductTruth {
  readonly claimIds: readonly string[];
  readonly detail: string;
  readonly evidenceLabel: string;
  readonly title: string;
}

export interface HomeWorkflowStage {
  readonly action: string;
  readonly authority: string;
  readonly blocked: string;
  readonly claimIds: readonly string[];
  readonly degraded: string;
  readonly evidence: string;
  readonly id: string;
  readonly input: string;
  readonly label: string;
  readonly nextAction: string;
}

export interface HomeUseCase {
  readonly claimIds: readonly string[];
  readonly fit: string;
  readonly id: string;
  readonly job: string;
  readonly proofNeeded: string;
}

export interface HomePricingOffer {
  readonly bestFor: string;
  readonly cadence: string;
  readonly claimIds: readonly string[];
  readonly id: string;
  readonly name: string;
  readonly price: string;
  readonly statusLabel: string;
  readonly summary: string;
}

export interface HomeProofItem {
  readonly claimIds: readonly string[];
  readonly detail: string;
  readonly id: string;
  readonly label: string;
  readonly stateLabel: string;
}

export interface HomeBootSignalStage<
  Id extends "discover" | "prepare" | "publish" | "observe",
> {
  readonly description: string;
  readonly evidence: string;
  readonly evidenceLabel: string;
  readonly id: Id;
  readonly label: string;
}

export type HomeBootSignalStages = readonly [
  HomeBootSignalStage<"discover">,
  HomeBootSignalStage<"prepare">,
  HomeBootSignalStage<"publish">,
  HomeBootSignalStage<"observe">,
];

export interface HomePageModel {
  readonly bootSignal: {
    readonly claimIds: readonly string[];
    readonly eyebrow: string;
    readonly stages: HomeBootSignalStages;
    readonly summary: string;
    readonly title: string;
  };
  readonly disclosedClaimIds: readonly string[];
  readonly finalCta: {
    readonly claimIds: readonly string[];
    readonly heading: string;
    readonly summary: string;
  };
  readonly hero: {
    readonly claimIds: readonly string[];
    readonly eyebrow: string;
    readonly heading: string;
    readonly secondaryAction: {
      readonly href: string;
      readonly label: string;
    };
    readonly summary: string;
  };
  readonly preview: HomeProductMedia;
  readonly pricing: {
    readonly claimIds: readonly string[];
    readonly eyebrow: string;
    readonly heading: string;
    readonly offers: readonly HomePricingOffer[];
    readonly pricingHref: string;
    readonly pricingLabel: string;
    readonly summary?: string;
  };
  readonly productTruths: {
    readonly claimIds: readonly string[];
    readonly eyebrow: string;
    readonly heading: string;
    readonly items: readonly HomeProductTruth[];
    readonly summary?: string;
  };
  readonly proof: {
    readonly claimIds: readonly string[];
    readonly eyebrow: string;
    readonly heading: string;
    readonly items: readonly HomeProofItem[];
    readonly securityHref: string;
    readonly securityLabel: string;
    readonly summary: string;
  };
  readonly release: HomeReleasePresentation;
  readonly useCases: {
    readonly claimIds: readonly string[];
    readonly eyebrow: string;
    readonly heading: string;
    readonly items: readonly HomeUseCase[];
    readonly summary: string;
  };
  readonly verifiedClaimIds: readonly string[];
  readonly workflow: {
    readonly claimIds: readonly string[];
    readonly eyebrow: string;
    readonly heading: string;
    readonly stages: readonly HomeWorkflowStage[];
    readonly summary: string;
    readonly workflowHref: string;
    readonly workflowLabel: string;
  };
}

const expectedIntentByReleaseState: Record<HomeReleaseState, HomeActionIntent> =
  {
    available: "download",
    paused: "release-updates",
    prelaunch: "trial-list",
    private_beta: "request-access",
    public_trial: "start-trial",
    recalled: "security-notice",
  };

function collectCapabilityClaimIds(model: HomePageModel): string[] {
  return [
    ...model.bootSignal.claimIds,
    ...model.preview.claimIds,
    ...model.productTruths.claimIds,
    ...model.productTruths.items.flatMap((item) => item.claimIds),
    ...model.workflow.claimIds,
    ...model.workflow.stages.flatMap((stage) => stage.claimIds),
    ...model.useCases.claimIds,
    ...model.useCases.items.flatMap((item) => item.claimIds),
    ...model.pricing.claimIds,
    ...model.pricing.offers.flatMap((offer) => offer.claimIds),
  ];
}

function collectPublishedClaimIds(model: HomePageModel): string[] {
  return [
    ...collectCapabilityClaimIds(model),
    ...model.hero.claimIds,
    ...model.release.claimIds,
    ...model.proof.claimIds,
    ...model.proof.items.flatMap((item) => item.claimIds),
    ...model.finalCta.claimIds,
  ];
}

function duplicateIds(ids: readonly string[]): string[] {
  const seen = new Set<string>();
  const duplicates = new Set<string>();

  for (const id of ids) {
    if (seen.has(id)) {
      duplicates.add(id);
    }
    seen.add(id);
  }

  return [...duplicates];
}

function isLocalRoute(href: string): boolean {
  return (
    href.length > 1 &&
    href.startsWith("/") &&
    !href.startsWith("//") &&
    !/\s/.test(href)
  );
}

export function getHomePageModelIssues(model: HomePageModel): string[] {
  const issues: string[] = [];
  const verifiedClaimIds = new Set(model.verifiedClaimIds);
  const publishableClaimIds = new Set([
    ...model.verifiedClaimIds,
    ...model.disclosedClaimIds,
  ]);
  const capabilityClaimIds = collectCapabilityClaimIds(model);
  const publishedClaimIds = collectPublishedClaimIds(model);
  const expectedIntent = expectedIntentByReleaseState[model.release.state];
  const primaryAction = model.release.primaryAction;

  if (primaryAction.intent !== expectedIntent) {
    issues.push(
      `Release state ${model.release.state} requires the ${expectedIntent} action.`,
    );
  }

  if (primaryAction.disabled && primaryAction.href !== undefined) {
    issues.push(
      "A disabled primary release action must not carry a destination.",
    );
  }

  if (!primaryAction.disabled) {
    if (!primaryAction.href || !isLocalRoute(primaryAction.href)) {
      issues.push(
        "Primary release action must reference a non-empty local route.",
      );
    }
  }

  for (const [label, href] of [
    ["Hero secondary action", model.hero.secondaryAction.href],
    ["Workflow action", model.workflow.workflowHref],
    ["Pricing action", model.pricing.pricingHref],
    ["Security action", model.proof.securityHref],
  ] as const) {
    if (!isLocalRoute(href)) {
      issues.push(`${label} must reference a non-empty local route.`);
    }
  }

  if (
    model.release.state !== "available" &&
    primaryAction.intent === "download"
  ) {
    issues.push(
      "A download action cannot render before a verified release is available.",
    );
  }

  if (model.release.state === "available") {
    if (!model.release.artifactVerified) {
      issues.push("An available release requires verified artifact evidence.");
    }
    if (primaryAction.disabled) {
      issues.push("An available release requires an enabled download action.");
    }
  }

  if (
    model.preview.kind === "product-preview" &&
    model.preview.label !== "Product preview"
  ) {
    issues.push(
      "Conceptual media must carry the exact visible label “Product preview”.",
    );
  }

  if (
    model.preview.kind === "verified-screenshot" &&
    (!model.preview.sourcePath ||
      !model.preview.nativeCommit ||
      !model.preview.nativeVersion ||
      !model.preview.capturedAt)
  ) {
    issues.push(
      "Verified screenshots require a source, native commit, version, and capture date.",
    );
  }

  if (
    (model.preview.status === "approved" &&
      model.preview.kind === "unavailable") ||
    (model.preview.status === "unavailable" &&
      model.preview.kind !== "unavailable")
  ) {
    issues.push("Home media status and presentation kind must agree.");
  }

  if (
    model.preview.status === "unavailable" &&
    model.preview.claimIds.length > 0
  ) {
    issues.push("Unavailable media cannot publish media claim references.");
  }

  for (const claimId of capabilityClaimIds) {
    if (!verifiedClaimIds.has(claimId)) {
      issues.push(
        `Capability claim ${claimId} is not verified for the home route.`,
      );
    }
  }

  for (const claimId of publishedClaimIds) {
    if (!publishableClaimIds.has(claimId)) {
      issues.push(
        `Claim ${claimId} is not approved for disclosure on the home route.`,
      );
    }
  }

  const repeatedVerifiedClaims = duplicateIds(model.verifiedClaimIds);
  if (repeatedVerifiedClaims.length > 0) {
    issues.push(
      `Verified claim IDs must be unique: ${repeatedVerifiedClaims.join(", ")}.`,
    );
  }

  const repeatedDisclosures = duplicateIds(model.disclosedClaimIds);
  if (repeatedDisclosures.length > 0) {
    issues.push(
      `Disclosed claim IDs must be unique: ${repeatedDisclosures.join(", ")}.`,
    );
  }

  const expectedBootSignalOrder = "discover,prepare,publish,observe";
  const actualBootSignalOrder = model.bootSignal.stages
    .map((stage) => stage.id)
    .join(",");
  if (actualBootSignalOrder !== expectedBootSignalOrder) {
    issues.push(
      "Boot Signal stages must preserve Discover, Prepare, Publish, Observe order.",
    );
  }

  for (const [collectionName, ids] of [
    ["workflow stages", model.workflow.stages.map((stage) => stage.id)],
    ["use cases", model.useCases.items.map((item) => item.id)],
    ["pricing offers", model.pricing.offers.map((offer) => offer.id)],
    ["proof items", model.proof.items.map((item) => item.id)],
  ] as const) {
    const duplicates = duplicateIds(ids);
    if (duplicates.length > 0) {
      issues.push(
        `${collectionName} require unique IDs: ${duplicates.join(", ")}.`,
      );
    }
  }

  return [...new Set(issues)];
}

export function assertSafeHomePageModel(
  model: HomePageModel,
): asserts model is HomePageModel {
  const issues = getHomePageModelIssues(model);

  if (issues.length > 0) {
    throw new Error(`Unsafe home-page content:\n- ${issues.join("\n- ")}`);
  }
}

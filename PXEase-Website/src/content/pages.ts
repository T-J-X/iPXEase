import {
  claimRecords,
  selectClaimDisclosure,
  selectVerifiedClaim,
  type PublicProductClaim,
} from "./claims";
import { getMediaPresentationForRoute, type MediaPresentation } from "./media";
import {
  productCapabilityIndex,
  productClaimReferences,
  productControlBoundaries,
  productEvidenceRibbon,
  productFaq,
  productFeatureTruth,
  productLimitationsAndRecovery,
  productRequirements,
  productShortAnswer,
  productSituations,
  productStatement,
} from "./product";
import { getCurrentReleasePresentation } from "./releases";
import { getRoute, type RouteRecord } from "./routes";
import { getRouteMetadata, structuredDataPolicy, type RouteMetadataSource } from "./seo";
import { workflowClaimReferences, workflowIntroduction, workflowLedger } from "./workflow";

export type PageStructuredDataSource = {
  enabled: false;
  items: readonly [];
  reason: string;
};

export type AssembledRouteDocument<TContent> = {
  route: RouteRecord;
  metadata: RouteMetadataSource;
  structuredData: PageStructuredDataSource;
  claims: PublicProductClaim[];
  media: MediaPresentation[];
  release: ReturnType<typeof getCurrentReleasePresentation>;
  content: TContent;
};

function unique(values: readonly string[]): string[] {
  return [...new Set(values)];
}

function resolvePageClaims(
  claimIds: readonly string[],
  routeId: "product" | "workflow",
  at: Date,
): PublicProductClaim[] {
  const claimById = new Map(claimRecords.map((claim) => [claim.id, claim]));
  return unique(claimIds).map((claimId) => {
    const claim = claimById.get(claimId);
    if (!claim) throw new Error(`Unknown page claim ${claimId}`);
    return claim.status === "verified"
      ? selectVerifiedClaim(claimId, routeId, at)
      : selectClaimDisclosure(claimId, routeId, at);
  });
}

function disabledProductStructuredData(): PageStructuredDataSource {
  return {
    enabled: false,
    items: [],
    reason: structuredDataPolicy.reason,
  };
}

function assembleProductPage(at: Date): AssembledRouteDocument<{
  statement: typeof productStatement;
  shortAnswer: typeof productShortAnswer;
  evidenceRibbon: typeof productEvidenceRibbon;
  situations: typeof productSituations;
  featureTruth: typeof productFeatureTruth;
  controlBoundaries: typeof productControlBoundaries;
  capabilityIndex: typeof productCapabilityIndex;
  requirements: typeof productRequirements;
  limitationsAndRecovery: typeof productLimitationsAndRecovery;
  faq: typeof productFaq;
}> {
  const release = getCurrentReleasePresentation();

  return {
    route: getRoute("product"),
    metadata: getRouteMetadata("product"),
    structuredData: disabledProductStructuredData(),
    claims: resolvePageClaims([...productClaimReferences, ...release.claimIds], "product", at),
    media: [getMediaPresentationForRoute("/product", "product-primary", at)],
    release,
    content: {
      statement: productStatement,
      shortAnswer: productShortAnswer,
      evidenceRibbon: productEvidenceRibbon,
      situations: productSituations,
      featureTruth: productFeatureTruth,
      controlBoundaries: productControlBoundaries,
      capabilityIndex: productCapabilityIndex,
      requirements: productRequirements,
      limitationsAndRecovery: productLimitationsAndRecovery,
      faq: productFaq,
    },
  };
}

function assembleWorkflowPage(at: Date): AssembledRouteDocument<{
  introduction: typeof workflowIntroduction;
  ledger: typeof workflowLedger;
}> {
  const release = getCurrentReleasePresentation();

  return {
    route: getRoute("workflow"),
    metadata: getRouteMetadata("workflow"),
    structuredData: disabledProductStructuredData(),
    claims: resolvePageClaims([...workflowClaimReferences, ...release.claimIds], "workflow", at),
    media: [
      getMediaPresentationForRoute("/workflow", "workflow-discover", at),
      getMediaPresentationForRoute("/workflow", "workflow-prepare", at),
      getMediaPresentationForRoute("/workflow", "workflow-publish", at),
      getMediaPresentationForRoute("/workflow", "workflow-observe", at),
      getMediaPresentationForRoute("/workflow", "workflow-diagnose-recover", at),
    ],
    release,
    content: {
      introduction: workflowIntroduction,
      ledger: workflowLedger,
    },
  };
}

const buildTime = new Date();

export const productPage = assembleProductPage(buildTime);
export const workflowPage = assembleWorkflowPage(buildTime);

import { getVerifiedClaimsForRoute, selectClaimDisclosuresForRoute } from "@/content/claims";
import { homePageContent, homeProofSequence } from "@/content/home";
import { getMediaPresentationForRoute } from "@/content/media";
import { getPricingOffers } from "@/content/pricing";
import { productShortAnswer, productSituations } from "@/content/product";
import { getCurrentReleasePresentation } from "@/content/releases";
import { getRoute, resolveRoutePath, type RouteId } from "@/content/routes";
import { workflowIntroduction, workflowLedger } from "@/content/workflow";

import type {
  HomeAction,
  HomeActionIntent,
  HomeBootSignalStage,
  HomeBootSignalStages,
  HomePageModel,
  HomePricingOffer,
  HomeProductMedia,
  HomeReleasePresentation,
  HomeReleaseState,
} from "./home-page-model";
import { assertSafeHomePageModel } from "./home-page-model";

interface ClaimSource {
  readonly detail: string;
  readonly id: string;
  readonly short: string;
  readonly status: "verified" | "planned" | "unavailable";
}

const claimStateLabels: Record<ClaimSource["status"], string> = {
  planned: "Planned",
  unavailable: "Unavailable",
  verified: "Verified",
};

interface ClaimBoundCopySource {
  readonly claimIds: readonly string[];
  readonly text: string;
}

interface HomeCopySource {
  readonly closing: {
    readonly body: string;
    readonly claimIds: readonly string[];
    readonly heading: string;
  };
  readonly hero: {
    readonly claimIds: readonly string[];
    readonly eyebrow: string;
    readonly headline: string;
    readonly mediaId: string;
    readonly releaseNotice: string;
    readonly summary: string;
  };
  readonly pointOfView: {
    readonly copy: readonly ClaimBoundCopySource[];
    readonly heading: string;
  };
  readonly secondaryCta: {
    readonly label: string;
    readonly routeId: RouteId;
  };
}

interface ApprovedMediaSource {
  readonly media: {
    readonly alt: string;
    readonly caption: string;
    readonly claimIds: readonly string[];
    readonly diagram: {
      readonly nodeLabels: readonly string[];
    } | null;
    readonly id: string;
    readonly kind: "product-preview" | "verified-screenshot";
    readonly nativeVersion: string | null;
    readonly sourcePath: string | null;
    readonly title: string;
  };
  readonly status: "approved";
}

interface UnavailableMediaSource {
  readonly content: {
    readonly body: string;
    readonly label: string;
  };
  readonly media: null;
  readonly status: "unavailable";
}

type MediaSource = ApprovedMediaSource | UnavailableMediaSource;

interface PricingOfferSource {
  readonly bestFor: string;
  readonly cadenceLabel: string;
  readonly checkoutEnabled: false;
  readonly claimIds: readonly string[];
  readonly displayPrice: string;
  readonly id: string;
  readonly name: string;
  readonly summary: string;
}

interface ProductShortAnswerSource {
  readonly copy: readonly ClaimBoundCopySource[];
  readonly eyebrow: string;
  readonly title: string;
}

interface ProductSituationSource {
  readonly claimIds: readonly string[];
  readonly id: string;
  readonly productResponse: string;
  readonly situation: string;
  readonly title: string;
}

interface ReleaseSource {
  readonly approvedRelease: object | null;
  readonly claimIds: readonly string[];
  readonly cta: {
    readonly action: HomeActionIntent;
    readonly label: string;
    readonly routeId: RouteId;
  };
  readonly ctaEnabled: boolean;
  readonly downloadAvailable: boolean;
  readonly headline: string;
  readonly state: HomeReleaseState;
  readonly statusLabel: string;
  readonly summary: string;
}

interface RouteLinkSource {
  readonly href: string;
  readonly label: string;
}

interface WorkflowIntroductionSource {
  readonly claimIds: readonly string[];
  readonly eyebrow: string;
  readonly headline: string;
  readonly summary: string;
}

interface WorkflowStageSource {
  readonly action: string;
  readonly authority: string;
  readonly blockedState: string;
  readonly claimIds: readonly string[];
  readonly degradedState: string;
  readonly evidence: string;
  readonly id: "discover" | "prepare" | "publish" | "observe" | "diagnose-recover";
  readonly input: string;
  readonly nextAction: string;
  readonly purpose: string;
  readonly title: string;
}

interface HomePageSources {
  readonly claims: {
    readonly disclosed: readonly ClaimSource[];
    readonly verified: readonly ClaimSource[];
  };
  readonly copy: HomeCopySource;
  readonly media: MediaSource;
  readonly offers: readonly PricingOfferSource[];
  readonly product: {
    readonly shortAnswer: ProductShortAnswerSource;
    readonly situations: readonly ProductSituationSource[];
  };
  readonly proofSequence: readonly ClaimBoundCopySource[];
  readonly release: ReleaseSource;
  readonly routes: {
    readonly pricing: RouteLinkSource;
    readonly releaseAction: RouteLinkSource;
    readonly secondary: RouteLinkSource;
    readonly security: RouteLinkSource;
    readonly workflow: RouteLinkSource;
  };
  readonly workflow: {
    readonly introduction: WorkflowIntroductionSource;
    readonly stages: readonly WorkflowStageSource[];
  };
}

function unique(ids: readonly string[]): string[] {
  return [...new Set(ids)];
}

function requireClaim(claimsById: ReadonlyMap<string, ClaimSource>, claimId: string): ClaimSource {
  const claim = claimsById.get(claimId);
  if (!claim) {
    throw new Error(`Home composition references unpublished claim ${claimId}.`);
  }
  return claim;
}

function composeConceptualPath(
  nodeLabels: readonly (string | undefined)[],
  workflowStages: readonly WorkflowStageSource[],
): HomeProductMedia["conceptualPath"] {
  if (workflowStages.length !== nodeLabels.length) return undefined;

  const path: { label: string; value: string }[] = [];
  for (const [index, stage] of workflowStages.entries()) {
    const value = nodeLabels[index];
    if (!value) return undefined;
    path.push({ label: stage.title, value });
  }
  return path;
}

function composeMedia(
  source: MediaSource,
  claimsById: ReadonlyMap<string, ClaimSource>,
  workflowStages: readonly WorkflowStageSource[],
): HomeProductMedia {
  if (source.status === "unavailable") {
    return {
      alt: source.content.body,
      claimIds: [],
      facts: [],
      id: "home-media-unavailable",
      kind: "unavailable",
      label: source.content.label,
      longDescription: source.content.body,
      status: "unavailable",
      summary: source.content.body,
      title: source.content.label,
    };
  }

  const { media } = source;
  const conceptualNodes = media.diagram
    ? [
        media.diagram.nodeLabels.at(0),
        media.diagram.nodeLabels.at(2),
        media.diagram.nodeLabels.at(4),
        media.diagram.nodeLabels.at(-2),
        media.diagram.nodeLabels.at(-1),
      ]
    : [];
  const conceptualPath =
    media.kind === "product-preview"
      ? composeConceptualPath(conceptualNodes, workflowStages)
      : undefined;
  const optionalProvenance = {
    ...(conceptualPath ? { conceptualPath } : {}),
    ...(media.nativeVersion ? { nativeVersion: media.nativeVersion } : {}),
    ...(media.sourcePath ? { sourcePath: media.sourcePath } : {}),
  };

  return {
    ...optionalProvenance,
    alt: media.alt,
    claimIds: media.claimIds,
    facts: media.claimIds.map((claimId) => {
      const claim = requireClaim(claimsById, claimId);
      return {
        label: claim.short,
        state: "neutral" as const,
        value: claim.detail,
      };
    }),
    id: media.id,
    kind: media.kind,
    label: media.kind === "product-preview" ? "Product preview" : "Verified screenshot",
    longDescription: media.caption,
    status: "approved",
    summary: media.alt,
    title: media.title,
  };
}

function bootSignalStage<Id extends "discover" | "prepare" | "publish" | "observe">(
  id: Id,
  stagesById: ReadonlyMap<WorkflowStageSource["id"], WorkflowStageSource>,
): HomeBootSignalStage<Id> {
  const stage = stagesById.get(id);
  if (!stage) {
    throw new Error(`Boot Signal requires the ${id} workflow stage.`);
  }
  return {
    description: stage.purpose,
    evidence: stage.evidence,
    evidenceLabel: "Evidence",
    id,
    label: stage.title,
  };
}

function composeBootSignalStages(stages: readonly WorkflowStageSource[]): HomeBootSignalStages {
  const stagesById = new Map(stages.map((stage) => [stage.id, stage]));
  return [
    bootSignalStage("discover", stagesById),
    bootSignalStage("prepare", stagesById),
    bootSignalStage("publish", stagesById),
    bootSignalStage("observe", stagesById),
  ];
}

function composePricingOffer(plan: PricingOfferSource): HomePricingOffer {
  return {
    bestFor: plan.bestFor,
    cadence: plan.cadenceLabel,
    claimIds: plan.claimIds,
    id: plan.id,
    name: plan.name,
    price: plan.displayPrice,
    statusLabel: "Checkout unavailable",
    summary: plan.summary,
  };
}

function composePrimaryAction(release: ReleaseSource, releaseAction: RouteLinkSource): HomeAction {
  if (!release.ctaEnabled) {
    return {
      disabled: true,
      intent: release.cta.action,
      label: release.cta.label,
    };
  }
  return {
    disabled: false,
    href: releaseAction.href,
    intent: release.cta.action,
    label: release.cta.label,
  };
}

export function composeHomePageModel({
  claims,
  copy,
  media,
  offers,
  product,
  proofSequence,
  release,
  routes,
  workflow,
}: HomePageSources): HomePageModel {
  const claimsById = new Map(
    [...claims.verified, ...claims.disclosed].map((claim) => [claim.id, claim]),
  );
  if (media.status === "approved" && media.media.id !== copy.hero.mediaId) {
    throw new Error(
      `Home copy requests media ${copy.hero.mediaId}, but the placement resolved ${media.media.id}.`,
    );
  }
  const preview = composeMedia(media, claimsById, workflow.stages);
  if (offers.length === 0) {
    throw new Error("The Home pricing summary requires at least one reviewed offer.");
  }

  const bootStages = composeBootSignalStages(workflow.stages);
  const releasePresentation: HomeReleasePresentation = {
    artifactVerified: release.downloadAvailable && release.approvedRelease !== null,
    claimIds: release.claimIds,
    detail: copy.hero.releaseNotice,
    label: release.statusLabel,
    primaryAction: composePrimaryAction(release, routes.releaseAction),
    state: release.state,
  };

  const model: HomePageModel = {
    bootSignal: {
      claimIds: unique([
        ...workflow.introduction.claimIds,
        ...workflow.stages
          .filter((stage) => stage.id !== "diagnose-recover")
          .flatMap((stage) => stage.claimIds),
      ]),
      eyebrow: workflow.introduction.eyebrow,
      stages: bootStages,
      summary: workflow.introduction.summary,
      title: workflow.introduction.headline,
    },
    disclosedClaimIds: claims.disclosed.map((claim) => claim.id),
    finalCta: {
      claimIds: copy.closing.claimIds,
      heading: copy.closing.heading,
      summary: copy.closing.body,
    },
    hero: {
      claimIds: copy.hero.claimIds,
      eyebrow: copy.hero.eyebrow,
      heading: copy.hero.headline,
      secondaryAction: {
        href: routes.secondary.href,
        label: copy.secondaryCta.label,
      },
      summary: copy.hero.summary,
    },
    preview,
    pricing: {
      claimIds: unique(offers.flatMap((offer) => offer.claimIds)),
      eyebrow: "Pricing summary",
      heading: offers.map((offer) => offer.name).join(" · "),
      offers: offers.map(composePricingOffer),
      pricingHref: routes.pricing.href,
      pricingLabel: routes.pricing.label,
    },
    productTruths: {
      claimIds: unique(copy.pointOfView.copy.flatMap((item) => item.claimIds)),
      eyebrow: copy.hero.eyebrow,
      heading: copy.pointOfView.heading,
      items: proofSequence.map((item) => ({
        claimIds: item.claimIds,
        detail: item.text,
        evidenceLabel: "Current reviewed evidence",
        title: requireClaim(claimsById, item.claimIds[0] ?? "").short,
      })),
    },
    proof: {
      claimIds: release.claimIds,
      eyebrow: release.statusLabel,
      heading: release.headline,
      items: [
        ...release.claimIds.map((claimId) => {
          const claim = requireClaim(claimsById, claimId);
          return {
            claimIds: [claim.id],
            detail: claim.detail,
            id: claim.id,
            label: claim.short,
            stateLabel: claimStateLabels[claim.status],
          };
        }),
        {
          claimIds: preview.claimIds,
          detail: preview.longDescription,
          id: "current-product-media",
          label: preview.label,
          stateLabel: preview.status === "approved" ? "Reviewed" : "Unavailable",
        },
      ],
      securityHref: routes.security.href,
      securityLabel: routes.security.label,
      summary: release.summary,
    },
    release: releasePresentation,
    useCases: {
      claimIds: unique(product.shortAnswer.copy.flatMap((item) => item.claimIds)),
      eyebrow: product.shortAnswer.eyebrow,
      heading: product.shortAnswer.title,
      items: product.situations.map((item) => ({
        claimIds: item.claimIds,
        fit: item.title,
        id: item.id,
        job: item.situation,
        proofNeeded: item.productResponse,
      })),
      summary: product.shortAnswer.copy.map((item) => item.text).join(" "),
    },
    verifiedClaimIds: claims.verified.map((claim) => claim.id),
    workflow: {
      claimIds: workflow.introduction.claimIds,
      eyebrow: workflow.introduction.eyebrow,
      heading: workflow.introduction.headline,
      stages: workflow.stages.map((stage) => ({
        action: stage.action,
        authority: stage.authority,
        blocked: stage.blockedState,
        claimIds: stage.claimIds,
        degraded: stage.degradedState,
        evidence: stage.evidence,
        id: stage.id,
        input: stage.input,
        label: stage.title,
        nextAction: stage.nextAction,
      })),
      summary: workflow.introduction.summary,
      workflowHref: routes.workflow.href,
      workflowLabel: routes.workflow.label,
    },
  };

  assertSafeHomePageModel(model);
  return model;
}

function routeLink(routeId: RouteId): RouteLinkSource {
  const route = getRoute(routeId);
  return {
    href: resolveRoutePath(route.id),
    label: route.label,
  };
}

export function getHomePageModel(): HomePageModel {
  // integration-seam: W03 owns every source below. W08 maps those canonical
  // records into a route-local presentation model without duplicating them.
  const release = getCurrentReleasePresentation();
  return composeHomePageModel({
    claims: {
      disclosed: selectClaimDisclosuresForRoute("home"),
      verified: getVerifiedClaimsForRoute("/"),
    },
    copy: homePageContent,
    media: getMediaPresentationForRoute("/", "home-primary"),
    offers: getPricingOffers("home-summary"),
    product: {
      shortAnswer: productShortAnswer,
      situations: productSituations,
    },
    proofSequence: homeProofSequence,
    release,
    routes: {
      pricing: routeLink("pricing"),
      releaseAction: routeLink(release.cta.routeId),
      secondary: routeLink(homePageContent.secondaryCta.routeId),
      security: routeLink("security"),
      workflow: routeLink("workflow"),
    },
    workflow: {
      introduction: workflowIntroduction,
      stages: workflowLedger,
    },
  });
}

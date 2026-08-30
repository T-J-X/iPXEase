import {
  productPage as sourceProductPage,
  workflowPage as sourceWorkflowPage,
} from "@/content/pages";
import { getRoute, resolveRoutePath } from "@/content/routes";

// W03 owns every public word, claim, route, release state, and media record.
// This adapter owns only the W09 presentation shape. Missing producer records
// fail closed instead of being replaced with local copy or optimistic defaults.

type SourceClaim = (typeof sourceProductPage)["claims"][number];
type SourceClaimStatus = SourceClaim["status"];
type SourceMediaPresentation = (typeof sourceProductPage)["media"][number];
type SourceBoundary = (typeof sourceProductPage)["content"]["controlBoundaries"][number];

export type StatusTone = "neutral" | "verified" | "attention" | "blocked" | "unavailable";

export type EvidenceReference = Readonly<{
  key: string;
  disposition: SourceClaimStatus;
  label: string;
  reviewedAt: string;
  href?: string;
}>;

function requireClaim(claims: readonly SourceClaim[], claimId: string): SourceClaim {
  const claim = claims.find((candidate) => candidate.id === claimId);
  if (!claim) {
    throw new Error(`W09 cannot present unresolved W03 claim ${claimId}`);
  }
  return claim;
}

function claimsFor(claims: readonly SourceClaim[], claimIds: readonly string[]): SourceClaim[] {
  return [...new Set(claimIds)].map((claimId) => requireClaim(claims, claimId));
}

function referencesFor(
  claims: readonly SourceClaim[],
  claimIds: readonly string[],
): EvidenceReference[] {
  const references = claimsFor(claims, claimIds).flatMap((claim) =>
    claim.evidenceIds.map((evidenceId, index) => {
      const source = claim.evidencePaths[index];
      if (!source) {
        throw new Error(`W09 cannot present ${claim.id} without source ${evidenceId}`);
      }

      const reference: EvidenceReference = {
        key: `${claim.short}:${claim.reviewedAt}:${index}`,
        disposition: claim.status,
        label: claim.short,
        reviewedAt: claim.reviewedAt,
      };

      return source.startsWith("https://") ? { ...reference, href: source } : reference;
    }),
  );

  return references.filter(
    (reference, index) =>
      references.findIndex(
        (candidate) =>
          candidate.label === reference.label &&
          candidate.reviewedAt === reference.reviewedAt &&
          candidate.href === reference.href,
      ) === index,
  );
}

function statusFor(claims: readonly SourceClaim[]): SourceClaimStatus {
  if (claims.some((claim) => claim.status === "unavailable")) {
    return "unavailable";
  }
  if (claims.some((claim) => claim.status === "planned")) {
    return "planned";
  }
  return "verified";
}

const toneByStatus = {
  verified: "verified",
  planned: "attention",
  unavailable: "unavailable",
} as const satisfies Record<SourceClaimStatus, StatusTone>;

function toneFor(status: SourceClaimStatus): StatusTone {
  return toneByStatus[status];
}

function actionForRoute(
  label: string,
  routeId: Parameters<typeof getRoute>[0],
  description: string,
  enabled = true,
) {
  return {
    label,
    href: resolveRoutePath(routeId),
    description,
    enabled,
  };
}

function requireMediaPresentation(
  media: readonly SourceMediaPresentation[],
  index: number,
  placement: string,
): SourceMediaPresentation {
  const presentation = media[index];
  if (!presentation) {
    throw new Error(`W09 cannot present missing W03 media ${placement}`);
  }
  return presentation;
}

function requireBoundary(
  boundaries: readonly SourceBoundary[],
  owner: SourceBoundary["owner"],
): SourceBoundary {
  const boundary = boundaries.find((candidate) => candidate.owner === owner);
  if (!boundary) {
    throw new Error(`W09 cannot present missing W03 ${owner} boundary`);
  }
  return boundary;
}

function adaptBoundary(boundary: SourceBoundary, claims: readonly SourceClaim[]) {
  return {
    label: boundary.label,
    facts: boundary.facts.map((fact) => ({
      text: fact.text,
      evidence: referencesFor(claims, fact.claimIds),
    })),
  };
}

function adaptClaimRecord(claims: readonly SourceClaim[], claimId: string) {
  const claim = requireClaim(claims, claimId);
  return {
    key: `${claim.short}:${claim.reviewedAt}`,
    title: claim.short,
    detail: claim.detail,
    status: claim.status,
    tone: toneFor(claim.status),
    evidence: referencesFor(claims, [claim.id]),
  };
}

function adaptMedia(
  presentation: SourceMediaPresentation,
  fallbackId: string,
  claims: readonly SourceClaim[],
) {
  if (presentation.status === "unavailable") {
    return {
      status: "unavailable" as const,
      id: fallbackId,
      kind: "unavailable" as const,
      approval: "unavailable" as const,
      title: presentation.content.label,
      alt: presentation.content.body,
      caption: presentation.content.body,
      uiGeneration: null,
      sourcePath: null,
      nativeVersion: null,
      reviewedAt: null,
      expiresAt: null,
      chapterId: null,
      evidence: [] as EvidenceReference[],
    };
  }

  const { media } = presentation;
  return {
    status: "approved" as const,
    id: media.id,
    kind: media.kind,
    approval: media.approvalScope,
    title: media.title,
    alt: media.alt,
    caption: media.caption,
    uiGeneration: media.uiGeneration,
    sourcePath: media.sourcePath,
    nativeVersion: media.nativeVersion,
    reviewedAt: media.reviewedAt,
    expiresAt: media.expiresAt,
    chapterId: media.chapterId,
    evidence: referencesFor(claims, media.claimIds),
  };
}

function adaptRelease(page: typeof sourceProductPage | typeof sourceWorkflowPage) {
  const releaseClaims = claimsFor(page.claims, page.release.claimIds);
  return {
    eyebrow: page.route.label,
    title: page.release.headline,
    summary: page.release.summary,
    statusLabel: page.release.statusLabel,
    tone: toneFor(statusFor(releaseClaims)),
    primaryAction: actionForRoute(
      page.release.cta.label,
      page.release.cta.routeId,
      page.release.cta.description,
      page.release.ctaEnabled,
    ),
    evidence: referencesFor(page.claims, page.release.claimIds),
  };
}

function adaptProductPage(page: typeof sourceProductPage) {
  const { content } = page;
  const heroMedia = adaptMedia(
    requireMediaPresentation(page.media, 0, content.statement.mediaId),
    content.statement.mediaId,
    page.claims,
  );

  if (heroMedia.status === "approved" && heroMedia.id !== content.statement.mediaId) {
    throw new Error(
      `W09 product media ${heroMedia.id} does not match ${content.statement.mediaId}`,
    );
  }

  const releaseAction = adaptRelease(page);

  return {
    metadata: page.metadata,
    structuredData: page.structuredData.items,
    content: {
      route: page.route.path,
      routeLabel: page.route.label,
      routePurpose: page.route.purpose,
      hero: {
        id: "product-hero-title",
        eyebrow: content.statement.eyebrow,
        title: content.statement.headline,
        summary: content.statement.summary,
        releaseTruth: content.statement.releaseTruth,
        primaryAction: releaseAction.primaryAction,
        media: heroMedia,
        evidence: referencesFor(page.claims, content.statement.claimIds),
      },
      features: {
        items: content.featureTruth.map((item) => {
          const claims = claimsFor(page.claims, item.claimIds);
          const status = statusFor(claims);
          return {
            id: item.id,
            label: item.label,
            body: item.body,
            boundary: item.boundary,
            status,
            tone: toneFor(status),
            evidence: referencesFor(page.claims, item.claimIds),
          };
        }),
      },
      shortAnswer: {
        id: "product-short-answer",
        eyebrow: content.shortAnswer.eyebrow,
        title: content.shortAnswer.title,
        items: content.shortAnswer.copy.map((item) => ({
          text: item.text,
          evidence: referencesFor(page.claims, item.claimIds),
        })),
      },
      evidenceRibbon: content.evidenceRibbon.map((item) => {
        const claims = claimsFor(page.claims, item.claimIds);
        const status = statusFor(claims);
        return {
          text: item.text,
          status,
          tone: toneFor(status),
          evidence: referencesFor(page.claims, item.claimIds),
        };
      }),
      situations: content.situations.map((item, index) => ({
        id: item.id,
        index: String(index + 1).padStart(2, "0"),
        title: item.title,
        situation: item.situation,
        productResponse: item.productResponse,
        evidence: referencesFor(page.claims, item.claimIds),
      })),
      boundaries: {
        heading: {
          id: "product-control-boundaries",
          eyebrow: content.statement.eyebrow,
          title: page.route.purpose,
          introduction: content.statement.summary,
        },
        product: adaptBoundary(requireBoundary(content.controlBoundaries, "ipxease"), page.claims),
        router: adaptBoundary(requireBoundary(content.controlBoundaries, "router"), page.claims),
        operator: adaptBoundary(
          requireBoundary(content.controlBoundaries, "silent-never"),
          page.claims,
        ),
      },
      capabilityIndex: {
        heading: {
          id: "product-capability-index",
          eyebrow: page.route.label,
          title: page.metadata.title,
          introduction: page.metadata.description,
        },
        items: content.capabilityIndex.map((item) => {
          const claim = requireClaim(page.claims, item.claimId);
          if (claim.status !== "verified") {
            throw new Error(`W09 capability ${claim.id} is not a verified W03 claim`);
          }
          return {
            id: `product-capability-${item.order}`,
            order: item.order,
            title: claim.short,
            detail: claim.detail,
            status: claim.status,
            tone: toneFor(claim.status),
            evidence: referencesFor(page.claims, [claim.id]),
          };
        }),
      },
      requirements: {
        heading: {
          id: "product-requirements",
          eyebrow: page.route.label,
          title: content.requirements.heading,
          introduction: page.metadata.description,
        },
        items: content.requirements.facts.map((fact) => {
          const claims = claimsFor(page.claims, fact.claimIds);
          const status = statusFor(claims);
          return {
            label: claims.map((claim) => claim.short).join(" / "),
            value: status,
            detail: fact.text,
            tone: toneFor(status),
            evidence: referencesFor(page.claims, fact.claimIds),
          };
        }),
      },
      limitations: content.limitationsAndRecovery.map((item) => {
        const claims = claimsFor(page.claims, item.claimIds);
        const status = statusFor(claims);
        return {
          id: item.id,
          title: item.title,
          detail: item.limitation,
          status,
          tone: toneFor(status),
          nextAction: actionForRoute(
            item.nextAction,
            item.nextRouteId,
            getRoute(item.nextRouteId).purpose,
          ),
          evidence: referencesFor(page.claims, item.claimIds),
        };
      }),
      questions: content.faq.map((item) => ({
        id: item.id,
        question: item.question,
        answer: item.answer,
        nextAction:
          item.nextRouteId === null
            ? null
            : actionForRoute(
                getRoute(item.nextRouteId).label,
                item.nextRouteId,
                getRoute(item.nextRouteId).purpose,
              ),
        evidence: referencesFor(page.claims, item.claimIds),
      })),
      releaseAction,
    },
  };
}

function adaptWorkflowPage(page: typeof sourceWorkflowPage) {
  const { content } = page;
  const stages = content.ledger.map((stage) => ({
    id: stage.id,
    index: String(stage.order).padStart(2, "0"),
    name: stage.title,
    summary: stage.purpose,
    input: stage.input,
    authority: stage.authority,
    action: stage.action,
    evidenceEmitted: stage.evidence,
    blockedState: stage.blockedState,
    degradedState: stage.degradedState,
    nextAction: stage.nextAction,
    mediaChapterId: stage.mediaChapterId,
    evidence: referencesFor(page.claims, stage.claimIds),
  }));

  const chapters = stages.map((stage, index) => {
    const media = adaptMedia(
      requireMediaPresentation(page.media, index, stage.mediaChapterId),
      stage.mediaChapterId,
      page.claims,
    );
    if (media.status === "approved" && media.chapterId !== stage.mediaChapterId) {
      throw new Error(`W09 workflow media ${media.id} does not match ${stage.mediaChapterId}`);
    }
    return {
      id: stage.mediaChapterId,
      stage,
      media,
    };
  });

  const firstChapter = chapters[0];
  if (!firstChapter) {
    throw new Error("W09 workflow requires the W03 Discover chapter");
  }

  const releaseAction = adaptRelease(page);

  return {
    metadata: page.metadata,
    structuredData: page.structuredData.items,
    content: {
      route: page.route.path,
      routeLabel: page.route.label,
      routePurpose: page.route.purpose,
      hero: {
        id: "workflow-hero-title",
        eyebrow: content.introduction.eyebrow,
        title: content.introduction.headline,
        summary: content.introduction.summary,
        releaseTruth: content.introduction.stateRule,
        primaryAction: releaseAction.primaryAction,
        media: firstChapter.media,
        evidence: referencesFor(page.claims, content.introduction.claimIds),
      },
      qualification: [
        adaptClaimRecord(page.claims, "claim-ubuntu-q1-qualified"),
        adaptClaimRecord(page.claims, "claim-windows-q2-qualified"),
      ],
      clientBoundary: adaptClaimRecord(page.claims, "claim-multi-client-qualified"),
      ledger: {
        heading: {
          id: "workflow-operational-ledger",
          eyebrow: page.route.label,
          title: page.route.purpose,
          introduction: content.introduction.stateRule,
        },
        stages,
      },
      chapters,
      releaseAction,
    },
  };
}

export const productRouteDocument = adaptProductPage(sourceProductPage);
export const workflowRouteDocument = adaptWorkflowPage(sourceWorkflowPage);

export type ProductRouteDocument = typeof productRouteDocument;
export type WorkflowRouteDocument = typeof workflowRouteDocument;
export type ProductExperienceModel = ProductRouteDocument["content"];
export type WorkflowExperienceModel = WorkflowRouteDocument["content"];
export type ProductMedia = ProductExperienceModel["hero"]["media"];
export type ActionLink = ProductExperienceModel["hero"]["primaryAction"];
export type ExperienceHero = ProductExperienceModel["hero"] | WorkflowExperienceModel["hero"];
export type ReleaseCallToAction = ProductExperienceModel["releaseAction"];
export type RequirementsContent = ProductExperienceModel["requirements"];
export type SectionHeading =
  | ProductExperienceModel["boundaries"]["heading"]
  | ProductExperienceModel["capabilityIndex"]["heading"]
  | ProductExperienceModel["requirements"]["heading"]
  | WorkflowExperienceModel["ledger"]["heading"];

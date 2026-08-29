import type {
  EvidenceReference,
  ProductExperienceModel,
  ProductMedia,
  WorkflowExperienceModel,
} from "../__fixtures__/content-contract";

export type EvidenceContractIssue = Readonly<{
  path: string;
  message: string;
}>;

function inspectReferences(
  references: readonly EvidenceReference[],
  path: string,
  issues: EvidenceContractIssue[],
  requiredDisposition?: EvidenceReference["disposition"],
) {
  if (references.length === 0) {
    issues.push({
      path,
      message: "claim-bearing content has no evidence reference",
    });
    return;
  }

  for (const [index, reference] of references.entries()) {
    const referencePath = `${path}.evidence[${index}]`;

    if (!reference.claimId.trim()) {
      issues.push({ path: referencePath, message: "claim ID is empty" });
    }

    if (!reference.evidenceId.trim()) {
      issues.push({ path: referencePath, message: "evidence ID is empty" });
    }

    if (!reference.label.trim()) {
      issues.push({ path: referencePath, message: "evidence label is empty" });
    }

    if (requiredDisposition && reference.disposition !== requiredDisposition) {
      issues.push({
        path: referencePath,
        message: `expected ${requiredDisposition} evidence, received ${reference.disposition}`,
      });
    }
  }
}

function inspectMedia(
  media: ProductMedia,
  path: string,
  issues: EvidenceContractIssue[],
) {
  if (media.approval !== "approved") {
    issues.push({ path, message: "public media is not approved" });
  }

  inspectReferences(media.evidence, path, issues);

  if (media.kind === "verified-screenshot") {
    if (!media.nativeCommit.trim() || !media.nativeVersion.trim()) {
      issues.push({
        path,
        message: "verified screenshot lacks native identity",
      });
    }

    if (media.width <= 0 || media.height <= 0) {
      issues.push({
        path,
        message: "verified screenshot lacks intrinsic dimensions",
      });
    }
  }

  if (media.kind === "product-preview" && media.label !== "Product preview") {
    issues.push({
      path,
      message: "conceptual product media is not visibly labelled",
    });
  }
}

export function inspectProductEvidence(
  content: ProductExperienceModel,
): EvidenceContractIssue[] {
  const issues: EvidenceContractIssue[] = [];

  inspectReferences(content.hero.evidence, "hero", issues);
  inspectMedia(content.hero.media, "hero.media", issues);
  inspectReferences(content.shortAnswer.evidence, "shortAnswer", issues);

  content.evidenceRibbon.items.forEach((item, index) =>
    inspectReferences(item.evidence, `evidenceRibbon.items[${index}]`, issues),
  );
  content.situations.items.forEach((item, index) =>
    inspectReferences(item.evidence, `situations.items[${index}]`, issues),
  );
  content.boundaries.items.forEach((item, index) =>
    inspectReferences(item.evidence, `boundaries.items[${index}]`, issues),
  );
  content.capabilityIndex.groups.forEach((group, groupIndex) =>
    group.capabilities.forEach((capability, capabilityIndex) =>
      inspectReferences(
        capability.evidence,
        `capabilityIndex.groups[${groupIndex}].capabilities[${capabilityIndex}]`,
        issues,
        "verified",
      ),
    ),
  );
  content.requirements.items.forEach((item, index) =>
    inspectReferences(item.evidence, `requirements.items[${index}]`, issues),
  );
  content.limitations.items.forEach((item, index) =>
    inspectReferences(item.evidence, `limitations.items[${index}]`, issues),
  );
  content.questions.items.forEach((item, index) =>
    inspectReferences(item.evidence, `questions.items[${index}]`, issues),
  );
  inspectReferences(content.releaseAction.evidence, "releaseAction", issues);

  return issues;
}

export function inspectWorkflowEvidence(
  content: WorkflowExperienceModel,
): EvidenceContractIssue[] {
  const issues: EvidenceContractIssue[] = [];
  const requiredStageIds = [
    "discover",
    "prepare",
    "publish",
    "observe",
    "diagnose-recover",
  ];
  const actualStageIds = content.ledger.stages.map((stage) => stage.id);

  if (actualStageIds.join(":") !== requiredStageIds.join(":")) {
    issues.push({
      path: "ledger.stages",
      message: "operational stages do not preserve the canonical sequence",
    });
  }

  inspectReferences(content.hero.evidence, "hero", issues);
  inspectMedia(content.hero.media, "hero.media", issues);
  content.ledger.stages.forEach((stage, index) =>
    inspectReferences(stage.evidence, `ledger.stages[${index}]`, issues),
  );
  content.chapters.items.forEach((chapter, index) => {
    inspectReferences(chapter.evidence, `chapters.items[${index}]`, issues);
    inspectMedia(chapter.media, `chapters.items[${index}].media`, issues);
  });
  content.stateModel.items.forEach((item, index) =>
    inspectReferences(item.evidence, `stateModel.items[${index}]`, issues),
  );
  content.readiness.items.forEach((item, index) =>
    inspectReferences(item.evidence, `readiness.items[${index}]`, issues),
  );
  content.failureRoute.items.forEach((item, index) =>
    inspectReferences(item.evidence, `failureRoute.items[${index}]`, issues),
  );
  content.requirements.items.forEach((item, index) =>
    inspectReferences(item.evidence, `requirements.items[${index}]`, issues),
  );
  inspectReferences(content.releaseAction.evidence, "releaseAction", issues);

  return issues;
}

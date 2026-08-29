import type {
  EvidenceReference,
  ProductExperienceModel,
  ProductMedia,
  WorkflowExperienceModel,
} from "../content-seams";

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
    if (!reference.source.trim()) {
      issues.push({ path: referencePath, message: "evidence source is empty" });
    }
    if (requiredDisposition && reference.disposition !== requiredDisposition) {
      issues.push({
        path: referencePath,
        message: `expected ${requiredDisposition} evidence, received ${reference.disposition}`,
      });
    }
  }
}

function inspectMedia(media: ProductMedia, path: string, issues: EvidenceContractIssue[]) {
  if (media.status === "unavailable") {
    if (!media.title.trim() || !media.caption.trim()) {
      issues.push({ path, message: "media fallback copy is empty" });
    }
    return;
  }

  inspectReferences(media.evidence, path, issues);

  if (media.kind === "product-preview" && media.approval !== "concept-only") {
    issues.push({
      path,
      message: "product preview is not labelled as a concept",
    });
  }
  if (media.kind === "verified-screenshot" && (!media.sourcePath || !media.nativeVersion)) {
    issues.push({
      path,
      message: "verified screenshot lacks source or native version",
    });
  }
}

export function inspectProductEvidence(content: ProductExperienceModel): EvidenceContractIssue[] {
  const issues: EvidenceContractIssue[] = [];

  inspectReferences(content.hero.evidence, "hero", issues);
  inspectMedia(content.hero.media, "hero.media", issues);
  content.shortAnswer.items.forEach((item, index) =>
    inspectReferences(item.evidence, `shortAnswer.items[${index}]`, issues),
  );
  content.evidenceRibbon.forEach((item, index) =>
    inspectReferences(item.evidence, `evidenceRibbon[${index}]`, issues),
  );
  content.situations.forEach((item, index) =>
    inspectReferences(item.evidence, `situations[${index}]`, issues),
  );
  for (const [owner, boundary] of Object.entries({
    operator: content.boundaries.operator,
    product: content.boundaries.product,
    router: content.boundaries.router,
  })) {
    boundary.facts.forEach((fact, index) =>
      inspectReferences(fact.evidence, `boundaries.${owner}.facts[${index}]`, issues),
    );
  }
  content.capabilityIndex.items.forEach((capability, index) =>
    inspectReferences(capability.evidence, `capabilityIndex.items[${index}]`, issues, "verified"),
  );
  content.requirements.items.forEach((item, index) =>
    inspectReferences(item.evidence, `requirements.items[${index}]`, issues),
  );
  content.limitations.forEach((item, index) =>
    inspectReferences(item.evidence, `limitations[${index}]`, issues),
  );
  content.questions.forEach((item, index) =>
    inspectReferences(item.evidence, `questions[${index}]`, issues),
  );
  inspectReferences(content.releaseAction.evidence, "releaseAction", issues);

  return issues;
}

export function inspectWorkflowEvidence(content: WorkflowExperienceModel): EvidenceContractIssue[] {
  const issues: EvidenceContractIssue[] = [];
  const requiredStageIds = ["discover", "prepare", "publish", "observe", "diagnose-recover"];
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
  content.chapters.forEach((chapter, index) =>
    inspectMedia(chapter.media, `chapters[${index}].media`, issues),
  );
  inspectReferences(content.releaseAction.evidence, "releaseAction", issues);

  return issues;
}

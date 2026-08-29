import { z } from "zod";

import { assertClaimReferencesExist, assertClaimsAllowedForRoute } from "./claims";
import { getProductMediaByChapter } from "./media";
import { claimIdSchema, nonEmptyStringSchema } from "./schema";

export const workflowStageIdSchema = z.enum([
  "discover",
  "prepare",
  "publish",
  "observe",
  "diagnose-recover",
]);
export type WorkflowStageId = z.infer<typeof workflowStageIdSchema>;

export const workflowLedgerRecordSchema = z
  .object({
    id: workflowStageIdSchema,
    order: z.number().int().min(1).max(5),
    title: nonEmptyStringSchema,
    purpose: nonEmptyStringSchema,
    input: nonEmptyStringSchema,
    authority: nonEmptyStringSchema,
    action: nonEmptyStringSchema,
    evidence: nonEmptyStringSchema,
    blockedState: nonEmptyStringSchema,
    degradedState: nonEmptyStringSchema,
    nextAction: nonEmptyStringSchema,
    mediaChapterId: z.string().regex(/^chapter-[a-z0-9]+(?:-[a-z0-9]+)*$/),
    claimIds: z.array(claimIdSchema).min(1),
  })
  .strict();

export type WorkflowLedgerRecord = z.infer<typeof workflowLedgerRecordSchema>;

export const workflowIntroduction = z
  .object({
    eyebrow: nonEmptyStringSchema,
    headline: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    stateRule: nonEmptyStringSchema,
    claimIds: z.array(claimIdSchema).min(1),
  })
  .strict()
  .parse({
    eyebrow: "An evidence-led operating path",
    headline: "Discover, prepare, publish, observe, then diagnose",
    summary:
      "IPXEase does not collapse configured intent, prepared media, active publication and a client outcome into one success state.",
    stateRule:
      "Each stage names its input, authority, evidence, blocked state and next safe action.",
    claimIds: ["claim-state-separation", "claim-current-evidence-only"],
  });

export const workflowLedger = z.array(workflowLedgerRecordSchema).parse([
  {
    id: "discover",
    order: 1,
    title: "Discover",
    purpose: "Observe possible source media without granting publication authority.",
    input: "A user-selected folder or source-media location.",
    authority: "The observation record describes what was found; it does not admit or publish it.",
    action: "Inspect the source and record bounded observations.",
    evidence: "Observed path, media family indicators and current validation state.",
    blockedState: "Unknown or ambiguous media remains unadmitted.",
    degradedState: "Incomplete observations stay visibly incomplete rather than appearing ready.",
    nextAction: "Select an exact source for verification and managed preparation.",
    mediaChapterId: "chapter-discover",
    claimIds: [
      "claim-discovery-is-not-admission",
      "claim-current-evidence-only",
      "claim-unqualified-paths-fail-closed",
    ],
  },
  {
    id: "prepare",
    order: 2,
    title: "Prepare",
    purpose: "Create managed prepared state while preserving the user-owned source.",
    input: "An exact admitted source-media selection.",
    authority: "Revalidation and managed preparation establish the bounded prepared state.",
    action: "Revalidate the selected media and prepare a separate managed representation.",
    evidence:
      "Prepared-state identity and current validation evidence remain separate from discovery.",
    blockedState: "A source that fails revalidation cannot become prepared authority.",
    degradedState: "A partial or stale preparation cannot appear current or publishable.",
    nextAction: "Correct the source or proceed with a current prepared record.",
    mediaChapterId: "chapter-prepare",
    claimIds: [
      "claim-managed-preparation",
      "claim-user-media-preserved",
      "claim-current-evidence-only",
      "claim-unqualified-paths-fail-closed",
    ],
  },
  {
    id: "publish",
    order: 3,
    title: "Publish",
    purpose: "Turn eligible prepared intent into one immutable active menu generation.",
    input: "Current prepared media and desired profile configuration.",
    authority: "The active generation, not mutable desired profiles, defines the running menu.",
    action: "Publish an eligible generation and start or stop listeners through explicit commands.",
    evidence: "Desired, prepared and active-generation identities remain independently visible.",
    blockedState: "Ineligible or unqualified paths remain outside the active generation.",
    degradedState: "A desired change does not silently rewrite the running menu.",
    nextAction: "Confirm the active generation, then explicitly start the services when intended.",
    mediaChapterId: "chapter-publish",
    claimIds: [
      "claim-immutable-active-menu",
      "claim-explicit-service-control",
      "claim-state-separation",
      "claim-unqualified-paths-fail-closed",
    ],
  },
  {
    id: "observe",
    order: 4,
    title: "Observe",
    purpose: "Show current network evidence without claiming a client outcome that was not proven.",
    input: "An explicit running state, active generation and observed client traffic.",
    authority:
      "Timestamped observations describe the network path; the router still owns DHCP leases.",
    action: "Record current discovery and transfer evidence against the active generation.",
    evidence: "Observed requests, bounded protocol state and evidence age.",
    blockedState: "No current observation means no healthy client-evidence claim.",
    degradedState: "Stale or incomplete evidence loses its healthy presentation.",
    nextAction: "Follow the last current observation to the first blocked or missing boundary.",
    mediaChapterId: "chapter-observe",
    claimIds: [
      "claim-current-evidence-only",
      "claim-state-separation",
      "claim-proxydhcp-router-authority",
    ],
  },
  {
    id: "diagnose-recover",
    order: 5,
    title: "Diagnose and recover",
    purpose: "Keep an unqualified path blocked and name the next bounded recovery action.",
    input:
      "The active generation, current observations and an explicit blocked, degraded or failed state.",
    authority:
      "Retained current evidence determines the last proven boundary; unsupported assumptions do not.",
    action:
      "Trace the first missing or failed boundary and preserve source media while correcting it.",
    evidence: "The path records what was desired, prepared, published, observed and proven.",
    blockedState: "Unqualified image, automation, script or Secure Boot paths stay blocked.",
    degradedState: "A previously healthy path does not stay green after its evidence expires.",
    nextAction: "Correct the named input, prepare or publish again, then collect fresh evidence.",
    mediaChapterId: "chapter-diagnose-recover",
    claimIds: [
      "claim-unqualified-paths-fail-closed",
      "claim-current-evidence-only",
      "claim-state-separation",
      "claim-user-media-preserved",
    ],
  },
]);

export const workflowClaimReferences = [
  ...workflowIntroduction.claimIds,
  ...workflowLedger.flatMap((stage) => stage.claimIds),
] as const;

export function getWorkflowStage(stageId: WorkflowStageId): WorkflowLedgerRecord {
  const stage = workflowLedger.find((item) => item.id === stageId);
  if (!stage) throw new Error(`Unknown workflow stage ${stageId}`);
  return stage;
}

assertClaimReferencesExist(workflowClaimReferences);
assertClaimsAllowedForRoute(workflowClaimReferences, "workflow");

for (const stage of workflowLedger) {
  const media = getProductMediaByChapter(stage.mediaChapterId);
  if (!media.allowedRoutes.includes("workflow")) {
    throw new Error(`Workflow media ${media.id} is not approved for the workflow route`);
  }
}

if (new Set(workflowLedger.map((stage) => stage.order)).size !== workflowLedger.length) {
  throw new Error("Workflow ledger orders must be unique");
}

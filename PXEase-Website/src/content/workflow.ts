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

export const workflowLedgerRecordSchema = z.strictObject({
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
});

export type WorkflowLedgerRecord = z.infer<typeof workflowLedgerRecordSchema>;

export const workflowIntroduction = z
  .strictObject({
    eyebrow: nonEmptyStringSchema,
    headline: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    stateRule: nonEmptyStringSchema,
    claimIds: z.array(claimIdSchema).min(1),
  })
  .parse({
    eyebrow: "Workflow",
    headline: "Keep prepared material. Publish a sealed generation.",
    summary:
      "The SwiftUI control plane moves from source inspection to managed preparation, sealed publication, explicit Start, client evidence, Stop and reconciliation without becoming iPXE or taking DHCP lease authority from your router.",
    stateRule:
      "Each stage names its input, authority, evidence, blocked state and next safe action.",
    claimIds: [
      "claim-swift-native-control-plane",
      "claim-native-macos-app",
      "claim-mac-host-x86-client-boundary",
      "claim-proxydhcp-router-authority",
      "claim-managed-media-profile-reuse",
      "claim-multi-entry-active-generation",
      "claim-explicit-service-control",
      "claim-state-separation",
      "claim-current-evidence-only",
    ],
  });

export const workflowLedger = z.array(workflowLedgerRecordSchema).parse([
  {
    id: "discover",
    order: 1,
    title: "Inspect and classify",
    purpose:
      "Add source media. IPXEase identifies what it can, records confidence and provenance, and keeps the original source outside the served tree.",
    input: "Source media.",
    authority: "Classification and provenance.",
    action: "Inspect the source and record bounded observations without publishing it.",
    evidence: "Observed media family, confidence, provenance and current validation state.",
    blockedState: "Unknown or conflicting classification.",
    degradedState:
      "Incomplete classification stays visibly incomplete rather than appearing ready.",
    nextAction: "Review the evidence before preparation.",
    mediaChapterId: "chapter-discover",
    claimIds: [
      "claim-discovery-is-not-admission",
      "claim-user-media-preserved",
      "claim-current-evidence-only",
      "claim-unqualified-paths-fail-closed",
    ],
  },
  {
    id: "prepare",
    order: 2,
    title: "Prepare managed material",
    purpose:
      "Build reusable managed boot material, choose a boot profile and trusted recipe, then record Windows driver sources, setup mode and delivery policy without publishing the discovered source.",
    input: "Classified source and trusted recipe material.",
    authority: "Boot profile and preparation policy.",
    action:
      "Revalidate the source, prepare managed material and record the selected profile and delivery choices.",
    evidence:
      "Prepared-material identity, recipe trust, boot-profile choices and current validation evidence.",
    blockedState: "Missing trust, required material or profile choice.",
    degradedState: "Partial or stale preparation cannot appear current or publishable.",
    nextAction: "Resolve the named preparation boundary.",
    mediaChapterId: "chapter-prepare",
    claimIds: [
      "claim-managed-preparation",
      "claim-managed-media-profile-reuse",
      "claim-user-media-preserved",
      "claim-boot-profile-control",
      "claim-recipe-pack-trust-boundary",
      "claim-windows-driver-source-inventory",
      "claim-current-evidence-only",
      "claim-unqualified-paths-fail-closed",
    ],
  },
  {
    id: "publish",
    order: 3,
    title: "Preflight and start",
    purpose:
      "Choose the interface, seal eligible profile or image entries into a new immutable generation, run read-only preflight and start deliberately only when every required boundary passes.",
    input: "Prepared profile and selected interface.",
    authority: "Operator Start after preflight.",
    action: "Publish the eligible generation, complete preflight and start services explicitly.",
    evidence: "Interface, helper, listener, router-DHCP and active-generation state.",
    blockedState: "A failed or unknown preflight.",
    degradedState: "A desired change does not silently rewrite the running generation.",
    nextAction: "Fix the named check, then run preflight again.",
    mediaChapterId: "chapter-publish",
    claimIds: [
      "claim-immutable-active-menu",
      "claim-multi-entry-active-generation",
      "claim-explicit-service-control",
      "claim-proxydhcp-router-authority",
      "claim-state-separation",
      "claim-unqualified-paths-fail-closed",
    ],
  },
  {
    id: "observe",
    order: 4,
    title: "Follow the session",
    purpose:
      "A compatible x86 client receives its lease from the router, follows its firmware-matched menu choice and records discovery, iPXE, transfer, setup and outcome as separate evidence, with protected Windows media admitted per client-bound session.",
    input: "Client discovery and delivery events.",
    authority: "Observed protocol and session evidence.",
    action: "Follow discovery, iPXE, transfer, setup and outcome against the active generation.",
    evidence: "Timestamped discovery, transfer, admitted-session, setup and outcome records.",
    blockedState: "The last evidenced handoff, never an assumed success.",
    degradedState:
      "Stale evidence loses its healthy presentation, and multi-entry publication is never presented as simultaneous-client qualification.",
    nextAction: "Inspect the first missing or failed handoff.",
    mediaChapterId: "chapter-observe",
    claimIds: [
      "claim-current-evidence-only",
      "claim-state-separation",
      "claim-proxydhcp-router-authority",
      "claim-mac-host-x86-client-boundary",
      "claim-windows-protected-smb-qualified",
      "claim-ubuntu-q1-qualified",
      "claim-windows-q2-qualified",
      "claim-multi-entry-active-generation",
    ],
  },
  {
    id: "diagnose-recover",
    order: 5,
    title: "Stop and reconcile",
    purpose:
      "Stop closes listeners and admitted delivery sessions, revokes temporary credentials, removes session shares and reconciles the final state. Cleanup evidence is part of the outcome.",
    input: "Service, session and cleanup state.",
    authority: "Operator Stop and recorded reconciliation.",
    action: "Stop explicitly, clean up admitted resources and retain the final evidence.",
    evidence: "Listener shutdown, credential revocation, share removal and reconciled outcome.",
    blockedState: "Incomplete cleanup or unresolved outcome.",
    degradedState: "An expired or partial cleanup record cannot appear reconciled.",
    nextAction: "Complete the named recovery step and preserve the evidence.",
    mediaChapterId: "chapter-diagnose-recover",
    claimIds: [
      "claim-unqualified-paths-fail-closed",
      "claim-current-evidence-only",
      "claim-state-separation",
      "claim-user-media-preserved",
      "claim-explicit-service-control",
    ],
  },
]);

export const workflowDisclosureClaimIds = ["claim-multi-client-qualified"] as const;

export const workflowClaimReferences = [
  ...workflowIntroduction.claimIds,
  ...workflowLedger.flatMap((stage) => stage.claimIds),
  ...workflowDisclosureClaimIds,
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

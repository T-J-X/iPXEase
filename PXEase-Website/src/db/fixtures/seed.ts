import { and, eq } from "drizzle-orm";
import type { Database } from "../client";
import {
  auditEvents,
  billingCustomers,
  catalogPrices,
  catalogProducts,
  customerProfiles,
  deviceLabels,
  entitlements,
  licenseActivations,
  licenseEntitlements,
  licenses,
  member,
  organisationLicenceAssignments,
  organization,
  releaseApprovals,
  releaseArtifactArchitectures,
  releaseArtifacts,
  releaseCatalogueHeads,
  releaseCatalogueRevisions,
  releaseEligibility,
  releaseEvidence,
  releaseStateTransitions,
  releases,
  subscriptionItems,
  subscriptions,
  supportRequests,
  transactions,
  trials,
  user,
  webhookEvents,
} from "../schema";
import { SYNTHETIC_FIXTURE_SET, SYNTHETIC_IDS } from "./synthetic";

export interface SyntheticSeedResult {
  readonly classification: "synthetic-only";
  readonly disposition: "created" | "already_present";
}

/**
 * Loads only deterministic `.invalid` synthetic records. Every write is one
 * transaction so a failed evidence or ownership constraint leaves no partial
 * fixture set.
 */
export async function seedSyntheticDatabase(database: Database): Promise<SyntheticSeedResult> {
  return database.transaction(async (tx) => {
    const existing = await tx
      .select({ id: releases.id })
      .from(releases)
      .where(eq(releases.id, SYNTHETIC_IDS.release));

    await tx.insert(user).values(SYNTHETIC_FIXTURE_SET.users).onConflictDoNothing();
    await tx.insert(organization).values(SYNTHETIC_FIXTURE_SET.organizations).onConflictDoNothing();
    await tx.insert(member).values(SYNTHETIC_FIXTURE_SET.members).onConflictDoNothing();
    await tx.insert(customerProfiles).values(SYNTHETIC_FIXTURE_SET.profiles).onConflictDoNothing();

    await tx.insert(catalogProducts).values(SYNTHETIC_FIXTURE_SET.products).onConflictDoNothing();
    await tx.insert(catalogPrices).values(SYNTHETIC_FIXTURE_SET.prices).onConflictDoNothing();
    await tx.insert(trials).values(SYNTHETIC_FIXTURE_SET.trials).onConflictDoNothing();
    await tx
      .insert(billingCustomers)
      .values(SYNTHETIC_FIXTURE_SET.billingCustomers)
      .onConflictDoNothing();
    await tx.insert(transactions).values(SYNTHETIC_FIXTURE_SET.transactions).onConflictDoNothing();
    await tx
      .insert(subscriptions)
      .values(SYNTHETIC_FIXTURE_SET.subscriptions)
      .onConflictDoNothing();
    await tx
      .insert(subscriptionItems)
      .values(SYNTHETIC_FIXTURE_SET.subscriptionItems)
      .onConflictDoNothing();
    await tx.insert(entitlements).values(SYNTHETIC_FIXTURE_SET.entitlements).onConflictDoNothing();

    await tx.insert(licenses).values(SYNTHETIC_FIXTURE_SET.licences).onConflictDoNothing();
    await tx
      .insert(licenseEntitlements)
      .values(SYNTHETIC_FIXTURE_SET.licenceEntitlements)
      .onConflictDoNothing();
    await tx
      .insert(organisationLicenceAssignments)
      .values(SYNTHETIC_FIXTURE_SET.organisationLicenceAssignments)
      .onConflictDoNothing();
    await tx
      .insert(licenseActivations)
      .values(SYNTHETIC_FIXTURE_SET.activations)
      .onConflictDoNothing();
    await tx.insert(deviceLabels).values(SYNTHETIC_FIXTURE_SET.deviceLabels).onConflictDoNothing();

    await tx.insert(releases).values(SYNTHETIC_FIXTURE_SET.releases).onConflictDoNothing();
    await tx
      .insert(releaseArtifacts)
      .values(SYNTHETIC_FIXTURE_SET.releaseArtifacts)
      .onConflictDoNothing();
    await tx
      .insert(releaseArtifactArchitectures)
      .values(SYNTHETIC_FIXTURE_SET.releaseArtifactArchitectures)
      .onConflictDoNothing();
    await tx
      .insert(releaseEvidence)
      .values(SYNTHETIC_FIXTURE_SET.releaseEvidence)
      .onConflictDoNothing();
    await tx
      .insert(releaseApprovals)
      .values(SYNTHETIC_FIXTURE_SET.releaseApprovals)
      .onConflictDoNothing();
    await tx.insert(auditEvents).values(SYNTHETIC_FIXTURE_SET.auditEvents).onConflictDoNothing();

    if (existing.length === 0) {
      await tx.insert(releaseStateTransitions).values(SYNTHETIC_FIXTURE_SET.releaseTransitions);
      await tx
        .update(releases)
        .set({
          status: "available",
          releasedAt: new Date("2026-08-28T08:10:00.000Z"),
          releaseDate: new Date("2026-08-28T00:00:00.000Z"),
          version: 1n,
          updatedAt: new Date("2026-08-28T08:10:00.000Z"),
        })
        .where(and(eq(releases.id, SYNTHETIC_IDS.release), eq(releases.status, "candidate")));
      await tx
        .insert(releaseCatalogueRevisions)
        .values(SYNTHETIC_FIXTURE_SET.releaseCatalogueRevisions);
      await tx.insert(releaseCatalogueHeads).values(SYNTHETIC_FIXTURE_SET.releaseCatalogueHeads);
    }

    await tx
      .insert(releaseEligibility)
      .values(SYNTHETIC_FIXTURE_SET.releaseEligibility)
      .onConflictDoNothing();
    await tx
      .insert(webhookEvents)
      .values(SYNTHETIC_FIXTURE_SET.webhookEvents)
      .onConflictDoNothing();
    await tx
      .insert(supportRequests)
      .values(SYNTHETIC_FIXTURE_SET.supportRequests)
      .onConflictDoNothing();

    return {
      classification: "synthetic-only",
      disposition: existing.length === 0 ? "created" : "already_present",
    };
  });
}

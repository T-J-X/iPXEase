// @vitest-environment node

import { getTableName } from "drizzle-orm";
import { getTableConfig, PgTable } from "drizzle-orm/pg-core";
import { describe, expect, it } from "vitest";
import * as schema from "../schema";

// cspell:words uidx

const schemaValues: readonly unknown[] = Object.values(schema);
const tables = schemaValues.filter((value): value is PgTable => value instanceof PgTable);

describe("PostgreSQL schema contract", () => {
  it("materializes every table callback with named relational constraints", () => {
    const configs = tables.map((table) => getTableConfig(table));
    const names = configs.map((config) => config.name);

    expect(new Set(names).size).toBe(names.length);
    expect(names).toEqual(
      expect.arrayContaining([
        "user",
        "organization",
        "entitlements",
        "licenses",
        "webhook_events",
        "outbox_jobs",
        "releases",
        "download_grants",
        "auth_recovery_reveal_operations",
      ]),
    );
    expect(configs).toHaveLength(59);
    for (const config of configs) {
      expect(config.columns.length).toBeGreaterThan(1);
      expect(config.name).toBe(getTableName(config.columns[0]!.table));
      const relationalNames = [
        ...config.indexes.map((index) => index.config.name),
        ...config.uniqueConstraints.map((constraint) => constraint.name),
        ...config.foreignKeys.map((foreignKey) => foreignKey.getName()),
        ...config.checks.map((check) => check.name),
        ...config.primaryKeys.map((primaryKey) => primaryKey.getName()),
      ];
      expect(relationalNames.every((name) => typeof name === "string" && name.length > 0)).toBe(
        true,
      );
    }
  });

  it("preserves the high-risk ownership and event identity invariants", () => {
    const byName = new Map(tables.map((table) => [getTableName(table), getTableConfig(table)]));

    expect(byName.get("billing_customers")?.checks.map((check) => check.name)).toContain(
      "billing_customers_exactly_one_owner_check",
    );
    expect(byName.get("entitlements")?.checks.map((check) => check.name)).toContain(
      "entitlements_exactly_one_owner_check",
    );
    expect(byName.get("licenses")?.checks.map((check) => check.name)).toContain(
      "licenses_exactly_one_owner_check",
    );
    expect(byName.get("webhook_events")?.indexes.map((index) => index.config.name)).toEqual(
      expect.arrayContaining([
        "webhook_events_provider_event_uidx",
        "webhook_events_keygen_idempotency_uidx",
      ]),
    );
    expect(byName.get("outbox_jobs")?.indexes.map((index) => index.config.name)).toContain(
      "outbox_jobs_claim_idx",
    );
    expect(byName.get("release_catalogue_heads")?.checks.map((check) => check.name)).toContain(
      "release_catalogue_heads_channel_check",
    );
    expect(
      byName.get("auth_recovery_reveal_operations")?.indexes.map((index) => index.config.name),
    ).toEqual(
      expect.arrayContaining([
        "auth_recovery_reveal_operations_reference_uidx",
        "auth_recovery_reveal_operations_pending_lease_idx",
      ]),
    );
    expect(byName.get("licensing_operation_receipts")?.checks.map((check) => check.name)).toContain(
      "licensing_operation_receipts_schedule_check",
    );
  });
});

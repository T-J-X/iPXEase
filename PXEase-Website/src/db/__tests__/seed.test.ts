// @vitest-environment node

import { getTableName, type Table } from "drizzle-orm";
import { describe, expect, it } from "vitest";
import type { Database } from "../client";
import { seedSyntheticDatabase } from "../fixtures/seed";

interface RecordedWrite {
  readonly operation: "insert" | "update";
  readonly table: string;
  values?: unknown;
}

function createSeedDatabase(releaseExists: boolean): Readonly<{
  database: Database;
  writes: RecordedWrite[];
}> {
  const writes: RecordedWrite[] = [];
  // oxlint-disable-next-line unicorn/consistent-function-scoping -- closure-local fluent DB double
  const builder = (result: readonly unknown[], write?: RecordedWrite) => {
    const chain = new Proxy(
      {},
      {
        get(_target, property) {
          if (property === "then") {
            return (resolve: (value: readonly unknown[]) => unknown) => resolve(result);
          }
          return (value: unknown) => {
            if (property === "values" || property === "set") {
              if (write) write.values = value;
            }
            return chain;
          };
        },
      },
    );
    return chain;
  };
  const tx = {
    select: () => builder(releaseExists ? [{ id: "synthetic-release" }] : []),
    insert: (table: Table) => {
      const write: RecordedWrite = {
        operation: "insert",
        table: getTableName(table),
      };
      writes.push(write);
      return builder([], write);
    },
    update: (table: Table) => {
      const write: RecordedWrite = {
        operation: "update",
        table: getTableName(table),
      };
      writes.push(write);
      return builder([], write);
    },
  };
  const database = {
    transaction: async <Result>(callback: (value: typeof tx) => Promise<Result>) => callback(tx),
  };
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- deterministic Drizzle test double
  return { database: database as unknown as Database, writes };
}

describe("synthetic database fixture transaction", () => {
  it("loads the complete fixture graph and publishes a new synthetic release", async () => {
    const fixture = createSeedDatabase(false);

    await expect(seedSyntheticDatabase(fixture.database)).resolves.toEqual({
      classification: "synthetic-only",
      disposition: "created",
    });
    expect(fixture.writes.map((write) => write.table)).toEqual(
      expect.arrayContaining([
        "user",
        "organization",
        "billing_customers",
        "entitlements",
        "licenses",
        "license_activations",
        "release_artifacts",
        "release_state_transitions",
        "release_catalogue_revisions",
        "release_catalogue_heads",
        "webhook_events",
        "support_requests",
      ]),
    );
    expect(
      fixture.writes.find((write) => write.operation === "update" && write.table === "releases"),
    ).toMatchObject({
      values: expect.objectContaining({ status: "available", version: 1n }),
    });
  });

  it("is replay-safe and skips one-time release publication writes", async () => {
    const fixture = createSeedDatabase(true);

    await expect(seedSyntheticDatabase(fixture.database)).resolves.toEqual({
      classification: "synthetic-only",
      disposition: "already_present",
    });
    expect(fixture.writes.some((write) => write.operation === "update")).toBe(false);
    expect(fixture.writes.map((write) => write.table)).not.toContain("release_state_transitions");
    expect(fixture.writes.map((write) => write.table)).not.toContain("release_catalogue_heads");
  });
});

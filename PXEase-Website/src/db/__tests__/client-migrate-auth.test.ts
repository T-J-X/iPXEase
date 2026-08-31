// @vitest-environment node

import { beforeEach, describe, expect, it, vi } from "vitest";

const doubles = vi.hoisted(() => {
  const end = vi.fn<(options?: unknown) => Promise<void>>(async () => undefined);
  const sql = Object.assign(() => undefined, { end });
  return {
    adapter: vi.fn<(...arguments_: unknown[]) => { kind: string }>(() => ({
      kind: "better-auth-adapter",
    })),
    drizzle: vi.fn<(...arguments_: unknown[]) => { kind: string }>(() => ({ kind: "database" })),
    end,
    migrate: vi.fn<(...arguments_: unknown[]) => Promise<void>>(async () => undefined),
    postgres: vi.fn<(...arguments_: unknown[]) => typeof sql>(() => sql),
    sql,
  };
});

vi.mock("better-auth/adapters/drizzle", () => ({
  drizzleAdapter: doubles.adapter,
}));
vi.mock("drizzle-orm/postgres-js", () => ({ drizzle: doubles.drizzle }));
vi.mock("drizzle-orm/postgres-js/migrator", () => ({
  migrate: doubles.migrate,
}));
vi.mock("postgres", () => ({ default: doubles.postgres }));

import {
  BETTER_AUTH_REQUIRED_PLUGIN_IDS,
  BETTER_AUTH_SCHEMA_VERSION,
  betterAuthDatabaseContract,
  betterAuthSchemaTables,
  createBetterAuthDatabaseAdapter,
} from "../better-auth";
import { createDatabaseClient, type Database } from "../client";
import { migrateDatabase } from "../migrate";

describe("database client and migration composition", () => {
  beforeEach(() => vi.clearAllMocks());

  it.each([
    ["runtime", 5, 20, 1_800, "ipxease-runtime", 15_000, 3_000],
    ["worker", 3, 20, 1_800, "worker-name", 15_000, 3_000],
    ["migration", 1, 5, 60, "ipxease-migration", 0, 5_000],
  ] as const)(
    "uses least-privilege %s pool and timeout defaults",
    async (mode, max, idleTimeout, maxLifetime, applicationName, statementTimeout, lockTimeout) => {
      const client = createDatabaseClient({
        connectionString: "postgresql://fixture.invalid/ipxease",
        mode,
        ...(mode === "worker" ? { applicationName } : {}),
      });

      expect(doubles.postgres).toHaveBeenCalledWith(
        "postgresql://fixture.invalid/ipxease",
        expect.objectContaining({
          max,
          prepare: false,
          connect_timeout: 10,
          idle_timeout: idleTimeout,
          max_lifetime: maxLifetime,
          connection: expect.objectContaining({
            application_name: applicationName,
            statement_timeout: statementTimeout,
            lock_timeout: lockTimeout,
            idle_in_transaction_session_timeout: 10_000,
          }),
        }),
      );
      expect(client.db).toEqual({ kind: "database" });
      expect(client.sql).toBe(doubles.sql);
      await client.close();
      expect(doubles.end).toHaveBeenCalledWith({ timeout: 5 });
    },
  );

  it("runs the selected forward migration folder and always closes", async () => {
    await migrateDatabase({
      directConnectionString: "postgresql://fixture.invalid/ipxease",
      migrationsFolder: "drizzle-fixture",
    });
    expect(doubles.migrate).toHaveBeenCalledWith(
      { kind: "database" },
      { migrationsFolder: "drizzle-fixture" },
    );
    expect(doubles.end).toHaveBeenCalledTimes(1);

    doubles.migrate.mockRejectedValueOnce(new Error("migration failed"));
    await expect(
      migrateDatabase({
        directConnectionString: "postgresql://fixture.invalid/ipxease",
      }),
    ).rejects.toThrow("migration failed");
    expect(doubles.migrate).toHaveBeenLastCalledWith(
      { kind: "database" },
      { migrationsFolder: "drizzle" },
    );
    expect(doubles.end).toHaveBeenCalledTimes(2);
  });
});

describe("Better Auth database contract", () => {
  it("pins the generated schema and required plugin assumptions", () => {
    expect(BETTER_AUTH_SCHEMA_VERSION).toBe("1.7.2");
    expect(BETTER_AUTH_REQUIRED_PLUGIN_IDS).toEqual([
      "organization",
      "two-factor",
      "passkey",
      "oauth-provider",
    ]);
    expect(betterAuthDatabaseContract).toEqual({
      idPolicy: "opaque_text",
      rateLimitStorage: "database",
      usePlural: false,
      provider: "pg",
      timestamps: "timestamptz",
    });

    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- adapter composition test double
    const database = { kind: "database" } as unknown as Database;
    expect(createBetterAuthDatabaseAdapter(database)).toEqual({
      kind: "better-auth-adapter",
    });
    expect(doubles.adapter).toHaveBeenCalledWith(database, {
      provider: "pg",
      schema: betterAuthSchemaTables,
      usePlural: false,
    });
  });
});

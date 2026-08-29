import { describe, expect, it } from "vitest";
import { runMigrationCommand } from "../commands/migrate";
import { runSyntheticSeedCommand } from "../commands/seed-synthetic";

describe("database command guards", () => {
  it("requires a database URL before migration", async () => {
    await expect(runMigrationCommand({ NODE_ENV: "test" })).rejects.toThrow("DATABASE_URL");
  });

  it("refuses synthetic seed without the exact classification marker", async () => {
    await expect(
      runSyntheticSeedCommand({ NODE_ENV: "test", DATABASE_URL: "redacted" }),
    ).rejects.toThrow("IPXEASE_DATA_CLASSIFICATION=synthetic-only");
  });

  it("checks the database URL after accepting the exact marker", async () => {
    await expect(
      runSyntheticSeedCommand({
        NODE_ENV: "test",
        IPXEASE_DATA_CLASSIFICATION: "synthetic-only",
      }),
    ).rejects.toThrow("DATABASE_URL");
  });
});

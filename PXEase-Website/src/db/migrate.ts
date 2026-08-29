import { migrate } from "drizzle-orm/postgres-js/migrator";
import { createDatabaseClient } from "./client";

export interface MigrateDatabaseOptions {
  readonly directConnectionString: string;
  readonly migrationsFolder?: string;
}

/** Empty-branch/forward-only migration seam. Requires Neon's direct URL. */
export async function migrateDatabase(options: MigrateDatabaseOptions): Promise<void> {
  const client = createDatabaseClient({
    connectionString: options.directConnectionString,
    mode: "migration",
    applicationName: "ipxease-migration",
  });

  try {
    await migrate(client.db, {
      migrationsFolder: options.migrationsFolder ?? "drizzle",
    });
  } finally {
    await client.close();
  }
}

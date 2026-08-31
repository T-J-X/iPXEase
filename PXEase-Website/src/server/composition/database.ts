import "server-only";

import { createDatabaseClient, type Database, type DatabaseClient } from "@/db/client";
import { env } from "@/env";

let runtimeDatabaseClient: DatabaseClient | undefined;

function requireRuntimeConnectionString(): string {
  const connectionString = env.DATABASE_URL;
  if (!connectionString) {
    throw new Error("Runtime database configuration is unavailable");
  }

  return connectionString;
}

/** One lazily created pool per server process; never evaluated in a client bundle. */
export function getRuntimeDatabaseClient(): DatabaseClient {
  runtimeDatabaseClient ??= createDatabaseClient({
    applicationName: "ipxease-web-runtime",
    connectionString: requireRuntimeConnectionString(),
    mode: "runtime",
  });

  return runtimeDatabaseClient;
}

export function getRuntimeDatabase(): Database {
  return getRuntimeDatabaseClient().db;
}

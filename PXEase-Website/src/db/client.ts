import { drizzle } from "drizzle-orm/postgres-js";
import postgres from "postgres";
import * as schema from "./schema";

export type DatabaseConnectionMode = "runtime" | "migration" | "worker";

export interface CreateDatabaseClientOptions {
  readonly connectionString: string;
  readonly mode: DatabaseConnectionMode;
  readonly applicationName?: string;
}

function bindDatabase(client: ReturnType<typeof postgres>) {
  return drizzle(client, { schema });
}

export type Database = ReturnType<typeof bindDatabase>;

export interface DatabaseClient {
  readonly db: Database;
  readonly sql: ReturnType<typeof postgres>;
  close(): Promise<void>;
}

/**
 * Runtime/worker callers pass Neon's pooled URL; migrations pass the direct URL.
 * Prepared statements are disabled for transaction-pool compatibility.
 */
export function createDatabaseClient(options: CreateDatabaseClientOptions): DatabaseClient {
  const migration = options.mode === "migration";
  const worker = options.mode === "worker";
  const client = postgres(options.connectionString, {
    max: migration ? 1 : worker ? 3 : 5,
    prepare: false,
    connect_timeout: 10,
    idle_timeout: migration ? 5 : 20,
    max_lifetime: migration ? 60 : 60 * 30,
    connection: {
      application_name: options.applicationName ?? `ipxease-${options.mode}`,
      statement_timeout: migration ? 0 : 15_000,
      lock_timeout: migration ? 5_000 : 3_000,
      idle_in_transaction_session_timeout: 10_000,
    },
  });

  return {
    db: bindDatabase(client),
    sql: client,
    close: async () => client.end({ timeout: 5 }),
  };
}

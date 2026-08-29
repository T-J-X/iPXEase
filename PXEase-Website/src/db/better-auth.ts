import { drizzleAdapter } from "better-auth/adapters/drizzle";
import type { Database } from "./client";
import { betterAuthSchemaTables } from "./schema/auth";

export const BETTER_AUTH_SCHEMA_VERSION = "1.7.2" as const;

export const BETTER_AUTH_REQUIRED_PLUGIN_IDS = [
  "organization",
  "two-factor",
  "passkey",
  "oauth-provider",
] as const;

/**
 * IDs must use Better Auth's default opaque-text mode. Do not set global
 * `advanced.database.generateId: "uuid"`: OAuth Provider's assertion replay
 * table supplies a base64url digest as its primary key.
 */
export const betterAuthDatabaseContract = {
  idPolicy: "opaque_text",
  rateLimitStorage: "database",
  usePlural: false,
  provider: "pg",
  timestamps: "timestamptz",
} as const;

export function createBetterAuthDatabaseAdapter(database: Database) {
  return drizzleAdapter(database, {
    provider: "pg",
    schema: betterAuthSchemaTables,
    usePlural: false,
  });
}

export { betterAuthSchemaTables };

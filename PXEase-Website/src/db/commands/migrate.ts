import { migrateDatabase } from "../migrate";
import { pathToFileURL } from "node:url";

export async function runMigrationCommand(
  environment: NodeJS.ProcessEnv = process.env,
): Promise<void> {
  const connectionString = environment.DATABASE_URL;
  if (!connectionString) {
    throw new Error("DATABASE_URL is required for db:migrate");
  }
  await migrateDatabase({ directConnectionString: connectionString });
}

const invokedPath = process.argv[1];
if (invokedPath && import.meta.url === pathToFileURL(invokedPath).href) {
  void runMigrationCommand().catch(() => {
    process.stderr.write("IPXEase database migration failed; no connection details were logged.\n");
    process.exitCode = 1;
  });
}

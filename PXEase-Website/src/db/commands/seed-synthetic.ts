import { createDatabaseClient } from "../client";
import { seedSyntheticDatabase } from "../fixtures/seed";
import { pathToFileURL } from "node:url";

export async function runSyntheticSeedCommand(
  environment: NodeJS.ProcessEnv = process.env,
): Promise<void> {
  if (environment.IPXEASE_DATA_CLASSIFICATION !== "synthetic-only") {
    throw new Error("IPXEASE_DATA_CLASSIFICATION=synthetic-only is required for synthetic seed");
  }
  const connectionString = environment.DATABASE_URL;
  if (!connectionString) {
    throw new Error("DATABASE_URL is required for db:seed:synthetic");
  }

  const client = createDatabaseClient({
    connectionString,
    mode: "migration",
    applicationName: "ipxease-synthetic-seed",
  });
  try {
    const result = await seedSyntheticDatabase(client.db);
    process.stdout.write(`IPXEase synthetic seed ${result.disposition}.\n`);
  } finally {
    await client.close();
  }
}

const invokedPath = process.argv[1];
if (invokedPath && import.meta.url === pathToFileURL(invokedPath).href) {
  void runSyntheticSeedCommand().catch(() => {
    process.stderr.write("IPXEase synthetic seed failed; no connection details were logged.\n");
    process.exitCode = 1;
  });
}

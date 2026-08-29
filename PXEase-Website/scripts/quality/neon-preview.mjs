#!/usr/bin/env node

import { appendFile } from "node:fs/promises";
import { resolve } from "node:path";

import { cleanupPreviewBranch, createPreviewBranch, NeonApiClient } from "./lib/neon-preview.mjs";
import { parseArguments, writeJsonAtomic } from "./lib/core.mjs";

function requiredEnvironment(name) {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is required.`);
  return value;
}

async function exportConnectionUris(pooledUri, directUri) {
  const githubEnvironment = process.env.GITHUB_ENV;
  if (!githubEnvironment) return;
  process.stdout.write(`::add-mask::${pooledUri}\n`);
  process.stdout.write(`::add-mask::${directUri}\n`);
  await appendFile(
    githubEnvironment,
    `DATABASE_URL=${pooledUri}\nDATABASE_URL_UNPOOLED=${directUri}\n`,
    { encoding: "utf8", mode: 0o600 },
  );
}

const args = parseArguments(process.argv.slice(2));
const command = args._[0];
if (!command || !["create", "recreate", "cleanup"].includes(command)) {
  throw new Error(
    "Usage: neon-preview.mjs <create|recreate|cleanup> --pr <number> [--output path]",
  );
}

const client = new NeonApiClient({ apiKey: requiredEnvironment("NEON_API_KEY") });
const projectId = requiredEnvironment("NEON_PROJECT_ID");
const pullRequestNumber = String(args.pr ?? requiredEnvironment("PR_NUMBER"));
let result;

if (command === "cleanup") {
  result = await cleanupPreviewBranch({ client, projectId, pullRequestNumber });
} else {
  const created = await createPreviewBranch({
    client,
    projectId,
    schemaSourceBranchId: requiredEnvironment("NEON_SCHEMA_SOURCE_BRANCH_ID"),
    pullRequestNumber,
    databaseName: requiredEnvironment("NEON_DATABASE_NAME"),
    roleName: requiredEnvironment("NEON_ROLE_NAME"),
    recreate: command === "recreate",
    ttlHours: Number.parseInt(process.env.NEON_PREVIEW_TTL_HOURS ?? "168", 10),
  });
  await exportConnectionUris(created.pooledUri, created.directUri);
  result = created.metadata;
}

if (args.output) await writeJsonAtomic(resolve(String(args.output)), result);
process.stdout.write(
  `Neon preview lifecycle: ${result.branchName} ${result.status ?? "created"}; no connection material was printed.\n`,
);

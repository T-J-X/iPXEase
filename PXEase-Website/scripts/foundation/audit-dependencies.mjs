import { spawnSync } from "node:child_process";

const npmExecutable = process.env.npm_execpath;

if (!npmExecutable) {
  throw new Error("npm_execpath is unavailable; run this check through npm 12.0.2.");
}

const result = spawnSync(process.execPath, [npmExecutable, "audit", "--audit-level=high"], {
  cwd: process.cwd(),
  env: process.env,
  stdio: "inherit",
});

if (result.error) {
  throw result.error;
}

if (result.status !== 0) {
  throw new Error(`Dependency audit failed with exit code ${result.status ?? "unknown"}.`);
}

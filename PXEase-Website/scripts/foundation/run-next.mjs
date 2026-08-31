import { spawnSync } from "node:child_process";
import path from "node:path";

const [command, ...argumentsToForward] = process.argv.slice(2);
const allowedCommands = new Set(["build", "dev", "start"]);

if (!command || !allowedCommands.has(command)) {
  throw new Error(`Unsupported Next.js command: ${command ?? "<missing>"}.`);
}

const nextCli = path.resolve(process.cwd(), "node_modules/next/dist/bin/next");
const result = spawnSync(process.execPath, [nextCli, command, ...argumentsToForward], {
  cwd: process.cwd(),
  env: {
    ...process.env,
    NEXT_TELEMETRY_DISABLED: "1",
  },
  stdio: "inherit",
});

if (result.error) {
  throw result.error;
}

if (result.status !== 0) {
  throw new Error(`Next.js ${command} failed with exit code ${result.status ?? "unknown"}.`);
}

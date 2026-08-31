import { spawnSync } from "node:child_process";
import path from "node:path";

const nextCli = path.resolve(process.cwd(), "node_modules/next/dist/bin/next");
const result = spawnSync(process.execPath, [nextCli, "build", "--webpack"], {
  cwd: process.cwd(),
  env: {
    ...process.env,
    ANALYZE: "true",
    NEXT_TELEMETRY_DISABLED: "1",
  },
  stdio: "inherit",
});

if (result.error) {
  throw result.error;
}

if (result.status !== 0) {
  throw new Error(`Bundle analysis failed with exit code ${result.status ?? "unknown"}.`);
}

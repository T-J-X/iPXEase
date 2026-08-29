import { spawnSync } from "node:child_process";

const npmExecutable = process.env.npm_execpath;
const scripts = process.argv.slice(2);

if (!npmExecutable) {
  throw new Error("npm_execpath is unavailable; run this command through npm 12.0.2.");
}

if (scripts.length === 0) {
  throw new Error("Provide at least one package script to run.");
}

for (const script of scripts) {
  if (!/^[a-z0-9:.-]+$/u.test(script)) {
    throw new Error(`Invalid package script name: ${script}`);
  }

  const result = spawnSync(process.execPath, [npmExecutable, "run", script], {
    cwd: process.cwd(),
    env: process.env,
    stdio: "inherit",
  });

  if (result.error) {
    throw result.error;
  }

  if (result.status !== 0) {
    process.exit(result.status ?? 1);
  }
}

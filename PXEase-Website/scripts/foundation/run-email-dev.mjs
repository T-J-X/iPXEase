import { spawn } from "node:child_process";
import { access, readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import path from "node:path";

const expectedVersion = "6.9.3";

let previewVersion;

try {
  ({ version: previewVersion } = await import("@react-email/ui"));
} catch {
  console.error(
    `@react-email/ui@${expectedVersion} is required. Run npm ci; this command never installs packages.`,
  );
  process.exit(1);
}

if (previewVersion !== expectedVersion) {
  console.error(
    `Expected @react-email/ui@${expectedVersion}, but found ${previewVersion ?? "an unreadable version"}. Run npm ci; this command never installs packages.`,
  );
  process.exit(1);
}

const reactEmailEntry = fileURLToPath(import.meta.resolve("react-email"));
const cliPath = path.join(path.dirname(reactEmailEntry), "cli", "index.mjs");
const cliPackagePath = path.join(path.dirname(reactEmailEntry), "..", "package.json");

let cliVersion;

try {
  ({ version: cliVersion } = JSON.parse(await readFile(cliPackagePath, "utf8")));
  await access(cliPath);
} catch {
  console.error(
    `react-email@${expectedVersion} is required. Run npm ci; this command never installs packages.`,
  );
  process.exit(1);
}

if (cliVersion !== expectedVersion) {
  console.error(
    `Expected react-email@${expectedVersion}, but found ${cliVersion ?? "an unreadable version"}. Run npm ci; this command never installs packages.`,
  );
  process.exit(1);
}

const child = spawn(
  process.execPath,
  [cliPath, "dev", "--dir", "emails", ...process.argv.slice(2)],
  {
    cwd: process.cwd(),
    env: process.env,
    shell: false,
    stdio: ["ignore", "inherit", "inherit"],
  },
);

let requestedSignal;

for (const signal of ["SIGINT", "SIGTERM"]) {
  process.once(signal, () => {
    requestedSignal = signal;
    child.kill(signal);
  });
}

child.once("error", (error) => {
  console.error(`Unable to start the React Email preview: ${error.message}`);
  process.exitCode = 1;
});

child.once("exit", (code, signal) => {
  if (requestedSignal) {
    process.exitCode = 0;
    return;
  }

  if (signal && signal !== "SIGINT" && signal !== "SIGTERM") {
    console.error(`React Email preview stopped after ${signal}.`);
    process.exitCode = 1;
    return;
  }

  process.exitCode = code ?? 0;
});

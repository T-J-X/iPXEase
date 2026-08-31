import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { existsSync } from "node:fs";
import { dirname, resolve } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";

// cspell:words filesOnly vitest

const currentDirectory = dirname(fileURLToPath(import.meta.url));
const repositoryRoot = resolve(currentDirectory, "../../..");
const vitestEntry = resolve(repositoryRoot, "node_modules/vitest/vitest.mjs");
const integrationConfig = resolve(
  repositoryRoot,
  "tests/foundation/config/vitest.integration.config.ts",
);
const tsxProof = resolve(repositoryRoot, "tests/foundation/integration/alias-resolution.test.tsx");
const execFileAsync = promisify(execFile);

void test(
  "direct integration config discovers its TSX proof exactly once",
  { skip: existsSync(vitestEntry) ? false : "Vitest dependency graph is not installed" },
  async () => {
    const { stdout } = await execFileAsync(
      process.execPath,
      [vitestEntry, "list", "--config", integrationConfig, "--filesOnly", "--json"],
      {
        cwd: repositoryRoot,
        encoding: "utf8",
        env: {
          ...process.env,
          VITE_CONFIG_NATIVE_IGNORE_WARNING: "true",
        },
        maxBuffer: 1024 * 1024,
      },
    );
    const discovered = JSON.parse(stdout);

    assert.ok(Array.isArray(discovered));
    assert.equal(
      discovered.filter(
        (entry) => resolve(entry.file) === tsxProof && entry.projectName === "integration",
      ).length,
      1,
    );
  },
);

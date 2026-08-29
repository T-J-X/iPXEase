#!/usr/bin/env node

import { spawnSync } from "node:child_process";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

// cspell:ignore qqqspelingmistakke

const repositoryRoot = resolve(fileURLToPath(new URL("../../", import.meta.url)));

function expectFailure(label, executable, args, expectedOutput, env = {}) {
  const result = spawnSync(executable, args, {
    cwd: repositoryRoot,
    env: { ...process.env, ...env },
    encoding: "utf8",
    timeout: 180_000,
  });
  if (result.error) throw result.error;
  if (result.status === 0) throw new Error(`${label} unexpectedly passed.`);
  const output = `${result.stdout ?? ""}\n${result.stderr ?? ""}`;
  if (!expectedOutput.test(output)) {
    throw new Error(
      `${label} failed for an unexpected reason; its intended finding was not reported.`,
    );
  }
  process.stdout.write(`${label}: expected non-zero exit ${result.status}.\n`);
}

const temporaryRoot = await mkdtemp(join(tmpdir(), "ipxease-w06-package-failure-proof-"));

try {
  const markdownFixture = join(temporaryRoot, "broken.md");
  await writeFile(
    markdownFixture,
    "# Heading\n\n### Skipped level with qqqspelingmistakke.\n",
    "utf8",
  );
  expectFailure(
    "Markdown lint",
    "npx",
    ["--no-install", "markdownlint-cli2", markdownFixture],
    /MD001|heading-increment/,
  );
  expectFailure(
    "Spelling",
    "npx",
    ["--no-install", "cspell", "--no-progress", pathToFileURL(markdownFixture).href],
    /qqqspelingmistakke/,
  );

  expectFailure(
    "Vitest",
    "npx",
    [
      "--no-install",
      "vitest",
      "--config",
      "tests/foundation/config/vitest.config.ts",
      "--project=unit",
      "--run",
      "tests/foundation/unit/intentional-failure.test.ts",
    ],
    /product-failure|intentional-failure/i,
    { IPXEASE_RUN_FAILURE_PROOFS: "1" },
  );

  expectFailure(
    "Playwright overflow",
    "npx",
    [
      "--no-install",
      "playwright",
      "test",
      "--config",
      "tests/foundation/config/playwright.config.ts",
      "--project=chromium-desktop-light",
      "--grep",
      "overflow gate rejects",
    ],
    /overflow gate rejects|Elements escape the viewport/i,
    { IPXEASE_RUN_FAILURE_PROOFS: "1", PW_INFRA_RETRIES: "0" },
  );

  expectFailure(
    "Playwright axe",
    "npx",
    [
      "--no-install",
      "playwright",
      "test",
      "--config",
      "tests/foundation/config/playwright.config.ts",
      "--project=chromium-desktop-light",
      "--grep",
      "axe gate rejects",
    ],
    /axe gate rejects|label/i,
    { IPXEASE_RUN_FAILURE_PROOFS: "1", PW_INFRA_RETRIES: "0" },
  );

  expectFailure(
    "Lighthouse performance budget",
    "npx",
    ["--no-install", "lhci", "autorun", "--config=tests/foundation/config/lighthouserc.cjs"],
    /largest-contentful-paint|categories:performance|assertion/i,
    { LHCI_ROUTES: "/?failure=performance", LHCI_ROUTE_CLASS: "marketing" },
  );

  process.stdout.write(
    "Package-backed intentional-failure fixtures were rejected by every requested gate.\n",
  );
} finally {
  await rm(temporaryRoot, { recursive: true, force: true });
}

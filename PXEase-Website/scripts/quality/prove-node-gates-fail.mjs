#!/usr/bin/env node

import { spawnSync } from "node:child_process";
import { mkdtemp, mkdir, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

// cspell:words AKIA

const repositoryRoot = resolve(fileURLToPath(new URL("../../", import.meta.url)));
const temporaryRoot = await mkdtemp(join(tmpdir(), "ipxease-w06-failure-proof-"));
const proofs = [];

function run(label, command, args, expectedOutput, options = {}) {
  const result = spawnSync(command, args, {
    cwd: repositoryRoot,
    encoding: "utf8",
    timeout: 60_000,
    ...options,
  });
  if (result.error) throw result.error;
  if (result.status === 0) {
    throw new Error(`${label} unexpectedly passed; the gate did not prove its failure path.`);
  }
  const output = `${result.stdout ?? ""}\n${result.stderr ?? ""}`;
  if (!expectedOutput.test(output)) {
    throw new Error(
      `${label} failed for an unexpected reason; its intended finding was not reported.`,
    );
  }
  proofs.push({ label, exitCode: result.status });
}

try {
  const secretDirectory = join(temporaryRoot, "secret");
  await mkdir(secretDirectory);
  const syntheticPattern = ["AKIA", "Q".repeat(16)].join("");
  await writeFile(join(secretDirectory, "fixture.txt"), `${syntheticPattern}\n`, "utf8");
  run(
    "secret scan",
    "node",
    ["scripts/quality/scan-secrets.mjs", "--path", secretDirectory],
    /1 high-confidence finding/,
  );

  const linkDirectory = join(temporaryRoot, "links");
  await mkdir(linkDirectory);
  await writeFile(join(linkDirectory, "README.md"), "[missing](not-present.md)\n", "utf8");
  run(
    "Markdown link check",
    "node",
    ["scripts/quality/check-links.mjs", "--path", linkDirectory],
    /1 failure/,
  );

  const workflowDirectory = join(temporaryRoot, "workflows");
  await mkdir(workflowDirectory);
  await writeFile(
    join(workflowDirectory, "unsafe.yml"),
    "name: Unsafe\non: push\npermissions:\n  contents: write\njobs:\n  test:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@v7\n      - uses: actions/upload-artifact@043fb46d1a93c77aae656e7c1c64a875d1fc6a0a\n",
    "utf8",
  );
  run(
    "workflow policy",
    "node",
    ["scripts/quality/validate-workflows.mjs", "--path", workflowDirectory],
    /artifact upload must require a successful redaction step/,
  );

  const wrongNpmWorkflow = join(workflowDirectory, "wrong-npm.yml");
  await writeFile(
    wrongNpmWorkflow,
    `name: Wrong npm\non: push\npermissions:\n  contents: read\nconcurrency:\n  group: wrong-npm\n  cancel-in-progress: true\nenv:\n  NODE_VERSION: 26.8.1\njobs:\n  test:\n    runs-on: ubuntu-latest\n    timeout-minutes: 5\n    steps:\n      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1\n        with:\n          persist-credentials: false\n      - uses: actions/setup-node@820762786026740c76f36085b0efc47a31fe5020\n        with:\n          node-version: \${{ env.NODE_VERSION }}\n      - run: npm ci\n`,
    "utf8",
  );
  run(
    "workflow npm toolchain",
    "node",
    ["scripts/quality/validate-workflows.mjs", "--path", wrongNpmWorkflow],
    /must pin NPM_VERSION to 12\.0\.2/,
  );

  const latePreviewSecretWorkflow = join(workflowDirectory, "late-preview-secret.yml");
  await writeFile(
    latePreviewSecretWorkflow,
    `name: Late preview secret\non: push\npermissions:\n  contents: read\nconcurrency:\n  group: late-preview-secret\n  cancel-in-progress: true\nenv:\n  NODE_VERSION: 26.8.1\n  NPM_VERSION: 12.0.2\njobs:\n  test:\n    runs-on: ubuntu-latest\n    timeout-minutes: 5\n    steps:\n      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1\n        with:\n          persist-credentials: false\n      - uses: actions/setup-node@820762786026740c76f36085b0efc47a31fe5020\n        with:\n          node-version: \${{ env.NODE_VERSION }}\n      - run: |\n          npm install --global --ignore-scripts "npm@$NPM_VERSION"\n          test "$(npm --version)" = "$NPM_VERSION"\n      - run: npm ci\n      - run: node scripts/quality/neon-preview.mjs create\n        env:\n          NEON_API_KEY: \${{ secrets.NEON_API_KEY }}\n`,
    "utf8",
  );
  run(
    "preview credential ordering",
    "node",
    ["scripts/quality/validate-workflows.mjs", "--path", latePreviewSecretWorkflow],
    /Neon credentials must be consumed before pull-request dependency execution/,
  );

  const reportDirectory = join(temporaryRoot, "reports");
  await mkdir(reportDirectory);
  const credentialedUri = [
    "postgresql://runtime-user:",
    "runtime-password@database.invalid/preview",
  ].join("");
  await writeFile(
    join(reportDirectory, "unsafe.json"),
    JSON.stringify({ value: credentialedUri }),
    "utf8",
  );
  run(
    "report redaction",
    "node",
    ["scripts/quality/verify-report-redaction.mjs", "--path", reportDirectory],
    /secret-pattern:credentialed-uri/,
  );

  const binaryReportDirectory = join(temporaryRoot, "binary-reports");
  await mkdir(binaryReportDirectory);
  await writeFile(join(binaryReportDirectory, "unsafe-trace.zip"), "synthetic trace", "utf8");
  run(
    "report binary policy",
    "node",
    ["scripts/quality/verify-report-redaction.mjs", "--path", binaryReportDirectory],
    /unsafe-diagnostic-binary/,
  );

  const forbiddenReportDirectory = join(temporaryRoot, "forbidden-reports");
  await mkdir(forbiddenReportDirectory);
  await writeFile(
    join(forbiddenReportDirectory, "unsafe.json"),
    JSON.stringify({ requestHeaders: { accept: "application/json" } }),
    "utf8",
  );
  run(
    "report field policy",
    "node",
    ["scripts/quality/verify-report-redaction.mjs", "--path", forbiddenReportDirectory],
    /forbidden-field:\$\.requestHeaders/,
  );

  const routeReport = join(temporaryRoot, "route-report.json");
  await writeFile(
    routeReport,
    JSON.stringify({
      schemaVersion: "1.0",
      commitSha: "0".repeat(40),
      routes: [
        {
          route: "/",
          javascriptGzipBytes: 999_999,
          cssGzipBytes: 999_999,
          fontBytes: 999_999,
          heroMediaBytes: 999_999,
        },
      ],
    }),
    "utf8",
  );
  run(
    "route budgets",
    "node",
    ["scripts/quality/verify-route-budgets.mjs", "--report", routeReport],
    /999999/,
  );

  const auditReport = join(temporaryRoot, "npm-audit.json");
  await writeFile(
    auditReport,
    JSON.stringify({
      metadata: { dependencies: { total: 1 }, vulnerabilities: { high: 1, total: 1 } },
    }),
    "utf8",
  );
  run(
    "SCA threshold",
    "node",
    [
      "scripts/quality/run-sca.mjs",
      "--input",
      auditReport,
      "--output",
      join(temporaryRoot, "sca-normalized.json"),
    ],
    /1 high/,
  );

  const failedAuditReport = join(temporaryRoot, "npm-audit-error.json");
  await writeFile(
    failedAuditReport,
    JSON.stringify({ error: { code: "REGISTRY_UNAVAILABLE" } }),
    "utf8",
  );
  run(
    "SCA scanner failure",
    "node",
    [
      "scripts/quality/run-sca.mjs",
      "--input",
      failedAuditReport,
      "--output",
      join(temporaryRoot, "sca-error-normalized.json"),
    ],
    /no SCA result was accepted/,
  );

  const invalidSbom = join(temporaryRoot, "invalid-sbom.json");
  await writeFile(
    invalidSbom,
    JSON.stringify({ bomFormat: "SPDX", specVersion: "1.6", components: [] }),
    "utf8",
  );
  run(
    "SBOM structure",
    "node",
    ["scripts/quality/verify-sbom.mjs", "--sbom", invalidSbom],
    /bomFormat must be CycloneDX|no components/,
  );

  const failingTest = join(temporaryRoot, "intentional.test.mjs");
  await writeFile(
    failingTest,
    'import assert from "node:assert/strict"; import { test } from "node:test"; test("intentional", () => assert.equal(1, 2));\n',
    "utf8",
  );
  run("test runner", "node", ["--test", failingTest], /ERR_ASSERTION|1 !== 2/);

  process.stdout.write(
    `Intentional failure proofs: ${proofs.length} gate(s) rejected bad fixtures as required.\n`,
  );
  for (const proof of proofs)
    process.stdout.write(`${proof.label}: expected non-zero exit ${proof.exitCode}\n`);
} finally {
  await rm(temporaryRoot, { recursive: true, force: true });
}

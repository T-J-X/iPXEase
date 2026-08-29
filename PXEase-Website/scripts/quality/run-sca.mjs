#!/usr/bin/env node

import { spawnSync } from "node:child_process";
import { resolve } from "node:path";

import { parseArguments, readJson, writeJsonAtomic } from "./lib/core.mjs";

const args = parseArguments(process.argv.slice(2));
const output = resolve(String(args.output ?? "/tmp/ipxease-quality/security/npm-audit.json"));
let audit;

if (args.input) {
  audit = await readJson(resolve(String(args.input)));
} else {
  const execution = spawnSync("npm", ["audit", "--json"], {
    cwd: resolve(String(args.path ?? ".")),
    encoding: "utf8",
    maxBuffer: 20 * 1024 * 1024,
    timeout: 120_000,
  });
  if (execution.error) throw execution.error;
  if (execution.signal) throw new Error(`npm audit was terminated by ${execution.signal}.`);
  if (execution.status !== 0 && execution.status !== 1) {
    throw new Error(`npm audit exited with unsupported status ${execution.status}.`);
  }
  try {
    audit = JSON.parse(execution.stdout);
  } catch {
    throw new Error("npm audit did not return valid JSON; no SCA result was accepted.");
  }
}

if (audit?.error)
  throw new Error("npm audit returned an error payload; no SCA result was accepted.");
const vulnerabilities = audit?.metadata?.vulnerabilities;
if (!vulnerabilities || typeof vulnerabilities !== "object") {
  throw new Error("npm audit omitted vulnerability metadata; no SCA result was accepted.");
}
const counts = Object.fromEntries(
  ["critical", "high", "moderate", "low", "info", "total"].map((severity) => {
    const count = Number(vulnerabilities[severity] ?? 0);
    if (!Number.isSafeInteger(count) || count < 0) {
      throw new Error(`npm audit returned an invalid ${severity} vulnerability count.`);
    }
    return [severity, count];
  }),
);
const findings = Object.entries(audit.vulnerabilities ?? {})
  .map(([packageName, vulnerability]) => ({
    packageName,
    severity: String(vulnerability.severity ?? "unknown"),
    direct: Boolean(vulnerability.isDirect),
    vulnerableRange: String(vulnerability.range ?? "unknown"),
    fixAvailable: Boolean(vulnerability.fixAvailable),
  }))
  .toSorted((left, right) => left.packageName.localeCompare(right.packageName));
const normalized = {
  schemaVersion: "1.0",
  scanner: "npm-audit",
  dependencyCounts: audit.metadata?.dependencies ?? {},
  vulnerabilities: counts,
  findings,
};
await writeJsonAtomic(output, normalized);

const blocking = counts.critical + counts.high;
process.stdout.write(
  `SCA: ${counts.critical} critical, ${counts.high} high, ${counts.moderate} moderate, ${counts.low} low.\n`,
);
if (blocking > 0) process.exitCode = 1;

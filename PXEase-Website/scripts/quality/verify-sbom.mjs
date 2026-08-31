#!/usr/bin/env node

import { resolve } from "node:path";

import { detectSecrets, parseArguments, readJson, writeJsonAtomic } from "./lib/core.mjs";

const args = parseArguments(process.argv.slice(2));
const sbomPath = resolve(String(args.sbom ?? args._[0] ?? ""));
if (!args.sbom && !args._[0]) throw new Error("Usage: verify-sbom.mjs --sbom <bom.cdx.json>");
const sbom = await readJson(sbomPath);

const failures = [];
const warnings = [];
if (sbom.bomFormat !== "CycloneDX") failures.push("bomFormat must be CycloneDX.");
if (typeof sbom.specVersion !== "string") failures.push("specVersion is missing.");
if (!Array.isArray(sbom.components) || sbom.components.length === 0) {
  failures.push("SBOM has no components.");
}

const packageUrls = new Set();
for (const component of sbom.components ?? []) {
  if (!component.name || !component.version)
    failures.push("A component is missing name or version.");
  if (!component.purl) warnings.push(`${component.name ?? "unknown"}: package URL missing.`);
  else if (packageUrls.has(component.purl))
    failures.push(`${component.name}: duplicate package URL.`);
  else packageUrls.add(component.purl);
  if (!component.licenses?.length)
    warnings.push(`${component.name ?? "unknown"}: licence metadata missing.`);
}

for (const secret of detectSecrets(JSON.stringify(sbom), { allowPlaceholders: false })) {
  failures.push(`SBOM contains a ${secret.kind} pattern (${secret.fingerprint}).`);
}

const result = {
  schemaVersion: "1.0",
  bomFormat: sbom.bomFormat,
  specVersion: sbom.specVersion,
  components: sbom.components?.length ?? 0,
  failures: [...new Set(failures)].toSorted(),
  warnings: [...new Set(warnings)].toSorted(),
};
if (args.output) await writeJsonAtomic(resolve(String(args.output)), result);
process.stdout.write(
  `SBOM: ${result.components} component(s), ${result.failures.length} failure(s), ${result.warnings.length} metadata warning(s).\n`,
);
for (const failure of result.failures) process.stdout.write(`${failure}\n`);
if (result.failures.length > 0) process.exitCode = 1;

#!/usr/bin/env node

import { readdir, readFile, stat } from "node:fs/promises";
import { extname, resolve } from "node:path";

import {
  detectSecrets,
  parseArguments,
  repositoryRelative,
  sourceDate,
  writeJsonAtomic,
} from "./lib/core.mjs";

const ignoredDirectories = new Set([
  ".git",
  ".next",
  ".quality-reports",
  "coverage",
  "dist",
  "node_modules",
  "playwright-report",
  "test-results",
]);
const binaryExtensions = new Set([
  ".avif",
  ".gif",
  ".gz",
  ".ico",
  ".jpeg",
  ".jpg",
  ".pdf",
  ".png",
  ".tar",
  ".webp",
  ".woff",
  ".woff2",
  ".zip",
]);

async function collectFiles(target) {
  const details = await stat(target);
  if (details.isFile()) return [target];
  if (!details.isDirectory()) return [];

  const files = [];
  for (const entry of await readdir(target, { withFileTypes: true })) {
    if (entry.isSymbolicLink()) continue;
    if (entry.isDirectory() && ignoredDirectories.has(entry.name)) continue;
    const child = resolve(target, entry.name);
    if (entry.isDirectory()) files.push(...(await collectFiles(child)));
    else if (entry.isFile() && !binaryExtensions.has(extname(entry.name).toLowerCase()))
      files.push(child);
  }
  return files;
}

const args = parseArguments(process.argv.slice(2));
const target = resolve(String(args.path ?? "."));
const output = args.output ? resolve(String(args.output)) : undefined;
const findings = [];
let filesScanned = 0;

for (const filePath of (await collectFiles(target)).toSorted()) {
  const details = await stat(filePath);
  if (details.size > 1_500_000) continue;
  const content = await readFile(filePath, "utf8");
  if (content.includes("\u0000")) continue;
  filesScanned += 1;

  for (const finding of detectSecrets(content, {
    allowPlaceholders: !args["strict-placeholders"],
  })) {
    findings.push({
      file: repositoryRelative(target, filePath) || filePath.split("/").at(-1),
      ...finding,
    });
  }
}

const sortedFindings = findings.toSorted((left, right) =>
  `${left.file}:${String(left.line).padStart(8, "0")}:${left.kind}`.localeCompare(
    `${right.file}:${String(right.line).padStart(8, "0")}:${right.kind}`,
  ),
);

const report = {
  schemaVersion: "1.0",
  generatedAt: sourceDate(),
  scanner: "ipxease-static-secret-patterns",
  scope: repositoryRelative(process.cwd(), target) || ".",
  filesScanned,
  findings: sortedFindings,
};

if (output) await writeJsonAtomic(output, report);
process.stdout.write(
  `Secret scan: ${filesScanned} text files, ${findings.length} high-confidence finding(s).\n`,
);
if (findings.length > 0) {
  for (const finding of sortedFindings) {
    process.stdout.write(
      `${finding.file}:${finding.line} ${finding.kind} (${finding.fingerprint})\n`,
    );
  }
  process.exitCode = 1;
}

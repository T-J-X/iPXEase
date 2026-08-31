#!/usr/bin/env node

import { readdir, readFile, stat } from "node:fs/promises";
import { extname, resolve } from "node:path";

import { detectSecrets, parseArguments, repositoryRelative, writeJsonAtomic } from "./lib/core.mjs";

const forbiddenKeys =
  /^(?:accessToken|apiKey|authorization|clientSecret|connectionUri|cookie|databaseUrl|licenseKey|rawBody|rawPayload|recoveryCode|refreshToken|requestHeaders|resetToken|sessionToken|webhookSecret)$/i;
const allowedVisualEvidenceExtensions = new Set([
  ".avif",
  ".gif",
  ".jpeg",
  ".jpg",
  ".png",
  ".webp",
]);
const prohibitedDiagnosticExtensions = new Set([".trace", ".webm", ".zip"]);

async function collectFiles(target) {
  const details = await stat(target);
  if (details.isFile()) return [target];
  const files = [];
  for (const entry of await readdir(target, { withFileTypes: true })) {
    const child = resolve(target, entry.name);
    if (entry.isDirectory()) files.push(...(await collectFiles(child)));
    else if (entry.isFile()) files.push(child);
  }
  return files;
}

function findForbiddenKeys(value, path = "$") {
  const findings = [];
  if (Array.isArray(value)) {
    value.forEach((child, index) =>
      findings.push(...findForbiddenKeys(child, `${path}[${index}]`)),
    );
  } else if (value && typeof value === "object") {
    for (const [key, child] of Object.entries(value)) {
      if (forbiddenKeys.test(key)) findings.push(`${path}.${key}`);
      findings.push(...findForbiddenKeys(child, `${path}.${key}`));
    }
  }
  return findings;
}

const args = parseArguments(process.argv.slice(2));
const target = resolve(String(args.path ?? args._[0] ?? "/tmp/ipxease-quality"));
const output = args.output ? resolve(String(args.output)) : undefined;
const failures = [];
const files = (await collectFiles(target)).toSorted();

for (const filePath of files) {
  const extension = extname(filePath).toLowerCase();
  if (prohibitedDiagnosticExtensions.has(extension)) {
    failures.push({
      file: repositoryRelative(target, filePath),
      issue: "unsafe-diagnostic-binary",
    });
    continue;
  }
  if (allowedVisualEvidenceExtensions.has(extension)) continue;

  const content = await readFile(filePath, "utf8");
  if (content.includes("\u0000")) {
    failures.push({
      file: repositoryRelative(target, filePath),
      issue: "unexpected-binary-content",
    });
    continue;
  }
  for (const finding of detectSecrets(content, { allowPlaceholders: false })) {
    failures.push({
      file: repositoryRelative(target, filePath),
      issue: `secret-pattern:${finding.kind}`,
      fingerprint: finding.fingerprint,
    });
  }

  if (filePath.endsWith(".json")) {
    try {
      const parsed = JSON.parse(content);
      for (const keyPath of findForbiddenKeys(parsed)) {
        failures.push({
          file: repositoryRelative(target, filePath),
          issue: `forbidden-field:${keyPath}`,
        });
      }
    } catch {
      failures.push({ file: repositoryRelative(target, filePath), issue: "invalid-json" });
    }
  }
}

const sortedFailures = failures.toSorted((left, right) =>
  `${left.file}:${left.issue}`.localeCompare(`${right.file}:${right.issue}`),
);
if (output)
  await writeJsonAtomic(output, {
    schemaVersion: "1.0",
    filesChecked: files.length,
    failures: sortedFailures,
  });
process.stdout.write(`Report redaction: ${files.length} file(s), ${failures.length} failure(s).\n`);
for (const failure of sortedFailures) process.stdout.write(`${failure.file}: ${failure.issue}\n`);
if (failures.length > 0) process.exitCode = 1;

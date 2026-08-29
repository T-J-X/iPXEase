#!/usr/bin/env node

import { readdir, readFile, stat } from "node:fs/promises";
import { dirname, extname, resolve } from "node:path";

import { parseArguments, repositoryRelative, writeJsonAtomic } from "./lib/core.mjs";

async function collectMarkdown(target) {
  const details = await stat(target);
  if (details.isFile()) return extname(target).toLowerCase() === ".md" ? [target] : [];
  const files = [];
  for (const entry of await readdir(target, { withFileTypes: true })) {
    if (entry.name === ".git" || entry.name === "node_modules") continue;
    const child = resolve(target, entry.name);
    if (entry.isDirectory()) files.push(...(await collectMarkdown(child)));
    else if (entry.isFile() && extname(entry.name).toLowerCase() === ".md") files.push(child);
  }
  return files;
}

function headingSlugs(markdown) {
  const counts = new Map();
  const slugs = new Set();
  for (const line of markdown.split(/\r?\n/)) {
    const match = /^(?: {0,3})(#{1,6})\s+(.+?)\s*#*\s*$/.exec(line);
    if (!match) continue;
    const base = match[2]
      .toLowerCase()
      .replace(/<[^>]+>/g, "")
      .replace(/[`*_~]/g, "")
      .replace(/[^\p{L}\p{N}\s-]/gu, "")
      .trim()
      .replace(/\s+/g, "-")
      .replace(/-+/g, "-");
    const count = counts.get(base) ?? 0;
    counts.set(base, count + 1);
    slugs.add(count === 0 ? base : `${base}-${count}`);
  }
  return slugs;
}

const args = parseArguments(process.argv.slice(2));
const root = resolve(String(args.path ?? "."));
const output = args.output ? resolve(String(args.output)) : undefined;
const failures = [];
let linksChecked = 0;

for (const filePath of (await collectMarkdown(root)).toSorted()) {
  const markdown = await readFile(filePath, "utf8");
  const expression = /!?\[[^\]]*\]\((<[^>]+>|[^\s)]+)(?:\s+["'][^"']*["'])?\)/g;
  for (const match of markdown.matchAll(expression)) {
    let target = match[1].replace(/^<|>$/g, "");
    if (/^(?:https?:|mailto:|tel:)/i.test(target)) continue;
    linksChecked += 1;

    const [rawPath, rawFragment] = target.split("#", 2);
    if (!rawPath && rawFragment) {
      const slugs = headingSlugs(markdown);
      if (!slugs.has(decodeURIComponent(rawFragment).toLowerCase())) {
        failures.push({
          file: repositoryRelative(root, filePath),
          target,
          reason: "missing-anchor",
        });
      }
      continue;
    }

    try {
      target = decodeURIComponent(rawPath);
    } catch {
      failures.push({
        file: repositoryRelative(root, filePath),
        target,
        reason: "invalid-encoding",
      });
      continue;
    }

    const resolvedTarget = resolve(dirname(filePath), target);
    try {
      const targetDetails = await stat(resolvedTarget);
      if (!targetDetails.isFile() && !targetDetails.isDirectory())
        throw new Error("unsupported target");
      if (
        rawFragment &&
        targetDetails.isFile() &&
        extname(resolvedTarget).toLowerCase() === ".md"
      ) {
        const targetMarkdown = await readFile(resolvedTarget, "utf8");
        if (!headingSlugs(targetMarkdown).has(decodeURIComponent(rawFragment).toLowerCase())) {
          failures.push({
            file: repositoryRelative(root, filePath),
            target: match[1],
            reason: "missing-anchor",
          });
        }
      }
    } catch {
      failures.push({
        file: repositoryRelative(root, filePath),
        target: match[1],
        reason: "missing-target",
      });
    }
  }
}

const sortedFailures = failures.toSorted((left, right) =>
  `${left.file}:${left.target}`.localeCompare(`${right.file}:${right.target}`),
);
if (output) {
  await writeJsonAtomic(output, {
    schemaVersion: "1.0",
    filesChecked: (await collectMarkdown(root)).length,
    linksChecked,
    failures: sortedFailures,
  });
}
process.stdout.write(`Markdown links: ${linksChecked} checked, ${failures.length} failure(s).\n`);
for (const failure of sortedFailures) {
  process.stdout.write(`${failure.file}: ${failure.target} (${failure.reason})\n`);
}
if (failures.length > 0) process.exitCode = 1;

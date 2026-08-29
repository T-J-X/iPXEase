#!/usr/bin/env node

import { spawnSync } from "node:child_process";
import { readdir, readFile, stat } from "node:fs/promises";
import { extname, resolve } from "node:path";

import { parseArguments, repositoryRelative, writeJsonAtomic } from "./lib/core.mjs";

async function workflowFiles(target) {
  const details = await stat(target);
  if (details.isFile()) return [target];
  const files = [];
  for (const entry of await readdir(target, { withFileTypes: true })) {
    const child = resolve(target, entry.name);
    if (entry.isDirectory()) files.push(...(await workflowFiles(child)));
    else if ([".yaml", ".yml"].includes(extname(entry.name).toLowerCase())) files.push(child);
  }
  return files;
}

function syntaxFailure(filePath) {
  const ruby = spawnSync(
    "ruby",
    ["-e", 'require "yaml"; YAML.parse_file(ARGV.fetch(0))', filePath],
    { encoding: "utf8", timeout: 10_000 },
  );
  if (ruby.error?.code === "ENOENT")
    return "Ruby YAML parser unavailable (actionlint remains required at integration).";
  if (ruby.status !== 0) return "YAML syntax parse failed.";
  return undefined;
}

function indentOf(line) {
  return line.length - line.trimStart().length;
}

function blockAfter(lines, startIndex) {
  const indentation = indentOf(lines[startIndex]);
  const block = [];
  for (let index = startIndex + 1; index < lines.length; index += 1) {
    if (lines[index].trim() && indentOf(lines[index]) <= indentation) break;
    block.push(lines[index]);
  }
  return block;
}

function stepBlock(lines, startIndex) {
  const indentation = indentOf(lines[startIndex]);
  const block = [];
  for (let index = startIndex + 1; index < lines.length; index += 1) {
    if (!lines[index].trim()) {
      block.push(lines[index]);
      continue;
    }
    const childIndentation = indentOf(lines[index]);
    if (childIndentation < indentation) break;
    if (childIndentation === indentation && /^\s*-\s+/.test(lines[index])) break;
    block.push(lines[index]);
  }
  return block;
}

function completeStepBlock(lines, lineIndex) {
  let startIndex = lineIndex;
  const lineIndentation = indentOf(lines[lineIndex]);
  while (startIndex > 0) {
    if (/^\s*-\s+/.test(lines[startIndex]) && indentOf(lines[startIndex]) <= lineIndentation) break;
    startIndex -= 1;
  }

  const indentation = indentOf(lines[startIndex]);
  const block = [lines[startIndex]];
  for (let index = startIndex + 1; index < lines.length; index += 1) {
    if (/^\s*-\s+/.test(lines[index]) && indentOf(lines[index]) === indentation) break;
    if (lines[index].trim() && indentOf(lines[index]) < indentation) break;
    block.push(lines[index]);
  }
  return block;
}

function inspectWorkflow(content) {
  const failures = [];
  const lines = content.split(/\r?\n/);

  if (!/^permissions:\s*$/m.test(content)) {
    failures.push("Missing explicit top-level permissions block.");
  }
  if (!/^concurrency:\s*$/m.test(content) || !/^\s+cancel-in-progress:\s*true\s*$/m.test(content)) {
    failures.push("Concurrency with cancel-in-progress: true is required.");
  }
  if (/secrets:\s*inherit/.test(content)) failures.push("secrets: inherit is prohibited.");
  if (/persist-credentials:\s*true/.test(content))
    failures.push("Checkout credentials may not persist.");
  if (/actions\/setup-node@/.test(content) && !/^\s+NODE_VERSION:\s*26\.8\.1\s*$/m.test(content)) {
    failures.push("setup-node workflows must pin NODE_VERSION to 26.8.1.");
  }
  if (/\bnpm ci\b/.test(content) && !/^\s+NPM_VERSION:\s*12\.0\.2\s*$/m.test(content)) {
    failures.push("npm install workflows must pin NPM_VERSION to 12.0.2.");
  }
  const pullRequestInstallIndex = content.search(/\brun:\s*npm ci\b/);
  const neonCredentialIndex = content.indexOf("NEON_API_KEY:");
  if (pullRequestInstallIndex >= 0 && neonCredentialIndex >= 0) {
    if (neonCredentialIndex > pullRequestInstallIndex) {
      failures.push("Neon credentials must be consumed before pull-request dependency execution.");
    }
    const artifactUploadIndex = content.indexOf("uses: actions/upload-artifact@");
    if (artifactUploadIndex < 0 || artifactUploadIndex > pullRequestInstallIndex) {
      failures.push(
        "Preview metadata must be redacted and retained before pull-request execution.",
      );
    }
  }

  const untrustedRunContexts = [
    "github.event.pull_request.title",
    "github.event.pull_request.body",
    "github.event.pull_request.head.ref",
    "github.event.issue.title",
    "github.event.comment.body",
  ];
  for (const context of untrustedRunContexts) {
    if (
      content.includes("run: ${{ " + context) ||
      content.match(new RegExp(`run:[\\s\\S]{0,300}\\$\\{\\{\\s*${context.replaceAll(".", "\\.")}`))
    ) {
      failures.push(`Untrusted context ${context} must not be interpolated into run commands.`);
    }
  }

  for (const [index, line] of lines.entries()) {
    const usesMatch = /^\s*-?\s*uses:\s*([^\s#]+)(?:\s+#.*)?$/.exec(line);
    if (usesMatch) {
      const action = usesMatch[1].replace(/^['"]|['"]$/g, "");
      if (!action.startsWith("./") && !/@[0-9a-f]{40}$/.test(action)) {
        failures.push(`Line ${index + 1}: action must be pinned to a full commit SHA (${action}).`);
      }
      if (action.startsWith("actions/checkout@")) {
        const block = stepBlock(lines, index).join("\n");
        if (!/persist-credentials:\s*false/.test(block)) {
          failures.push(`Line ${index + 1}: checkout must set persist-credentials: false.`);
        }
      }
      if (action.startsWith("actions/upload-artifact@")) {
        const block = completeStepBlock(lines, index).join("\n");
        if (
          !/if:\s*\$\{\{\s*always\(\)\s*&&\s*steps\.[A-Za-z0-9_-]+\.outcome\s*==\s*'success'\s*\}\}/.test(
            block,
          )
        ) {
          failures.push(
            `Line ${index + 1}: artifact upload must require a successful redaction step.`,
          );
        }
      }
    }

    if (/^permissions:\s*$/.test(line.trim())) {
      for (const permissionLine of blockAfter(lines, index)) {
        const match = /^\s+([a-z-]+):\s*([^\s#]+)/.exec(permissionLine);
        if (match && !["read", "none"].includes(match[2])) {
          failures.push(
            `Line ${index + 1}: write permission ${match[1]}:${match[2]} is not allowed.`,
          );
        }
      }
    }
  }

  const jobsStart = lines.findIndex((line) => line === "jobs:");
  if (jobsStart < 0) failures.push("Workflow has no jobs block.");
  else {
    for (let index = jobsStart + 1; index < lines.length; index += 1) {
      const jobMatch = /^  ([A-Za-z0-9_-]+):\s*$/.exec(lines[index]);
      if (!jobMatch) continue;
      const block = blockAfter(lines, index).join("\n");
      const reusableJob = /^\s{4}uses:/m.test(block);
      if (!reusableJob && !/^\s{4}timeout-minutes:\s*[0-9]+\s*$/m.test(block)) {
        failures.push(`Job ${jobMatch[1]} must declare timeout-minutes.`);
      }
      if (/\bnpm ci\b/.test(block)) {
        if (!/npm install --global --ignore-scripts ["']npm@\$NPM_VERSION["']/.test(block)) {
          failures.push(`Job ${jobMatch[1]} must bootstrap the exact locked npm before npm ci.`);
        }
        if (!/test ["']\$\(npm --version\)["'] = ["']\$NPM_VERSION["']/.test(block)) {
          failures.push(`Job ${jobMatch[1]} must assert the active npm version before npm ci.`);
        }
      }
    }
  }

  if (/pull_request_target:/.test(content)) {
    if (/github\.event\.pull_request\.head/.test(content)) {
      failures.push(
        "pull_request_target workflows must not reference or check out pull-request head code.",
      );
    }
    if (!/ref:\s*\$\{\{\s*github\.event\.pull_request\.base\.sha\s*\}\}/.test(content)) {
      failures.push("pull_request_target checkout must pin the trusted base SHA.");
    }
  }

  return [...new Set(failures)].toSorted();
}

const args = parseArguments(process.argv.slice(2));
const target = resolve(String(args.path ?? ".github/workflows"));
const output = args.output ? resolve(String(args.output)) : undefined;
const failures = [];
let syntaxParserAvailable = true;
const files = (await workflowFiles(target)).toSorted();

for (const filePath of files) {
  const syntax = syntaxFailure(filePath);
  if (syntax?.startsWith("Ruby YAML parser unavailable")) syntaxParserAvailable = false;
  else if (syntax) failures.push({ file: repositoryRelative(target, filePath), issue: syntax });

  const content = await readFile(filePath, "utf8");
  for (const issue of inspectWorkflow(content)) {
    failures.push({ file: repositoryRelative(target, filePath), issue });
  }
}

const sortedFailures = failures.toSorted((left, right) =>
  `${left.file}:${left.issue}`.localeCompare(`${right.file}:${right.issue}`),
);
const report = {
  schemaVersion: "1.0",
  filesChecked: files.length,
  syntaxParser: syntaxParserAvailable ? "ruby-psych" : "pending-actionlint",
  failures: sortedFailures,
};
if (output) await writeJsonAtomic(output, report);

process.stdout.write(
  `Workflow validation: ${files.length} file(s), ${failures.length} failure(s).\n`,
);
if (!syntaxParserAvailable)
  process.stdout.write("Workflow syntax parser unavailable; actionlint is still required at F1.\n");
for (const failure of sortedFailures) process.stdout.write(`${failure.file}: ${failure.issue}\n`);
if (failures.length > 0) process.exitCode = 1;

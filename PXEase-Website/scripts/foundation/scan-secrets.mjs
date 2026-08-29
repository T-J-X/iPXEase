import { lstat, readdir, readFile } from "node:fs/promises";
import path from "node:path";

const requestedTarget = process.argv[2] ?? ".";
const target = path.resolve(process.cwd(), requestedTarget);
const ignoredDirectories = new Set([
  ".git",
  ".artifacts",
  ".next",
  "coverage",
  "node_modules",
  "playwright-report",
  "test-results",
]);

const patterns = [
  {
    name: "private key",
    expression: new RegExp(["-----BEGIN ", "(?:EC |OPENSSH |RSA )?PRIVATE KEY-----"].join(""), "g"),
  },
  {
    name: "AWS access key",
    expression: new RegExp(["AK", "IA[0-9A-Z]{16}"].join(""), "g"),
  },
  {
    name: "GitHub token",
    // cspell:disable-next-line -- Deliberate token-family character class.
    expression: new RegExp(["gh", "[pousr]_[A-Za-z0-9]{36,255}"].join(""), "g"),
  },
  {
    name: "Slack token",
    // cspell:disable-next-line -- Deliberate token-family character class.
    expression: new RegExp(["xo", "x[baprs]-[A-Za-z0-9-]{20,}"].join(""), "g"),
  },
  {
    name: "JWT",
    expression: new RegExp(
      ["eyJ", "[A-Za-z0-9_-]{10,}\\.eyJ[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}"].join(""),
      "g",
    ),
  },
];

async function collectFiles(entryPath) {
  const metadata = await lstat(entryPath);

  if (metadata.isSymbolicLink()) {
    return [];
  }

  if (metadata.isFile()) {
    return [entryPath];
  }

  if (!metadata.isDirectory()) {
    return [];
  }

  const entries = await readdir(entryPath, { withFileTypes: true });
  const files = [];

  for (const entry of entries) {
    if (entry.isDirectory() && ignoredDirectories.has(entry.name) && entryPath === target) {
      continue;
    }

    files.push(...(await collectFiles(path.join(entryPath, entry.name))));
  }

  return files;
}

const files = await collectFiles(target);
const findings = [];
let scannedFiles = 0;

for (const file of files) {
  const contents = await readFile(file);

  if (contents.includes(0)) {
    continue;
  }

  const text = contents.toString("utf8");
  scannedFiles += 1;

  for (const pattern of patterns) {
    pattern.expression.lastIndex = 0;

    if (pattern.expression.test(text)) {
      findings.push(`${pattern.name}: ${path.relative(process.cwd(), file)}`);
    }
  }
}

if (findings.length > 0) {
  throw new Error(`Potential secrets found:\n${findings.join("\n")}`);
}

console.log(`Secret scan passed for ${scannedFiles} text files under ${requestedTarget}.`);

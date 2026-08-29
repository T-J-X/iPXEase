import { createHash } from "node:crypto";
import { mkdir, readFile, rename, stat, writeFile } from "node:fs/promises";
import { dirname, relative, resolve } from "node:path";

// cspell:words AKIA bxox pousr sendgrid

export const secretDetectors = [
  { name: "private-key", expression: /-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----/g },
  { name: "aws-access-key", expression: /\bAKIA[0-9A-Z]{16}\b/g },
  { name: "github-token", expression: /\bgh[pousr]_[A-Za-z0-9]{36,255}\b/g },
  { name: "anthropic-key", expression: /\bsk-ant-[A-Za-z0-9_-]{48,}\b/g },
  { name: "openai-key", expression: /\bsk-[A-Za-z0-9_-]{32,}\b/g },
  { name: "slack-token", expression: /\bxox[bps]-[A-Za-z0-9-]{24,}\b/g },
  { name: "sendgrid-key", expression: /\bSG\.[A-Za-z0-9_-]{22}\.[A-Za-z0-9_-]{43}\b/g },
  {
    name: "credentialed-uri",
    expression:
      /\b(?:postgres(?:ql)?|mysql|mongodb(?:\+srv)?|redis):\/\/[^\s:/@]+:[^\s/@]+@[^\s]+/gi,
  },
  {
    name: "assigned-secret",
    expression:
      /\b(?:api[_-]?key|client[_-]?secret|database[_-]?url|jwt[_-]?secret|password|private[_-]?key)\b\s*[:=]\s*["']([^"'\n]{16,})["']/gi,
  },
];

const placeholderMarkers = [
  "change_me",
  "example",
  "placeholder",
  "synthetic",
  "test.invalid",
  "your-",
  "<token>",
  "${{",
  "process.env",
];

export function isPlaceholderContext(line) {
  const normalized = line.toLowerCase();
  return placeholderMarkers.some((marker) => normalized.includes(marker));
}

export function detectSecrets(text, { allowPlaceholders = true } = {}) {
  const findings = [];
  const lines = text.split(/\r?\n/);

  for (const [lineIndex, line] of lines.entries()) {
    for (const detector of secretDetectors) {
      const expression = new RegExp(detector.expression.source, detector.expression.flags);
      for (const match of line.matchAll(expression)) {
        const matchedValue = match[0];
        if (allowPlaceholders && isPlaceholderContext(matchedValue)) continue;
        findings.push({
          kind: detector.name,
          line: lineIndex + 1,
          fingerprint: createHash("sha256").update(matchedValue).digest("hex").slice(0, 16),
        });
      }
    }
  }

  return findings;
}

export function redactText(text) {
  let redacted = text;
  for (const detector of secretDetectors) {
    redacted = redacted.replace(
      new RegExp(detector.expression.source, detector.expression.flags),
      `[REDACTED:${detector.name}]`,
    );
  }
  return redacted;
}

export function stableValue(value) {
  if (Array.isArray(value)) return value.map(stableValue);
  if (value && typeof value === "object") {
    return Object.fromEntries(
      Object.entries(value)
        .toSorted(([left], [right]) => left.localeCompare(right))
        .map(([key, child]) => [key, stableValue(child)]),
    );
  }
  return value;
}

export function stableJson(value) {
  return `${JSON.stringify(stableValue(value), null, 2)}\n`;
}

export async function writeJsonAtomic(filePath, value) {
  const absolutePath = resolve(filePath);
  const temporaryPath = `${absolutePath}.tmp-${process.pid}`;
  await mkdir(dirname(absolutePath), { recursive: true });
  await writeFile(temporaryPath, stableJson(value), { encoding: "utf8", mode: 0o600 });
  await rename(temporaryPath, absolutePath);
}

export function parseArguments(argv) {
  const parsed = { _: [] };
  for (let index = 0; index < argv.length; index += 1) {
    const token = argv[index];
    if (!token.startsWith("--")) {
      parsed._.push(token);
      continue;
    }

    const [rawKey, inlineValue] = token.slice(2).split("=", 2);
    if (inlineValue !== undefined) {
      parsed[rawKey] = inlineValue;
      continue;
    }

    const next = argv[index + 1];
    if (next && !next.startsWith("--")) {
      parsed[rawKey] = next;
      index += 1;
    } else {
      parsed[rawKey] = true;
    }
  }
  return parsed;
}

export async function readJson(filePath) {
  return JSON.parse(await readFile(filePath, "utf8"));
}

export async function isRegularFile(filePath) {
  try {
    return (await stat(filePath)).isFile();
  } catch {
    return false;
  }
}

export function repositoryRelative(root, filePath) {
  return relative(resolve(root), resolve(filePath)).split("\\").join("/");
}

export function sourceDate() {
  if (!process.env.SOURCE_DATE_EPOCH) return undefined;
  const seconds = Number.parseInt(process.env.SOURCE_DATE_EPOCH, 10);
  if (!Number.isSafeInteger(seconds) || seconds < 0) {
    throw new Error("SOURCE_DATE_EPOCH must be a non-negative integer.");
  }
  return new Date(seconds * 1_000).toISOString();
}

#!/usr/bin/env node

import { createHash } from "node:crypto";
import { spawnSync } from "node:child_process";
import { chmod, mkdtemp, readdir, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { extname, join, resolve } from "node:path";

const version = "1.7.12";
const artifacts = {
  "darwin-arm64": {
    archive: `actionlint_${version}_darwin_arm64.tar.gz`,
    sha256: "aba9ced2dee8d27fecca3dc7feb1a7f9a52caefa1eb46f3271ea66b6e0e6953f",
  },
  "darwin-x64": {
    archive: `actionlint_${version}_darwin_amd64.tar.gz`,
    sha256: "5b44c3bc2255115c9b69e30efc0fecdf498fdb63c5d58e17084fd5f16324c644",
  },
  "linux-arm64": {
    archive: `actionlint_${version}_linux_arm64.tar.gz`,
    sha256: "325e971b6ba9bfa504672e29be93c24981eeb1c07576d730e9f7c8805afff0c6",
  },
  "linux-x64": {
    archive: `actionlint_${version}_linux_amd64.tar.gz`,
    sha256: "8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8",
  },
};

const target = artifacts[`${process.platform}-${process.arch}`];
if (!target)
  throw new Error(`actionlint ${version} is not locked for ${process.platform}-${process.arch}.`);

async function defaultWorkflowFiles() {
  const directory = resolve(".github/workflows");
  return (await readdir(directory, { withFileTypes: true }))
    .filter(
      (entry) => entry.isFile() && [".yaml", ".yml"].includes(extname(entry.name).toLowerCase()),
    )
    .map((entry) => join(directory, entry.name))
    .toSorted();
}

const temporaryRoot = await mkdtemp(join(tmpdir(), "ipxease-actionlint-"));
try {
  const url = `https://github.com/rhysd/actionlint/releases/download/v${version}/${target.archive}`;
  const response = await fetch(url, { redirect: "follow", signal: AbortSignal.timeout(30_000) });
  if (!response.ok) throw new Error(`actionlint download failed with HTTP ${response.status}.`);
  const archiveBytes = Buffer.from(await response.arrayBuffer());
  if (archiveBytes.byteLength > 50 * 1024 * 1024)
    throw new Error("actionlint archive exceeded the size limit.");
  const actualHash = createHash("sha256").update(archiveBytes).digest("hex");
  if (actualHash !== target.sha256)
    throw new Error("actionlint archive checksum did not match the official release.");

  const archivePath = join(temporaryRoot, target.archive);
  await writeFile(archivePath, archiveBytes, { mode: 0o600 });
  const extraction = spawnSync("tar", ["-xzf", archivePath, "-C", temporaryRoot], {
    encoding: "utf8",
    timeout: 30_000,
  });
  if (extraction.error) throw extraction.error;
  if (extraction.status !== 0)
    throw new Error("Could not extract the verified actionlint archive.");

  const executable = join(temporaryRoot, "actionlint");
  await chmod(executable, 0o700);
  const lintArguments =
    process.argv.length > 2 ? process.argv.slice(2) : await defaultWorkflowFiles();
  const lint = spawnSync(executable, lintArguments, { stdio: "inherit", timeout: 60_000 });
  if (lint.error) throw lint.error;
  if (lint.signal) throw new Error(`actionlint was terminated by ${lint.signal}.`);
  process.exitCode = lint.status ?? 1;
} finally {
  await rm(temporaryRoot, { force: true, recursive: true });
}

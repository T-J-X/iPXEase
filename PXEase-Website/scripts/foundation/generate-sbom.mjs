import { mkdir, writeFile } from "node:fs/promises";
import path from "node:path";
import { spawnSync } from "node:child_process";

const outputDirectory = path.resolve(process.cwd(), ".artifacts");
const outputFile = path.join(outputDirectory, "sbom.cdx.json");
const npmExecutable = process.env.npm_execpath;

if (!npmExecutable) {
  throw new Error("npm_execpath is unavailable; run this check through npm 12.0.2.");
}

await mkdir(outputDirectory, { recursive: true });

const result = spawnSync(
  process.execPath,
  [
    npmExecutable,
    "sbom",
    "--package-lock-only",
    "--sbom-format=cyclonedx",
    "--sbom-type=application",
  ],
  {
    cwd: process.cwd(),
    encoding: "utf8",
    env: process.env,
    maxBuffer: 64 * 1024 * 1024,
  },
);

if (result.error) {
  throw result.error;
}

if (result.status !== 0) {
  throw new Error(
    `SBOM generation failed with exit code ${result.status ?? "unknown"}: ${result.stderr.trim()}`,
  );
}

const sbom = JSON.parse(result.stdout);

if (
  sbom.bomFormat !== "CycloneDX" ||
  sbom.specVersion !== "1.5" ||
  !Array.isArray(sbom.components) ||
  sbom.components.length === 0 ||
  !Array.isArray(sbom.dependencies) ||
  sbom.dependencies.length === 0
) {
  throw new Error("Generated output is not a populated CycloneDX 1.5 SBOM.");
}

if (!sbom.metadata?.tools?.some((tool) => tool.name === "cli" && tool.version === "12.0.2")) {
  throw new Error("Generated SBOM is not bound to npm 12.0.2.");
}

delete sbom.serialNumber;
if (sbom.metadata && typeof sbom.metadata === "object") {
  delete sbom.metadata.timestamp;
}

await writeFile(outputFile, `${JSON.stringify(sbom, null, 2)}\n`, "utf8");

if (!Array.isArray(sbom.components) || sbom.components.length === 0) {
  throw new Error("Generated SBOM contains no components.");
}

console.log(`Generated reproducible CycloneDX SBOM with ${sbom.components.length} components.`);

import { readdir, readFile, stat } from "node:fs/promises";
import path from "node:path";

const buildDirectory = path.resolve(process.cwd(), ".next");
const manifestPath = path.join(buildDirectory, "server/app-paths-manifest.json");

async function collectJavaScript(entryPath) {
  const metadata = await stat(entryPath);

  if (metadata.isFile()) {
    return entryPath.endsWith(".js") ? [entryPath] : [];
  }

  const entries = await readdir(entryPath);
  const nested = await Promise.all(
    entries.map((entry) => collectJavaScript(path.join(entryPath, entry))),
  );
  return nested.flat();
}

const manifest = JSON.parse(await readFile(manifestPath, "utf8"));
const manifestKeys = Object.keys(manifest);

if (!manifestKeys.some((key) => key.includes("foundation-smoke"))) {
  throw new Error("The private foundation smoke route is absent from the build manifest.");
}

if (manifestKeys.includes("/page")) {
  throw new Error("W01 must not emit the W08-owned root page.");
}

const files = await collectJavaScript(buildDirectory);
let totalBytes = 0;

for (const file of files) {
  const contents = await readFile(file, "utf8");
  totalBytes += Buffer.byteLength(contents);

  if (/ScrollTrigger|\bgsap(?:\.min)?\b/u.test(contents)) {
    throw new Error(`Unexpected GSAP code found in ${path.relative(process.cwd(), file)}.`);
  }
}

console.log(
  `Foundation bundle passed: ${files.length} JavaScript files, ${totalBytes} bytes, no GSAP.`,
);

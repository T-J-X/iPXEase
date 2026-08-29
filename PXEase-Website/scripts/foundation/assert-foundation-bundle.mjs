import { readdir, readFile, stat } from "node:fs/promises";
import path from "node:path";

const projectDirectory = process.cwd();
const buildDirectory = path.resolve(projectDirectory, ".next");
const serverAppDirectory = path.join(buildDirectory, "server/app");
const appPathsManifestPath = path.join(buildDirectory, "server/app-paths-manifest.json");
const appRoutesManifestPath = path.join(buildDirectory, "app-path-routes-manifest.json");
const buildManifestPath = path.join(buildDirectory, "build-manifest.json");
const sourceDirectory = path.join(projectDirectory, "src");

const approvedSourcePaths = Object.freeze({
  gsapBoundary: "src/components/motion/gsap.client.ts",
  homeRoute: "src/app/(marketing)/(home)/page.tsx",
  loader: "src/components/motion/BootSignalLoader.tsx",
  motionClient: "src/components/motion/BootSignalMotionClient.tsx",
  narrative: "src/components/motion/BootSignalNarrative.tsx",
});

const gsapPackageSpecifiers = new Set(["@gsap/react", "gsap", "gsap/ScrollTrigger"]);
const gsapBundlePattern = /ScrollTrigger|\bgsap(?:\.min)?\b/u;

function isGsapPackageSpecifier(specifier) {
  return (
    specifier === "@gsap/react" ||
    specifier.startsWith("@gsap/react/") ||
    specifier === "gsap" ||
    specifier.startsWith("gsap/")
  );
}

function toProjectPath(filePath) {
  return path.relative(projectDirectory, filePath).split(path.sep).join("/");
}

async function readJson(filePath) {
  return JSON.parse(await readFile(filePath, "utf8"));
}

async function collectFiles(entryPath, predicate = () => true) {
  const metadata = await stat(entryPath);

  if (metadata.isFile()) {
    return predicate(entryPath) ? [entryPath] : [];
  }

  const entries = await readdir(entryPath);
  const nested = await Promise.all(
    entries.map((entry) => collectFiles(path.join(entryPath, entry), predicate)),
  );
  return nested.flat();
}

function collectStrings(value) {
  if (typeof value === "string") {
    return [value];
  }

  if (Array.isArray(value)) {
    return value.flatMap(collectStrings);
  }

  if (value && typeof value === "object") {
    return Object.values(value).flatMap(collectStrings);
  }

  return [];
}

function normalizeClientChunk(chunk, source) {
  if (typeof chunk !== "string") {
    throw new Error(`${source} contains a non-string client chunk.`);
  }

  const normalized = chunk
    .replace(/^\/_next\//u, "")
    .replace(/^_next\//u, "")
    .replace(/^\//u, "");

  if (!normalized.startsWith("static/chunks/") || !normalized.endsWith(".js")) {
    throw new Error(`${source} contains an unclassifiable client chunk: ${chunk}`);
  }

  return normalized;
}

function parseClientReferenceManifest(contents, filePath) {
  const marker = "globalThis.__RSC_MANIFEST[";
  const assignmentLine = contents
    .split("\n")
    .find((line) => line.startsWith(marker) && line.includes(" = "));

  if (!assignmentLine) {
    throw new Error(`Unable to classify ${toProjectPath(filePath)}.`);
  }

  const assignmentIndex = assignmentLine.indexOf(" = ");
  const routeExpression = assignmentLine.slice(marker.length, assignmentIndex).trim();

  if (!routeExpression.endsWith("]")) {
    throw new Error(`Unable to read the route identity in ${toProjectPath(filePath)}.`);
  }

  const route = JSON.parse(routeExpression.slice(0, -1));
  const payload = assignmentLine
    .slice(assignmentIndex + 3)
    .trim()
    .replace(/;$/u, "");

  return { route, manifest: JSON.parse(payload) };
}

function isProductionSource(filePath) {
  const projectPath = toProjectPath(filePath);
  return (
    /\.[cm]?[jt]sx?$/u.test(projectPath) &&
    !projectPath.endsWith(".d.ts") &&
    !projectPath.includes("/__fixtures__/") &&
    !projectPath.includes("/__tests__/") &&
    !/\.(?:spec|test)\.[cm]?[jt]sx?$/u.test(projectPath)
  );
}

function parseImports(source) {
  const imports = [];

  const patterns = [
    {
      kind: "dynamic",
      pattern: /\bimport\s*\(\s*(["'])([^"']+)\1\s*\)/gu,
    },
    {
      kind: "static",
      pattern: /\bimport\s+(?!\()(?:type\s+)?(?:[^;]*?\s+from\s+)?(["'])([^"']+)\1/gu,
    },
    {
      kind: "require",
      pattern: /\brequire\s*\(\s*(["'])([^"']+)\1\s*\)/gu,
    },
  ];

  for (const { kind, pattern } of patterns) {
    for (const match of source.matchAll(pattern)) {
      imports.push({ kind, specifier: match[2] });
    }
  }

  return imports;
}

async function assertApprovedBootSignalSourceBoundary() {
  const sourceFiles = await collectFiles(sourceDirectory, isProductionSource);
  const imports = [];
  const sourceByPath = new Map();

  for (const filePath of sourceFiles) {
    const projectPath = toProjectPath(filePath);
    const source = await readFile(filePath, "utf8");
    sourceByPath.set(projectPath, source);

    for (const entry of parseImports(source)) {
      imports.push({ file: projectPath, ...entry });
    }
  }

  for (const requiredPath of Object.values(approvedSourcePaths)) {
    if (!sourceByPath.has(requiredPath)) {
      throw new Error(`The approved Boot Signal source is absent: ${requiredPath}`);
    }
  }

  for (const clientPath of [
    approvedSourcePaths.gsapBoundary,
    approvedSourcePaths.loader,
    approvedSourcePaths.motionClient,
  ]) {
    if (!sourceByPath.get(clientPath)?.startsWith('"use client";')) {
      throw new Error(`The approved client boundary is missing from ${clientPath}.`);
    }
  }

  const packageImports = imports.filter((entry) => isGsapPackageSpecifier(entry.specifier));
  const expectedPackageImports = [...gsapPackageSpecifiers].toSorted((left, right) =>
    left.localeCompare(right),
  );

  if (
    packageImports.length !== expectedPackageImports.length ||
    packageImports.some(
      (entry) => entry.file !== approvedSourcePaths.gsapBoundary || entry.kind !== "static",
    ) ||
    packageImports
      .map((entry) => entry.specifier)
      .toSorted((left, right) => left.localeCompare(right))
      .some((specifier, index) => specifier !== expectedPackageImports[index])
  ) {
    throw new Error(
      `GSAP package imports must be the three reviewed imports in ${approvedSourcePaths.gsapBoundary}.`,
    );
  }

  const gsapBoundaryConsumers = imports.filter((entry) => entry.specifier.endsWith("gsap.client"));
  if (
    gsapBoundaryConsumers.length !== 1 ||
    gsapBoundaryConsumers[0]?.file !== approvedSourcePaths.motionClient ||
    gsapBoundaryConsumers[0]?.kind !== "static" ||
    gsapBoundaryConsumers[0]?.specifier !== "./gsap.client"
  ) {
    throw new Error(
      `${approvedSourcePaths.gsapBoundary} must be statically consumed only by the approved motion client.`,
    );
  }

  const motionClientConsumers = imports.filter((entry) =>
    entry.specifier.endsWith("BootSignalMotionClient"),
  );
  if (
    motionClientConsumers.length !== 1 ||
    motionClientConsumers[0]?.file !== approvedSourcePaths.loader ||
    motionClientConsumers[0]?.kind !== "dynamic" ||
    motionClientConsumers[0]?.specifier !== "./BootSignalMotionClient"
  ) {
    throw new Error(
      `${approvedSourcePaths.motionClient} must be reachable only through the loader's literal dynamic import.`,
    );
  }

  const loaderConsumers = imports.filter((entry) => entry.specifier.endsWith("BootSignalLoader"));
  if (
    loaderConsumers.length !== 1 ||
    loaderConsumers[0]?.file !== approvedSourcePaths.narrative ||
    loaderConsumers[0]?.kind !== "static" ||
    loaderConsumers[0]?.specifier !== "./BootSignalLoader"
  ) {
    throw new Error(
      `${approvedSourcePaths.loader} must be consumed only by the Boot Signal narrative.`,
    );
  }

  const narrativeConsumers = imports.filter((entry) =>
    entry.specifier.endsWith("components/motion/BootSignalNarrative"),
  );
  if (
    narrativeConsumers.length !== 1 ||
    narrativeConsumers[0]?.file !== approvedSourcePaths.homeRoute ||
    narrativeConsumers[0]?.kind !== "static" ||
    narrativeConsumers[0]?.specifier !== "@/components/motion/BootSignalNarrative"
  ) {
    throw new Error("The Boot Signal narrative must be consumed only by the Home route.");
  }
}

async function getJavaScriptMetadata(files) {
  const metadata = new Map();
  let totalBytes = 0;

  for (const filePath of files) {
    const contents = await readFile(filePath, "utf8");
    const bytes = Buffer.byteLength(contents);
    totalBytes += bytes;
    metadata.set(toProjectPath(filePath), {
      bytes,
      containsGsap: gsapBundlePattern.test(contents),
    });
  }

  return { metadata, totalBytes };
}

async function assertIntegratedBundle({
  appRoutes,
  homeRouteKey,
  manifestKeys,
  files,
  metadata,
  totalBytes,
}) {
  await assertApprovedBootSignalSourceBoundary();

  if (!manifestKeys.includes(homeRouteKey) || appRoutes[homeRouteKey] !== "/") {
    throw new Error("Integrated mode requires /page to resolve to the public Home route.");
  }

  const buildManifest = await readJson(buildManifestPath);
  const globalInitialChunks = new Set(
    [
      ...collectStrings(buildManifest.polyfillFiles),
      ...collectStrings(buildManifest.rootMainFiles),
      ...collectStrings(buildManifest.rootMainFilesTree),
      ...collectStrings(buildManifest.pages?.["/_app"]),
    ].map((chunk) => normalizeClientChunk(chunk, "the global build manifest")),
  );

  const clientManifestFiles = await collectFiles(serverAppDirectory, (filePath) =>
    filePath.endsWith("_client-reference-manifest.js"),
  );
  const routeRecords = new Map();

  for (const filePath of clientManifestFiles) {
    const { route, manifest } = parseClientReferenceManifest(
      await readFile(filePath, "utf8"),
      filePath,
    );

    if (!route.endsWith("/page")) {
      continue;
    }

    if (routeRecords.has(route)) {
      throw new Error(`Duplicate client-reference manifest for ${route}.`);
    }

    const routeInitialChunks = new Set(globalInitialChunks);
    for (const chunk of collectStrings(manifest.entryJSFiles)) {
      routeInitialChunks.add(normalizeClientChunk(chunk, `${route}'s client-reference manifest`));
    }

    for (const [moduleName, clientModule] of Object.entries(manifest.clientModules ?? {})) {
      if (clientModule.async === false) {
        for (const chunk of collectStrings(clientModule.chunks).filter((entry) =>
          entry.endsWith(".js"),
        )) {
          const normalized = normalizeClientChunk(chunk, `${route}'s client module ${moduleName}`);
          if (!routeInitialChunks.has(normalized)) {
            throw new Error(
              `${route}'s synchronous client module is absent from its initial entry set: ${normalized}`,
            );
          }
        }
      }
    }

    routeRecords.set(route, {
      publicRoute: appRoutes[route] ?? route,
      initialChunks: routeInitialChunks,
    });
  }

  for (const pageRoute of manifestKeys.filter((route) => route.endsWith("/page"))) {
    if (!routeRecords.has(pageRoute)) {
      throw new Error(`Missing client-reference manifest for ${pageRoute}.`);
    }
  }

  const gsapFiles = files.filter((filePath) => metadata.get(toProjectPath(filePath))?.containsGsap);
  const gsapChunks = new Set();

  for (const filePath of gsapFiles) {
    const buildPath = path.relative(buildDirectory, filePath).split(path.sep).join("/");
    if (!buildPath.startsWith("static/chunks/")) {
      throw new Error(`Unclassifiable GSAP code found in ${toProjectPath(filePath)}.`);
    }
    gsapChunks.add(buildPath);
  }

  if (gsapChunks.size === 0) {
    throw new Error("Integrated mode requires the approved lazy Home Boot Signal enhancement.");
  }

  for (const [route, record] of routeRecords) {
    for (const chunk of record.initialChunks) {
      const chunkMetadata = metadata.get(`.next/${chunk}`);
      if (!chunkMetadata) {
        throw new Error(`${route} references a missing initial chunk: ${chunk}`);
      }
      if (chunkMetadata.containsGsap) {
        throw new Error(
          `GSAP is present in the initial bundle for ${record.publicRoute}: ${chunk}`,
        );
      }
    }
  }

  const loadableManifestFiles = await collectFiles(serverAppDirectory, (filePath) =>
    filePath.endsWith("/react-loadable-manifest.json"),
  );
  const loadableEntries = [];

  for (const filePath of loadableManifestFiles) {
    const route = `/${path
      .relative(serverAppDirectory, path.dirname(filePath))
      .split(path.sep)
      .join("/")}`;
    const loadableManifest = await readJson(filePath);

    for (const [id, entry] of Object.entries(loadableManifest)) {
      const chunks = new Set(
        collectStrings(entry.files).map((chunk) =>
          normalizeClientChunk(chunk, `${route}'s loadable entry ${id}`),
        ),
      );
      loadableEntries.push({ route, id, chunks });
    }
  }

  const approvedEntries = loadableEntries.filter((entry) =>
    [...entry.chunks].some((chunk) => gsapChunks.has(chunk)),
  );

  if (approvedEntries.length !== 1 || approvedEntries[0]?.route !== homeRouteKey) {
    throw new Error("GSAP chunks must map to exactly one Home route loadable entry.");
  }

  const approvedEntry = approvedEntries[0];
  if (
    approvedEntry.chunks.size !== gsapChunks.size ||
    [...approvedEntry.chunks].some((chunk) => !gsapChunks.has(chunk))
  ) {
    throw new Error("The GSAP chunk set must exactly match the approved Home loadable entry.");
  }

  for (const chunk of gsapChunks) {
    const references = loadableEntries.filter((entry) => entry.chunks.has(chunk));
    if (references.length !== 1 || references[0] !== approvedEntry) {
      throw new Error(
        `The GSAP chunk is reachable outside the approved Home enhancement: ${chunk}`,
      );
    }
  }

  const routeReports = [...routeRecords.values()]
    .map((record) => ({
      publicRoute: record.publicRoute,
      chunks: [...record.initialChunks].toSorted((left, right) => left.localeCompare(right)),
      bytes: [...record.initialChunks].reduce(
        (sum, chunk) => sum + (metadata.get(`.next/${chunk}`)?.bytes ?? 0),
        0,
      ),
    }))
    .toSorted((left, right) => left.publicRoute.localeCompare(right.publicRoute));

  console.log(`Integrated bundle passed: ${files.length} JavaScript files, ${totalBytes} bytes.`);
  for (const route of routeReports) {
    console.log(
      `Initial route ${route.publicRoute}: ${route.chunks.length} chunks, ${route.bytes} bytes (${route.chunks.join(", ")}).`,
    );
  }
  for (const chunk of [...gsapChunks].toSorted((left, right) => left.localeCompare(right))) {
    console.log(
      `Lazy Home Boot Signal ${approvedEntry.id}: ${chunk}, ${metadata.get(`.next/${chunk}`)?.bytes ?? 0} bytes.`,
    );
  }
}

const manifest = await readJson(appPathsManifestPath);
const manifestKeys = Object.keys(manifest);
const appRoutes = await readJson(appRoutesManifestPath);
const homeRouteKeys = Object.entries(appRoutes)
  .filter(([route, publicRoute]) => route.endsWith("/page") && publicRoute === "/")
  .map(([route]) => route);

if (homeRouteKeys.length > 1) {
  throw new Error(`Multiple app routes resolve to Home: ${homeRouteKeys.join(", ")}`);
}

if (!manifestKeys.includes("/foundation-smoke/page")) {
  throw new Error("The private foundation smoke route is absent from the build manifest.");
}

const files = await collectFiles(buildDirectory, (filePath) => filePath.endsWith(".js"));
const { metadata, totalBytes } = await getJavaScriptMetadata(files);

if (homeRouteKeys.length === 0) {
  const unexpectedGsap = files.find(
    (filePath) => metadata.get(toProjectPath(filePath))?.containsGsap,
  );
  if (unexpectedGsap) {
    throw new Error(`Unexpected GSAP code found in ${toProjectPath(unexpectedGsap)}.`);
  }

  console.log(
    `Foundation bundle passed: ${files.length} JavaScript files, ${totalBytes} bytes, no root page and no GSAP.`,
  );
} else {
  await assertIntegratedBundle({
    appRoutes,
    homeRouteKey: homeRouteKeys[0],
    manifestKeys,
    files,
    metadata,
    totalBytes,
  });
}

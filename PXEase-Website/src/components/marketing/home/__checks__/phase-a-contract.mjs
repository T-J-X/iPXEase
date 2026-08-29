import { readFileSync } from "node:fs";
import { resolve } from "node:path";

// cspell:ignore describedby

const workspaceRoot = process.cwd();
const homeRoot = resolve(workspaceRoot, "src/components/marketing/home");
const routeRoot = resolve(workspaceRoot, "src/app/(marketing)/(home)");

const sourcePaths = {
  aperture: resolve(homeRoot, "HomeBootSignalAperture.tsx"),
  composer: resolve(homeRoot, "compose-home-page-model.ts"),
  error: resolve(routeRoot, "error.tsx"),
  errorRecovery: resolve(homeRoot, "HomeErrorRecovery.tsx"),
  hero: resolve(homeRoot, "HomeHero.tsx"),
  loading: resolve(routeRoot, "loading.tsx"),
  model: resolve(homeRoot, "home-page-model.ts"),
  page: resolve(routeRoot, "page.tsx"),
  presentation: resolve(homeRoot, "HomePage.tsx"),
  preview: resolve(homeRoot, "HomeProductPreview.tsx"),
  releaseAction: resolve(homeRoot, "HomeReleaseAction.tsx"),
  sections: resolve(homeRoot, "HomeSections.tsx"),
  styles: resolve(homeRoot, "home.module.css"),
};

const sources = Object.fromEntries(
  Object.entries(sourcePaths).map(([name, path]) => [name, readFileSync(path, "utf8")]),
);

const failures = [];

function requireMatch(name, source, pattern, message) {
  if (!pattern.test(source)) {
    failures.push(`${name}: ${message}`);
  }
}

function rejectMatch(name, source, pattern, message) {
  if (pattern.test(source)) {
    failures.push(`${name}: ${message}`);
  }
}

for (const canonicalImport of [
  "@/content/claims",
  "@/content/home",
  "@/content/media",
  "@/content/pricing",
  "@/content/product",
  "@/content/releases",
  "@/content/routes",
  "@/content/workflow",
]) {
  requireMatch(
    "composer",
    sources.composer,
    new RegExp(`from ["']${canonicalImport}["']`),
    `missing direct production import from ${canonicalImport}`,
  );
}

for (const canonicalImport of [
  "@/components/brand/IPXEaseMark",
  "@/components/brand/PacketLabel",
  "@/components/brand/TopologyTrace",
  "@/components/ui/Container",
  "@/components/ui/StatusLabel",
]) {
  requireMatch(
    "hero",
    sources.hero,
    new RegExp(`from ["']${canonicalImport}["']`),
    `missing direct production import from ${canonicalImport}`,
  );
}

requireMatch(
  "release action",
  sources.releaseAction,
  /from ["']@\/components\/ui\/LinkButton["']/,
  "missing the canonical W04 LinkButton import",
);
requireMatch(
  "release action",
  sources.releaseAction,
  /action\.disabled \|\| !action\.href[\s\S]*<LinkButton[\s\S]*disabled[\s\S]*<LinkButton[\s\S]*href=\{action\.href\}/,
  "release actions must render explicit disabled and enabled LinkButton branches",
);

rejectMatch(
  "error",
  sources.error,
  /from ["']@\/content\//,
  "the eager client error boundary must not pull the content graph into initial JavaScript",
);
requireMatch(
  "error",
  sources.error,
  /import\(["']@\/components\/marketing\/home\/HomeErrorRecovery["']\)/,
  "the canonical recovery view must load only when the error boundary renders",
);
for (const canonicalImport of ["@/content/home", "@/content/routes"]) {
  requireMatch(
    "error recovery",
    sources.errorRecovery,
    new RegExp(`from ["']${canonicalImport}["']`),
    `missing canonical recovery import from ${canonicalImport}`,
  );
}

requireMatch(
  "page",
  sources.page,
  /from ["']@\/components\/motion\/BootSignalNarrative["']/,
  "missing the canonical W11 Boot Signal import",
);
requireMatch(
  "page",
  sources.page,
  /from ["']@\/content\/seo["']/,
  "missing the canonical W03 metadata import",
);
requireMatch(
  "page",
  sources.page,
  /getRouteMetadata\("\/"\)/,
  "missing the W03 home metadata hook",
);
for (const bootSignalProp of [
  "eyebrow",
  "productMedia",
  "productMediaCaption",
  "signalAperture",
  "stages",
  "summary",
  "title",
]) {
  requireMatch(
    "page",
    sources.page,
    new RegExp(`${bootSignalProp}=`),
    `missing W11 Boot Signal prop ${bootSignalProp}`,
  );
}
requireMatch(
  "presentation",
  sources.presentation,
  /bootSignal:\s*ReactNode/,
  "missing the stable server-composed Boot Signal slot",
);
requireMatch(
  "presentation",
  sources.presentation,
  /<main[\s\S]*id="main-content"[\s\S]*<HomeHero/,
  "missing the home main landmark or hero composition",
);
requireMatch(
  "hero",
  sources.hero,
  /<h1[\s\S]*releaseTruth[\s\S]*primaryAction/,
  "first viewport must include its heading, release truth, and primary action",
);
requireMatch(
  "preview",
  sources.preview,
  /<figure[\s\S]*aria-describedby[\s\S]*<figcaption/,
  "product preview needs a semantic figure and meaningful description",
);
requireMatch(
  "model",
  sources.model,
  /model\.preview\.label !== "Product preview"/,
  "conceptual media must enforce the exact Product preview label",
);
requireMatch(
  "model",
  sources.model,
  /available release requires verified artifact evidence/,
  "available releases must require artifact evidence",
);

const serverProductionTsx = [
  sources.page,
  sources.loading,
  sources.aperture,
  sources.hero,
  sources.presentation,
  sources.preview,
  sources.releaseAction,
  sources.sections,
].join("\n");
const productionTsx = [serverProductionTsx, sources.error, sources.errorRecovery].join("\n");
const allProductionSource = [productionTsx, sources.composer, sources.model, sources.styles].join(
  "\n",
);

rejectMatch(
  "server presentation",
  serverProductionTsx,
  /^["']use client["'];/m,
  "the public home presentation must stay server-first",
);
rejectMatch(
  "production graph",
  allProductionSource,
  /__fixtures__|__mocks__/,
  "test doubles must not enter the production graph",
);
rejectMatch(
  "production graph",
  allProductionSource,
  /\bgsap\b|@gsap\/react/i,
  "W08 must not add GSAP to the baseline bundle",
);
rejectMatch(
  "rendered links",
  productionTsx,
  /href\s*=\s*["']\/download/i,
  "the route must not hard-code an unverified download",
);
rejectMatch(
  "rendered copy",
  productionTsx,
  /trusted by|testimonial|five[- ]star|thousands of customers/i,
  "the route must not hard-code unverified social proof",
);
rejectMatch("styles", sources.styles, /transition\s*:\s*all\b/i, "transition: all is prohibited");
rejectMatch(
  "styles",
  sources.styles,
  /position\s*:\s*(?:fixed|sticky)\b/i,
  "baseline content must not pin on any viewport",
);

for (const requiredStyleContract of [
  /@media \(min-width: 48rem\)/,
  /@media \(min-width: 64rem\)/,
  /@media \(min-width: 90rem\)/,
  /@media \(max-width: 30rem\)/,
  /@media \(prefers-reduced-motion: reduce\)/,
  /@media \(prefers-contrast: more\)/,
  /@media \(forced-colors: active\)/,
  /overflow:\s*clip/,
]) {
  requireMatch(
    "styles",
    sources.styles,
    requiredStyleContract,
    `missing responsive or accessibility contract ${requiredStyleContract}`,
  );
}

const usedStyleNames = new Set(
  [...productionTsx.matchAll(/styles\.([A-Za-z][A-Za-z0-9]*)/g)].map((match) => match[1]),
);
const declaredStyleNames = new Set(
  [...sources.styles.matchAll(/^\s*\.([A-Za-z][A-Za-z0-9]*)/gm)].map((match) => match[1]),
);

for (const styleName of [...usedStyleNames].toSorted()) {
  if (!declaredStyleNames.has(styleName)) {
    failures.push(`styles: .${styleName} is used but not declared`);
  }
}

if (failures.length > 0) {
  process.stderr.write(
    `W08 Phase A contract check failed (${failures.length}):\n${failures
      .map((failure) => `- ${failure}`)
      .join("\n")}\n`,
  );
  process.exitCode = 1;
} else {
  process.stdout.write(
    `W08 Phase A contract check passed (${Object.keys(sourcePaths).length} production files, ${usedStyleNames.size} style hooks).\n`,
  );
}

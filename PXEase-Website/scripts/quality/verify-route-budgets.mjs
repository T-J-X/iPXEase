#!/usr/bin/env node

import { resolve } from "node:path";

import { parseArguments, readJson, writeJsonAtomic } from "./lib/core.mjs";

const args = parseArguments(process.argv.slice(2));
const reportPath = resolve(String(args.report ?? args._[0] ?? ""));
const budgetsPath = resolve(String(args.budgets ?? "tests/foundation/config/quality-budgets.json"));
if (!args.report && !args._[0])
  throw new Error("Usage: verify-route-budgets.mjs --report <route-report.json>");

const report = await readJson(reportPath);
const budgets = await readJson(budgetsPath);
if (
  report.schemaVersion !== "1.0" ||
  !/^[0-9a-f]{40}$/.test(report.commitSha ?? "") ||
  !Array.isArray(report.routes)
) {
  throw new Error("Route report does not match the required schemaVersion 1.0 contract.");
}
if (report.routes.length === 0) {
  throw new Error("Route report must contain at least one measured route.");
}

const failures = [];
const warnings = [];
const seenRoutes = new Set();
for (const route of report.routes.toSorted((left, right) =>
  String(left?.route ?? "").localeCompare(String(right?.route ?? "")),
)) {
  if (
    typeof route?.route !== "string" ||
    !route.route.startsWith("/") ||
    seenRoutes.has(route.route)
  ) {
    failures.push({
      route: String(route?.route ?? "<missing>"),
      metric: "schema",
      actual: null,
      budget: null,
    });
    continue;
  }
  seenRoutes.add(route.route);
  const values = [
    route.javascriptGzipBytes,
    route.cssGzipBytes,
    route.fontBytes,
    route.heroMediaBytes,
  ];
  if (values.some((value) => !Number.isSafeInteger(value) || value < 0)) {
    failures.push({ route: route.route, metric: "schema", actual: null, budget: null });
    continue;
  }

  if (route.javascriptGzipBytes > budgets.resources.publicInitialJavaScriptHardReviewBytes) {
    failures.push({
      route: route.route,
      metric: "javascriptGzipBytes",
      actual: route.javascriptGzipBytes,
      budget: budgets.resources.publicInitialJavaScriptHardReviewBytes,
    });
  } else if (route.javascriptGzipBytes > budgets.resources.publicInitialJavaScriptGzipBytes) {
    warnings.push({
      route: route.route,
      metric: "javascriptGzipBytes",
      actual: route.javascriptGzipBytes,
      budget: budgets.resources.publicInitialJavaScriptGzipBytes,
    });
  }

  for (const [metric, budget] of [
    ["cssGzipBytes", budgets.resources.routeCssGzipBytes],
    ["fontBytes", budgets.resources.criticalFontsBytes],
    ["heroMediaBytes", budgets.resources.representativeMobileHeroBytes],
  ]) {
    if (route[metric] > budget)
      failures.push({ route: route.route, metric, actual: route[metric], budget });
  }
}

const result = { schemaVersion: "1.0", commitSha: report.commitSha, failures, warnings };
if (args.output) await writeJsonAtomic(resolve(String(args.output)), result);
process.stdout.write(
  `Route budgets: ${report.routes.length} route(s), ${failures.length} failure(s), ${warnings.length} review warning(s).\n`,
);
for (const failure of failures) {
  process.stdout.write(
    `${failure.route} ${failure.metric}: ${failure.actual} > ${failure.budget}\n`,
  );
}
if (failures.length > 0) process.exitCode = 1;

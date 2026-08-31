import assert from "node:assert/strict";
import { test } from "node:test";

import {
  cleanupPreviewBranch,
  createPreviewBranch,
  NeonApiClient,
  previewBranchName,
} from "../../../scripts/quality/lib/neon-preview.mjs";

function fakeNeon() {
  const state = { branches: [], requests: [] };
  const fetchImplementation = async (url, init = {}) => {
    const parsed = new URL(url);
    const method = init.method ?? "GET";
    state.requests.push({ method, path: parsed.pathname, query: parsed.search });

    if (method === "GET" && parsed.pathname.endsWith("/branches")) {
      const search = parsed.searchParams.get("search");
      return Response.json({
        branches: state.branches.filter((branch) => !search || branch.name.includes(search)),
        pagination: {},
      });
    }
    if (method === "POST" && parsed.pathname.endsWith("/branches")) {
      const body = JSON.parse(init.body);
      assert.equal(body.branch.init_source, "schema-only");
      assert.equal(body.branch.protected, false);
      const branch = {
        id: `br-synthetic-${state.branches.length + 1}`,
        name: body.branch.name,
        init_source: body.branch.init_source,
        default: false,
        protected: false,
      };
      state.branches.push(branch);
      return Response.json({ branch }, { status: 201 });
    }
    if (method === "DELETE" && parsed.pathname.includes("/branches/")) {
      const branchId = parsed.pathname.split("/").at(-1);
      state.branches = state.branches.filter((branch) => branch.id !== branchId);
      return new Response(null, { status: 204 });
    }
    if (method === "GET" && parsed.pathname.endsWith("/connection_uri")) {
      const pooled = parsed.searchParams.get("pooled") === "true";
      return Response.json({
        uri: `postgresql://synthetic:generated-at-runtime@${pooled ? "pooler" : "direct"}.test.invalid/ipxease`,
      });
    }
    return Response.json({ code: "NOT_FOUND" }, { status: 404 });
  };
  return {
    state,
    client: new NeonApiClient({
      apiKey: ["runtime-only", "fake"].join("-"),
      baseUrl: "https://neon.test.invalid",
      fetchImplementation,
    }),
  };
}

void test("creates a schema-only, expiring branch and emits only safe metadata", async () => {
  const { client, state } = fakeNeon();
  const result = await createPreviewBranch({
    client,
    projectId: "project-synthetic",
    schemaSourceBranchId: "br-schema-source",
    pullRequestNumber: "42",
    databaseName: "ipxease",
    roleName: "preview_runtime",
    now: new Date("2026-08-29T09:00:00Z"),
  });

  assert.equal(result.metadata.branchName, "ipxease-preview-pr-42");
  assert.equal(result.metadata.expiresAt, "2026-09-05T09:00:00Z");
  assert.equal(result.metadata.dataClassification, "synthetic-only");
  assert.equal(state.branches[0].init_source, "schema-only");
  assert.equal(JSON.stringify(result.metadata).includes("postgresql://"), false);
});

void test("cleanup is exact, prefix-guarded, and idempotent", async () => {
  const { client, state } = fakeNeon();
  await createPreviewBranch({
    client,
    projectId: "project-synthetic",
    schemaSourceBranchId: "br-schema-source",
    pullRequestNumber: "7",
    databaseName: "ipxease",
    roleName: "preview_runtime",
    now: new Date("2026-08-29T09:00:00Z"),
  });

  const first = await cleanupPreviewBranch({
    client,
    projectId: "project-synthetic",
    pullRequestNumber: "7",
  });
  const second = await cleanupPreviewBranch({
    client,
    projectId: "project-synthetic",
    pullRequestNumber: "7",
  });

  assert.equal(first.status, "cleanup-requested");
  assert.equal(second.status, "already-absent");
  assert.equal(state.branches.length, 0);
});

void test("cleanup refuses a protected branch even when its name matches", async () => {
  const { client, state } = fakeNeon();
  state.branches.push({
    id: "br-protected-synthetic",
    name: "ipxease-preview-pr-9",
    init_source: "schema-only",
    default: false,
    protected: true,
  });

  await assert.rejects(
    cleanupPreviewBranch({ client, projectId: "project-synthetic", pullRequestNumber: "9" }),
    /default or protected/,
  );
  assert.equal(state.branches.length, 1);
});

void test("rejects non-numeric pull request input", () => {
  assert.throws(() => previewBranchName("7-feature"), /positive base-10 integer/);
});

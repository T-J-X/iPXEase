const API_BASE = "https://console.neon.tech/api/v2";
const MANAGED_PREFIX = "ipxease-preview-pr-";
const identifierPattern = /^[a-z0-9-]{1,60}$/;

export function previewBranchName(pullRequestNumber) {
  const number = Number.parseInt(String(pullRequestNumber), 10);
  if (
    !Number.isSafeInteger(number) ||
    number <= 0 ||
    String(number) !== String(pullRequestNumber)
  ) {
    throw new Error("Pull-request number must be a positive base-10 integer.");
  }
  return `${MANAGED_PREFIX}${number}`;
}

function requireIdentifier(value, label) {
  if (!identifierPattern.test(value)) throw new Error(`${label} has an invalid identifier format.`);
  return value;
}

function expirationFrom(now, ttlHours) {
  const hours = Number.parseInt(String(ttlHours), 10);
  if (!Number.isSafeInteger(hours) || hours < 1 || hours > 720) {
    throw new Error("Preview branch TTL must be between 1 and 720 hours.");
  }
  return new Date(now.getTime() + hours * 60 * 60 * 1_000).toISOString().replace(/\.\d{3}Z$/, "Z");
}

function assertManagedBranch(branch, expectedName) {
  if (!branch || branch.name !== expectedName || !expectedName.startsWith(MANAGED_PREFIX)) {
    throw new Error("Refusing to mutate a branch outside the managed IPXEase preview prefix.");
  }
  if (branch.default || branch.protected) {
    throw new Error("Refusing to mutate a default or protected branch.");
  }
  if (branch.init_source !== "schema-only") {
    throw new Error("Refusing to mutate a preview branch that was not created schema-only.");
  }
  return branch;
}

export class NeonApiClient {
  constructor({ apiKey, baseUrl = API_BASE, fetchImplementation = fetch }) {
    if (!apiKey) throw new Error("NEON_API_KEY is required for an authorised preview operation.");
    this.apiKey = apiKey;
    this.baseUrl = baseUrl.replace(/\/$/, "");
    this.fetchImplementation = fetchImplementation;
  }

  async request(path, { method = "GET", body } = {}) {
    const response = await this.fetchImplementation(`${this.baseUrl}${path}`, {
      method,
      signal: AbortSignal.timeout(30_000),
      headers: {
        accept: "application/json",
        authorization: `Bearer ${this.apiKey}`,
        ...(body ? { "content-type": "application/json" } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
    });

    if (response.status === 204) return undefined;
    let payload;
    try {
      payload = await response.json();
    } catch {
      payload = undefined;
    }
    if (!response.ok) {
      const code = typeof payload?.code === "string" ? payload.code : "NEON_API_ERROR";
      throw new Error(
        `Neon API request failed (${response.status}, ${code}); response details were suppressed.`,
      );
    }
    return payload;
  }
}

async function findExactBranches(client, projectId, name) {
  const matches = [];
  let cursor;
  for (let page = 0; page < 10; page += 1) {
    const query = new URLSearchParams({ search: name, limit: "100" });
    if (cursor) query.set("cursor", cursor);
    const payload = await client.request(`/projects/${projectId}/branches?${query}`);
    matches.push(...(payload.branches ?? []).filter((branch) => branch.name === name));
    cursor = payload.pagination?.next;
    if (!cursor) break;
  }
  return matches;
}

async function deleteExactBranch(client, projectId, branch) {
  assertManagedBranch(branch, branch.name);
  await client.request(
    `/projects/${projectId}/branches/${requireIdentifier(branch.id, "Branch ID")}`,
    {
      method: "DELETE",
    },
  );
}

async function connectionUri(client, projectId, branchId, databaseName, roleName, pooled) {
  const query = new URLSearchParams({
    branch_id: requireIdentifier(branchId, "Branch ID"),
    database_name: databaseName,
    role_name: roleName,
    pooled: String(pooled),
  });
  const payload = await client.request(`/projects/${projectId}/connection_uri?${query}`);
  const uri = payload?.uri;
  if (typeof uri !== "string" || !/^postgres(?:ql)?:\/\//.test(uri)) {
    throw new Error("Neon returned an invalid PostgreSQL connection URI.");
  }
  if (/[\r\n]/.test(uri))
    throw new Error("Neon connection URI contains forbidden control characters.");
  return uri;
}

export async function createPreviewBranch({
  client,
  projectId,
  schemaSourceBranchId,
  pullRequestNumber,
  databaseName,
  roleName,
  recreate = false,
  ttlHours = 168,
  now = new Date(),
}) {
  requireIdentifier(projectId, "Project ID");
  requireIdentifier(schemaSourceBranchId, "Schema source branch ID");
  if (!databaseName || !roleName) throw new Error("Database and role names are required.");
  const name = previewBranchName(pullRequestNumber);
  const existing = await findExactBranches(client, projectId, name);
  if (existing.length > 1)
    throw new Error("Multiple exact preview branches exist; refusing ambiguous cleanup.");
  if (existing.length === 1) {
    assertManagedBranch(existing[0], name);
    if (!recreate)
      throw new Error(
        "Preview branch already exists; pass --recreate for an exact managed replacement.",
      );
    await deleteExactBranch(client, projectId, existing[0]);
  }

  const expiresAt = expirationFrom(now, ttlHours);
  const payload = await client.request(`/projects/${projectId}/branches`, {
    method: "POST",
    body: {
      branch: {
        parent_id: schemaSourceBranchId,
        name,
        init_source: "schema-only",
        protected: false,
        expires_at: expiresAt,
      },
      endpoints: [
        {
          type: "read_write",
          autoscaling_limit_min_cu: 0.25,
          autoscaling_limit_max_cu: 1,
          suspend_timeout_seconds: 300,
        },
      ],
    },
  });
  const branch = assertManagedBranch(payload.branch, name);
  const branchId = requireIdentifier(branch.id, "Created branch ID");

  const [pooledUri, directUri] = await Promise.all([
    connectionUri(client, projectId, branchId, databaseName, roleName, true),
    connectionUri(client, projectId, branchId, databaseName, roleName, false),
  ]);

  return {
    metadata: {
      schemaVersion: "1.0",
      provider: "neon",
      projectId,
      branchId,
      branchName: name,
      initSource: "schema-only",
      expiresAt,
      dataClassification: "synthetic-only",
    },
    pooledUri,
    directUri,
  };
}

export async function cleanupPreviewBranch({ client, projectId, pullRequestNumber }) {
  requireIdentifier(projectId, "Project ID");
  const name = previewBranchName(pullRequestNumber);
  const existing = await findExactBranches(client, projectId, name);
  if (existing.length > 1)
    throw new Error("Multiple exact preview branches exist; refusing ambiguous cleanup.");
  if (existing.length === 0) {
    return { schemaVersion: "1.0", branchName: name, status: "already-absent" };
  }

  const branch = assertManagedBranch(existing[0], name);
  await deleteExactBranch(client, projectId, branch);
  return {
    schemaVersion: "1.0",
    branchId: branch.id,
    branchName: name,
    status: "cleanup-requested",
  };
}

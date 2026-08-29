import { describe, expect, it, vi } from "vitest";

type CancellableQuery = Promise<readonly [{ readonly ready: number }]> & {
  readonly cancel: () => void;
};
type SqlTag = (strings: TemplateStringsArray, ...values: readonly unknown[]) => CancellableQuery;

const database = vi.hoisted(() => ({
  getRuntimeDatabaseClient: vi.fn<() => { readonly sql: SqlTag }>(),
}));

vi.mock("@/server/composition/database", () => database);

import { getReadinessProbes } from "./readiness-checks.server";

function successfulQuery() {
  return Object.assign(Promise.resolve([{ ready: 1 }] as const), {
    cancel: vi.fn<() => void>(),
  });
}

describe("integrated readiness probes", () => {
  it("checks the canonical runtime database with a bounded required probe", async () => {
    const query = successfulQuery();
    const sql = vi.fn<SqlTag>(() => query);
    database.getRuntimeDatabaseClient.mockReturnValue({ sql });

    const probes = getReadinessProbes();
    const controller = new AbortController();

    expect(probes).toHaveLength(1);
    expect(probes[0]).toMatchObject({
      name: "database",
      importance: "required",
      timeoutMs: 2_000,
    });
    await expect(probes[0]?.check(controller.signal)).resolves.toBe("healthy");
    expect(sql).toHaveBeenCalledOnce();
    expect(query.cancel).not.toHaveBeenCalled();
  });

  it("fails closed when database configuration or connectivity is unavailable", async () => {
    database.getRuntimeDatabaseClient.mockImplementation(() => {
      throw new Error("unavailable");
    });

    const probe = getReadinessProbes()[0];
    await expect(probe?.check(new AbortController().signal)).resolves.toBe("unhealthy");
  });

  it("does not start a query after its readiness budget is already aborted", async () => {
    const sql = vi.fn<SqlTag>();
    database.getRuntimeDatabaseClient.mockReturnValue({ sql });
    const controller = new AbortController();
    controller.abort("readiness-timeout");

    const probe = getReadinessProbes()[0];
    await expect(probe?.check(controller.signal)).resolves.toBe("unhealthy");
    expect(sql).not.toHaveBeenCalled();
  });

  it("cancels a query when the budget expires during query creation", async () => {
    const controller = new AbortController();
    const query = successfulQuery();
    const sql = vi.fn<SqlTag>(() => {
      controller.abort("readiness-timeout");
      return query;
    });
    database.getRuntimeDatabaseClient.mockReturnValue({ sql });

    const probe = getReadinessProbes()[0];
    await expect(probe?.check(controller.signal)).resolves.toBe("unhealthy");
    expect(query.cancel).toHaveBeenCalledOnce();
  });
});

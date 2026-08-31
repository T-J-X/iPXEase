import { describe, expect, it, vi } from "vitest";

import { createStructuredLog, emitStructuredLog } from "./structured-log";

const UUID = "018f47a2-9b5d-7cc1-8b6a-4b3c2d1e0f99";

describe("structured logs", () => {
  it("writes exactly one newline-terminated JSON record to stdout by default", () => {
    const stdout = vi.spyOn(process.stdout, "write").mockImplementation(() => true);

    try {
      const record = emitStructuredLog({
        component: "health",
        event: "readiness_checked",
        outcome: "succeeded",
      });

      expect(stdout).toHaveBeenCalledOnce();
      expect(stdout).toHaveBeenCalledWith(`${JSON.stringify(record)}\n`);
    } finally {
      stdout.mockRestore();
    }
  });

  it("emits a one-line allowlisted record", () => {
    const lines: string[] = [];
    const record = emitStructuredLog(
      {
        component: "database",
        event: "dependency_check_finished",
        outcome: "failed",
        requestId: UUID,
        errorCode: "dependency_unavailable",
        durationMs: 42,
      },
      (line) => lines.push(line),
    );

    expect(record.level).toBe("error");
    expect(lines).toHaveLength(1);
    expect(lines[0]).not.toMatch(/[\r\n]/);
    expect(JSON.parse(lines[0] ?? "{}")).toMatchObject({
      requestId: UUID,
      durationMs: 42,
    });
  });

  it("drops unvalidated request IDs and invalid numeric dimensions", () => {
    const record = createStructuredLog(
      {
        component: "health",
        event: "readiness_checked",
        outcome: "degraded",
        requestId: "customer@example.com",
        count: -1,
      },
      () => new Date("2026-08-29T10:00:00.000Z"),
    );

    expect(record).not.toHaveProperty("requestId");
    expect(record).not.toHaveProperty("count");
    expect(record.timestamp).toBe("2026-08-29T10:00:00.000Z");
  });

  it("does not let the log transport replace the application outcome", () => {
    expect(() =>
      emitStructuredLog(
        {
          component: "ui",
          event: "error_reported",
          outcome: "failed",
        },
        () => {
          throw new Error("transport failed");
        },
      ),
    ).not.toThrow();
  });

  it("contains default stdout transport failures", () => {
    const stdout = vi.spyOn(process.stdout, "write").mockImplementation(() => {
      throw new Error("stdout unavailable");
    });

    try {
      expect(() =>
        emitStructuredLog({
          component: "ui",
          event: "error_reported",
          outcome: "failed",
        }),
      ).not.toThrow();
    } finally {
      stdout.mockRestore();
    }
  });
});

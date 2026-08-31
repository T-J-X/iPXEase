import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";

import { describe, expect, it } from "vitest";

import { ALERT_DEFINITIONS } from "./catalogue";

describe("alert and runbook catalogue", () => {
  it("covers every required incident family with low-cardinality labels", () => {
    expect(ALERT_DEFINITIONS.map((definition) => definition.id)).toEqual([
      "auth-failure-anomaly",
      "webhook-backlog-stalled",
      "provisioning-reconciliation-stalled",
      "migration-failed",
      "artifact-integrity-failed",
      "csp-violation-anomaly",
      "secret-or-dependency-incident",
    ]);
    for (const definition of ALERT_DEFINITIONS) {
      expect(definition.status).toBe("proposal");
      expect(definition.labels.join(" ")).not.toMatch(
        /email|token|key|customer|payment|fingerprint|ip/i,
      );
    }
  });

  it("links every proposed alert to an owned runbook", () => {
    for (const definition of ALERT_DEFINITIONS) {
      const runbook = resolve(process.cwd(), "src/lib/observability/runbooks", definition.runbook);
      expect({ exists: existsSync(runbook), runbook }).toEqual({
        exists: true,
        runbook,
      });
      const content = readFileSync(runbook, "utf8");
      expect(content).toContain("## Signal");
      expect(content).toContain("## First safe actions");
      expect(content).toContain("## Recovery and evidence");
      expect(content).toMatch(/Never|never|Do not|do not/);
    }
  });
});

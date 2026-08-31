import assert from "node:assert/strict";
import nodeTest from "node:test";

import {
  ELEVATED_RISK_FRESH_AUTH_WINDOW_SECONDS,
  FRESH_AUTH_WINDOW_SECONDS,
  ORGANISATION_MFA_ENROLMENT_PERMISSIONS,
  SENSITIVE_OPERATIONS,
  STEP_UP_REQUIREMENTS,
  evaluateOrganisationMfaEnrolment,
  evaluateStepUp,
} from "../fresh-auth.js";

function test(name: string, body: () => void | Promise<void>): void {
  void nodeTest(name, body);
}

const NOW = Date.UTC(2026, 7, 29, 13, 0, 0);

test("every sensitive operation rejects stale primary authentication", () => {
  for (const operation of SENSITIVE_OPERATIONS) {
    const decision = evaluateStepUp(
      operation,
      {
        primaryAuthenticatedAt: NOW - (FRESH_AUTH_WINDOW_SECONDS + 1) * 1_000,
        mfaAuthenticatedAt: NOW,
        mfaEnrolled: true,
        risk: "normal",
      },
      NOW,
    );
    assert.deepEqual(decision, {
      allowed: false,
      operation,
      requirement: "fresh_auth",
      maxAgeSeconds: FRESH_AUTH_WINDOW_SECONDS,
    });
  }
});

test("required-MFA operations cannot be downgraded by enrolment state", () => {
  const required = [
    "licence.reveal",
    "licence.rotate_or_revoke",
    "account.generate_recovery_codes",
    "organisation.transfer_ownership",
    "organisation.delete",
    "account.export_or_delete",
  ] as const;
  for (const operation of required) {
    assert.equal(STEP_UP_REQUIREMENTS[operation].mfa, "required");
    const decision = evaluateStepUp(
      operation,
      {
        primaryAuthenticatedAt: NOW,
        mfaEnrolled: false,
        risk: "normal",
      },
      NOW,
    );
    assert.equal(decision.allowed, false);
    if (!decision.allowed) assert.equal(decision.requirement, "mfa");
  }
});

test("organisation administration requires factor enrolment independently of freshness", () => {
  assert.deepEqual(ORGANISATION_MFA_ENROLMENT_PERMISSIONS, [
    "organisation:update",
    "members:invite",
    "members:remove",
    "members:role:update",
    "organisation:transfer",
    "organisation:delete",
  ]);
  for (const permission of ORGANISATION_MFA_ENROLMENT_PERMISSIONS) {
    assert.deepEqual(evaluateOrganisationMfaEnrolment(permission, false), {
      allowed: false,
      requirement: "mfa_enrolment",
    });
    assert.deepEqual(evaluateOrganisationMfaEnrolment(permission, true), {
      allowed: true,
    });
  }
  assert.deepEqual(evaluateOrganisationMfaEnrolment("organisation:read", false), { allowed: true });
});

test("enrolled-factor and risk-based policies follow their exact conditions", () => {
  assert.equal(
    evaluateStepUp(
      "account.change_password",
      {
        primaryAuthenticatedAt: NOW,
        mfaEnrolled: false,
        risk: "normal",
      },
      NOW,
    ).allowed,
    true,
  );
  assert.equal(
    evaluateStepUp(
      "account.change_password",
      {
        primaryAuthenticatedAt: NOW,
        mfaEnrolled: true,
        risk: "normal",
      },
      NOW,
    ).allowed,
    false,
  );
  assert.equal(STEP_UP_REQUIREMENTS["account.manage_sessions"].mfa, "if_enrolled");
  assert.equal(
    evaluateStepUp(
      "account.manage_sessions",
      {
        primaryAuthenticatedAt: NOW,
        mfaEnrolled: true,
        risk: "normal",
      },
      NOW,
    ).allowed,
    false,
  );
  assert.equal(
    evaluateStepUp(
      "device.deactivate",
      {
        primaryAuthenticatedAt: NOW,
        mfaEnrolled: true,
        risk: "normal",
      },
      NOW,
    ).allowed,
    true,
  );
  assert.equal(
    evaluateStepUp(
      "device.deactivate",
      {
        primaryAuthenticatedAt: NOW,
        mfaEnrolled: true,
        risk: "elevated",
      },
      NOW,
    ).allowed,
    false,
  );
});

test("elevated risk shortens rather than lengthens freshness", () => {
  const decision = evaluateStepUp(
    "device.deactivate",
    {
      primaryAuthenticatedAt: NOW - (ELEVATED_RISK_FRESH_AUTH_WINDOW_SECONDS + 1) * 1_000,
      mfaAuthenticatedAt: NOW,
      mfaEnrolled: true,
      risk: "elevated",
    },
    NOW,
  );
  assert.deepEqual(decision, {
    allowed: false,
    operation: "device.deactivate",
    requirement: "fresh_auth",
    maxAgeSeconds: ELEVATED_RISK_FRESH_AUTH_WINDOW_SECONDS,
  });
});

test("future or non-finite authentication timestamps fail closed", () => {
  for (const timestamp of [NOW + 1, Number.NaN, Number.POSITIVE_INFINITY]) {
    assert.equal(
      evaluateStepUp(
        "licence.reveal",
        {
          primaryAuthenticatedAt: timestamp,
          mfaAuthenticatedAt: NOW,
          mfaEnrolled: true,
          risk: "normal",
        },
        NOW,
      ).allowed,
      false,
    );
  }
});

test("MFA evidence must be enrolled, current and no older than primary authentication", () => {
  for (const assurance of [
    {
      primaryAuthenticatedAt: NOW,
      mfaAuthenticatedAt: NOW - 1,
      mfaEnrolled: true,
      risk: "normal" as const,
    },
    {
      primaryAuthenticatedAt: NOW,
      mfaAuthenticatedAt: NOW,
      mfaEnrolled: false,
      risk: "normal" as const,
    },
  ]) {
    const decision = evaluateStepUp("licence.reveal", assurance, NOW);
    assert.equal(decision.allowed, false);
    if (!decision.allowed) assert.equal(decision.requirement, "mfa");
  }
});

test("freshness does not round a just-expired timestamp down", () => {
  assert.equal(
    evaluateStepUp(
      "device.deactivate",
      {
        primaryAuthenticatedAt: NOW - FRESH_AUTH_WINDOW_SECONDS * 1_000 - 1,
        mfaEnrolled: false,
        risk: "normal",
      },
      NOW,
    ).allowed,
    false,
  );
});

test("unknown runtime risk values fail closed at the shorter window", () => {
  const malformedAssurance = {
    primaryAuthenticatedAt: NOW,
    mfaEnrolled: false,
    risk: "normal" as const,
  };
  Object.defineProperty(malformedAssurance, "risk", { value: "unknown" });
  const decision = evaluateStepUp("device.deactivate", malformedAssurance, NOW);
  assert.equal(decision.allowed, false);
  if (!decision.allowed)
    assert.equal(decision.maxAgeSeconds, ELEVATED_RISK_FRESH_AUTH_WINDOW_SECONDS);
});

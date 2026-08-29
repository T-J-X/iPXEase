import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";

import {
  createSafeProblem,
  problemActionResult,
  successActionResult,
  validationActionResult,
  type SafeProblemCode,
} from "@/lib/security/safe-problem";

import { ActionFeedback } from "../account-action-form";

const actionFailures = [
  ["authentication_required", "authentication_required"],
  ["session_expired", "session_expired"],
  ["fresh_auth_required", "fresh_auth_required"],
  ["mfa_required", "mfa_required"],
  ["access_denied", "access_denied"],
  ["rate_limited", "rate_limited"],
  ["conflict", "conflict"],
  ["internal_error", "error"],
] as const satisfies readonly (readonly [SafeProblemCode, string])[];

describe("account security action states", () => {
  it("announces a reviewed success message without serialising producer data", () => {
    const result = successActionResult(
      { nonRenderedMarker: "producer-data-is-not-copy" },
      "synthetic-success-reference",
    );
    const html = renderToStaticMarkup(
      <ActionFeedback
        id="feedback"
        result={result}
        successMessage="The reviewed action completed."
      />,
    );

    expect(html).toContain("The reviewed action completed.");
    expect(html).not.toContain("producer-data-is-not-copy");
  });

  it("renders every non-validation W07 state with allowlisted copy and a reference", () => {
    for (const [problemCode, expectedState] of actionFailures) {
      const problem = createSafeProblem(
        problemCode,
        "synthetic-action-reference",
      );
      const result = problemActionResult(problem);
      const html = renderToStaticMarkup(
        <ActionFeedback id="feedback" result={result} />,
      );

      expect(result.state).toBe(expectedState);
      expect(html).toContain(problem.title);
      expect(html).toContain("synthetic-action-reference");
      expect(html).not.toContain("undefined");
    }
  });

  it("renders reviewed field issue copy without arbitrary messages", () => {
    const problem = createSafeProblem(
      "validation_failed",
      "synthetic-validation-reference",
    );
    const result = validationActionResult(problem, {
      email: ["required", "invalid"],
    });
    const html = renderToStaticMarkup(
      <ActionFeedback
        id="feedback"
        returnPath="/account/profile"
        result={result}
      />,
    );

    expect(html).toContain("Complete this required field.");
    expect(html).toContain("Enter a valid value.");
    expect(html).toContain("New email address:");
    expect(html).toContain('href="#new-email"');
    expect(html).toContain("synthetic-validation-reference");
  });

  it("returns step-up navigation to the interrupted route", () => {
    const result = problemActionResult(
      createSafeProblem("fresh_auth_required", "synthetic-step-up-reference"),
    );
    const html = renderToStaticMarkup(
      <ActionFeedback
        id="feedback"
        returnPath="/account/security"
        result={result}
      />,
    );

    expect(html).toContain("/login?returnTo=%2Faccount%2Fsecurity");
  });

  it("warns against replaying an ambiguous billing mutation", () => {
    const result = problemActionResult(
      createSafeProblem(
        "temporarily_unavailable",
        "synthetic-pending-reference",
        { retryAfterSeconds: 30 },
      ),
    );
    const html = renderToStaticMarkup(
      <ActionFeedback
        id="feedback"
        returnPath="/account/billing"
        result={result}
      />,
    );

    expect(html).toContain("Do not submit it again");
    expect(html).toContain("30 seconds");
  });
});

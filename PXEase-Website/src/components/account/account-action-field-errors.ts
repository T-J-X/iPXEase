import type { SafeFieldErrorCode } from "@/lib/security/safe-problem";

const FIELD_ISSUE_MESSAGES: Readonly<Record<SafeFieldErrorCode, string>> = {
  already_used: "That value is already in use.",
  invalid: "Enter a valid value.",
  mismatch: "The values do not match.",
  required: "Complete this required field.",
  too_long: "Use a shorter value.",
  too_short: "Use a longer value.",
  unsupported: "That value is not supported.",
};

export function fieldIssueText(issue: SafeFieldErrorCode): string {
  return FIELD_ISSUE_MESSAGES[issue];
}

export function fieldIssueMessage(
  issues: readonly SafeFieldErrorCode[] | undefined,
): string | undefined {
  if (issues === undefined || issues.length === 0) {
    return undefined;
  }

  return [...new Set(issues)].map(fieldIssueText).join(" ");
}

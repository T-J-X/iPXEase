"use server";

import { redirect } from "next/navigation";

import { issueAccountDownload } from "@/features/releases/public/account-download-actions";
import { createRequestId } from "@/lib/observability/request-id";
import { sanitizeReturnPath } from "@/lib/security/origin";
import { mapSecurityFailure, problemActionResult } from "@/lib/security/safe-problem";

import type { AccountActionResult, AccountActionSuccess, AccountFormAction } from "../types";
import { containsAsciiControlCharacter } from "../presentation";
import { refreshAccountPaths } from "./account-revalidation";

function opaqueReleaseId(formData: FormData): string | null {
  const value = formData.get("releaseId");
  if (
    typeof value !== "string" ||
    value.length === 0 ||
    value.length > 200 ||
    containsAsciiControlCharacter(value)
  ) {
    return null;
  }

  return value;
}

function problemResult(failure: Parameters<typeof mapSecurityFailure>[0]): AccountActionResult {
  return problemActionResult<AccountActionSuccess>(mapSecurityFailure(failure, createRequestId()));
}

export const issueAccountDownloadAction: AccountFormAction = async (_previousState, formData) => {
  const releaseId = opaqueReleaseId(formData);
  if (releaseId === null) {
    return problemResult("invalid_request");
  }

  let result: Awaited<ReturnType<typeof issueAccountDownload>>;
  try {
    result = await issueAccountDownload({ releaseId });
  } catch {
    return problemResult("internal");
  }

  // Eligibility and release state may have changed between render and click.
  // Refresh both projections for every authoritative W18 outcome.
  refreshAccountPaths(["/account/downloads", "/account"]);

  switch (result.state) {
    case "issued": {
      const fallback = "/account/downloads";
      const href = sanitizeReturnPath(result.href, {
        allowedPathPrefixes: ["/api/releases/artifacts"],
        fallback,
      });
      if (href === fallback) {
        return problemResult("internal");
      }
      return redirect(href);
    }
    case "paused":
    case "recalled":
    case "no-compatible":
      return problemResult("conflict");
    case "degraded":
      return problemResult("dependency_unavailable");
    case "ineligible":
      switch (result.reason) {
        case "authentication-required":
          return problemResult("unauthenticated");
        case "access-denied":
        case "expired":
        case "no-entitlement":
        case "revoked":
          return problemResult("object_not_found_or_forbidden");
        default:
          return unreachable(result.reason);
      }
    default:
      return unreachable(result);
  }
};

function unreachable(value: never): never {
  throw new Error(`Unsupported account download outcome: ${String(value)}`);
}

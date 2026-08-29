import "server-only";

import type {
  ProfileResult,
  SecuritySummaryResult,
  SessionsResult,
} from "@/features/auth/public/contracts";
import type { SafeProblem } from "@/lib/security/safe-problem";

import type { AccountAccessState } from "../access-state";
import type {
  AccountProfileViewModel,
  AccountReturnPath,
  SafeProblemViewModel,
  SecurityViewModel,
} from "../types";
import { toAccountProfileViewModel, toSecurityViewModel } from "./auth-presentation";

export type AuthPageResult<Model> =
  | Readonly<{ state: "ready"; model: Model }>
  | Readonly<{ state: "access"; access: AccountAccessState }>;

type AuthReadFailure = Exclude<
  ProfileResult | SecuritySummaryResult | SessionsResult,
  { readonly state: "success" }
>;

function accessFailure(
  result: AuthReadFailure,
  returnPath: AccountReturnPath,
): Readonly<{ state: "access"; access: AccountAccessState }> | null {
  switch (result.state) {
    case "authentication_required":
    case "session_expired":
      return {
        access: {
          kind: "session_expired",
          signInPath: `/login?returnTo=${encodeURIComponent(returnPath)}`,
        },
        state: "access",
      };
    case "fresh_auth_required":
      return {
        access: {
          kind: "step_up_required",
          requirement: "fresh_auth",
          returnPath,
        },
        state: "access",
      };
    case "mfa_required":
      return {
        access: { kind: "step_up_required", requirement: "mfa", returnPath },
        state: "access",
      };
    case "access_denied":
      return {
        access: { kind: "forbidden", requestId: result.requestId },
        state: "access",
      };
    case "conflict":
    case "error":
    case "rate_limited":
    case "validation_error":
      return null;
    default:
      return unreachable(result);
  }
}

function unreachable(value: never): never {
  throw new Error(`Unsupported account authentication result: ${String(value)}`);
}

function toProblem(problem: SafeProblem): SafeProblemViewModel {
  return {
    detail: problem.detail,
    requestId: problem.requestId,
    retryable: problem.code === "rate_limited" || problem.code === "temporarily_unavailable",
    title: problem.title,
  };
}

export function toProfilePageModel(
  result: ProfileResult,
  returnPath: AccountReturnPath,
): AuthPageResult<AccountProfileViewModel> {
  if (result.state === "success") {
    return { model: toAccountProfileViewModel(result.data), state: "ready" };
  }

  const access = accessFailure(result, returnPath);
  if (access !== null) {
    return access;
  }

  return {
    model: {
      availability: "degraded",
      displayName: "Account details unavailable",
      emailVerified: false,
      locale: null,
      maskedEmail: "Unavailable",
      problem: toProblem(result.problem),
      productUpdatesEnabled: false,
      securityNoticesRequired: true,
    },
    state: "ready",
  };
}

export function toSecurityPageModel(
  summaryResult: SecuritySummaryResult,
  sessionsResult: SessionsResult,
  returnPath: AccountReturnPath,
): AuthPageResult<SecurityViewModel> {
  if (summaryResult.state !== "success") {
    const access = accessFailure(summaryResult, returnPath);
    if (access !== null) {
      return access;
    }

    return {
      model: {
        availability: "degraded",
        passkeys: [],
        passwordConfigured: null,
        problem: toProblem(summaryResult.problem),
        recoveryCodesRemaining: null,
        sessions: [],
        totpEnabled: null,
      },
      state: "ready",
    };
  }

  if (sessionsResult.state !== "success") {
    const access = accessFailure(sessionsResult, returnPath);
    if (access !== null) {
      return access;
    }

    return {
      model: {
        ...toSecurityViewModel(summaryResult.data, []),
        availability: "degraded",
        problem: toProblem(sessionsResult.problem),
      },
      state: "ready",
    };
  }

  return {
    model: toSecurityViewModel(summaryResult.data, sessionsResult.data),
    state: "ready",
  };
}

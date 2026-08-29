"use server";

import { redirect } from "next/navigation";

import {
  requestEmailChange,
  updateProfile,
} from "@/features/auth/public/profile";
import {
  changePassword,
  deletePasskey,
  disableTotp,
} from "@/features/auth/public/security";
import {
  revokeOtherSessions,
  revokeSession,
} from "@/features/auth/public/sessions";
import { createRequestId } from "@/lib/observability/request-id";
import {
  mapSecurityFailure,
  problemActionResult,
  type SecurityActionResult,
} from "@/lib/security/safe-problem";

import type { AccountActionSuccess, AccountFormAction } from "../types";
import { refreshAccountPaths } from "./account-revalidation";

function completedResult<Data, Field extends string>(
  result: SecurityActionResult<Data, Field>,
  paths: readonly string[],
): SecurityActionResult<AccountActionSuccess> {
  if (result.state === "success") {
    refreshAccountPaths(paths);
    return {
      data: { completed: true },
      requestId: result.requestId,
      state: "success",
    };
  }

  return result;
}

async function safelyComplete<Data, Field extends string>(
  operation: () => Promise<SecurityActionResult<Data, Field>>,
  paths: readonly string[] = [],
): Promise<SecurityActionResult<AccountActionSuccess>> {
  try {
    return completedResult(await operation(), paths);
  } catch {
    return problemActionResult<AccountActionSuccess>(
      mapSecurityFailure("internal", createRequestId()),
    );
  }
}

export const updateAccountProfileAction: AccountFormAction = async (
  _previousState,
  formData,
) =>
  safelyComplete(
    () => updateProfile(undefined, formData),
    ["/account/profile", "/account"],
  );

export const requestAccountEmailChangeAction: AccountFormAction = async (
  _previousState,
  formData,
) => safelyComplete(() => requestEmailChange(undefined, formData));

export const changeAccountPasswordAction: AccountFormAction = async (
  _previousState,
  formData,
) => {
  let result: Awaited<ReturnType<typeof changePassword>>;
  try {
    result = await changePassword(undefined, formData);
  } catch {
    return problemActionResult<AccountActionSuccess>(
      mapSecurityFailure("internal", createRequestId()),
    );
  }

  if (result.state !== "success") {
    return result;
  }

  refreshAccountPaths(["/account/security", "/account"]);
  // W13 rotates the session assurance boundary after a password change. Only
  // its reviewed sign-in destination is accepted; unexpected paths fail safe.
  redirect(
    result.data.navigation.kind === "internal" &&
      result.data.navigation.path === "/login"
      ? result.data.navigation.path
      : "/login",
  );
};

export const deleteAccountPasskeyAction: AccountFormAction = async (
  _previousState,
  formData,
) =>
  safelyComplete(
    () => deletePasskey(undefined, formData),
    ["/account/security"],
  );

export const disableAccountTotpAction: AccountFormAction = async () =>
  safelyComplete(() => disableTotp(undefined), ["/account/security"]);

export const revokeAccountSessionAction: AccountFormAction = async (
  _previousState,
  formData,
) => {
  let result: Awaited<ReturnType<typeof revokeSession>>;
  try {
    result = await revokeSession(undefined, formData);
  } catch {
    return problemActionResult<AccountActionSuccess>(
      mapSecurityFailure("internal", createRequestId()),
    );
  }

  if (result.state === "success" && result.data.currentSessionEnded) {
    refreshAccountPaths(["/account/security", "/account"]);
    redirect("/login");
  }

  return completedResult(result, ["/account/security", "/account"]);
};

export const revokeOtherAccountSessionsAction: AccountFormAction = async () =>
  safelyComplete(() => revokeOtherSessions(undefined), ["/account/security"]);

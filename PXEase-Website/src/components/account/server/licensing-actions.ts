"use server";

import { deactivateLicenceDevice } from "@/features/licensing/public/deactivate-licence-device";
import { rotateLicenceKey } from "@/features/licensing/public/rotate-licence-key";
import { createRequestId } from "@/lib/observability/request-id";
import {
  mapSecurityFailure,
  problemActionResult,
  successActionResult,
  type SecurityActionResult,
} from "@/lib/security/safe-problem";

import type {
  AccountActionResult,
  AccountActionSuccess,
  AccountFormAction,
} from "../types";
import { containsAsciiControlCharacter } from "../presentation";
import { refreshAccountPaths } from "./account-revalidation";

function opaqueFormValue(formData: FormData, name: string): string | null {
  const value = formData.get(name);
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

function problemResult(
  failure: Parameters<typeof mapSecurityFailure>[0],
): AccountActionResult {
  return problemActionResult<AccountActionSuccess>(
    mapSecurityFailure(failure, createRequestId()),
  );
}

function completedResult<Data, Field extends string>(
  result: SecurityActionResult<Data, Field>,
  paths: readonly string[],
): AccountActionResult {
  if (result.state !== "success") {
    return result;
  }

  refreshAccountPaths(paths);
  return successActionResult({ completed: true }, result.requestId);
}

export const rotateAccountLicenceAction: AccountFormAction = async (
  _previousState,
  formData,
) => {
  const requestKey = opaqueFormValue(formData, "requestKey");
  if (requestKey === null) {
    return problemResult("invalid_request");
  }

  try {
    return completedResult(await rotateLicenceKey({ requestKey }), [
      "/account/licence",
      "/account",
    ]);
  } catch {
    return problemResult("internal");
  }
};

export const deactivateAccountDeviceAction: AccountFormAction = async (
  _previousState,
  formData,
) => {
  const deviceId = opaqueFormValue(formData, "deviceId");
  const requestKey = opaqueFormValue(formData, "requestKey");
  if (deviceId === null || requestKey === null) {
    return problemResult("invalid_request");
  }

  try {
    return completedResult(
      await deactivateLicenceDevice({ deviceId, requestKey }),
      ["/account/devices", "/account/licence", "/account"],
    );
  } catch {
    return problemResult("internal");
  }
};

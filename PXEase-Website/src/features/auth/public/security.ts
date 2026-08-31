"use server";

import { getAuthApplication } from "../server/application-provider";

import type {
  DeletePasskeyResult,
  ChangePasswordResult,
  DisableTotpResult,
  PasskeyListResult,
  PrepareRecoveryCodeRegenerationResult,
  RenamePasskeyResult,
  SecuritySummaryResult,
} from "./contracts";

export async function readSecuritySummary(): Promise<SecuritySummaryResult> {
  return (await getAuthApplication()).readSecuritySummary();
}

export async function changePassword(
  _previousState: ChangePasswordResult | undefined,
  formData: FormData,
): Promise<ChangePasswordResult> {
  return (await getAuthApplication()).changePassword(formData);
}

export async function listPasskeys(): Promise<PasskeyListResult> {
  return (await getAuthApplication()).listPasskeys();
}

export async function renamePasskey(
  _previousState: RenamePasskeyResult | undefined,
  formData: FormData,
): Promise<RenamePasskeyResult> {
  return (await getAuthApplication()).renamePasskey(formData);
}

export async function deletePasskey(
  _previousState: DeletePasskeyResult | undefined,
  formData: FormData,
): Promise<DeletePasskeyResult> {
  return (await getAuthApplication()).deletePasskey(formData);
}

export async function disableTotp(_previousState?: DisableTotpResult): Promise<DisableTotpResult> {
  return (await getAuthApplication()).disableTotp();
}

export async function prepareRecoveryCodeRegeneration(
  _previousState?: PrepareRecoveryCodeRegenerationResult,
): Promise<PrepareRecoveryCodeRegenerationResult> {
  return (await getAuthApplication()).prepareRecoveryCodeRegeneration();
}

export type {
  ChangePasswordResult,
  DeletePasskeyResult,
  DisableTotpResult,
  PasskeyListResult,
  PrepareRecoveryCodeRegenerationResult,
  RenamePasskeyResult,
  SecuritySummaryResult,
};

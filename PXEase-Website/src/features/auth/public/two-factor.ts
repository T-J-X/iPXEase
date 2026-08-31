"use server";

// cspell:words Enrollment
import { getAuthApplication } from "../server/application-provider";

import type {
  BeginTotpEnrollmentResult,
  ConfirmRecoveryCodesSavedResult,
  ConfirmTotpEnrollmentResult,
  RecoveryCodeVerificationResult,
  SecondFactorChallengeResult,
  SecondFactorVerificationResult,
  TotpEnrollmentStateResult,
} from "./contracts";

export async function readSecondFactorChallenge(): Promise<SecondFactorChallengeResult> {
  return (await getAuthApplication()).readSecondFactorChallenge();
}

export async function verifyTotp(
  _previousState: SecondFactorVerificationResult | undefined,
  formData: FormData,
): Promise<SecondFactorVerificationResult> {
  return (await getAuthApplication()).verifyTotp(formData);
}

export async function verifyRecoveryCode(
  _previousState: RecoveryCodeVerificationResult | undefined,
  formData: FormData,
): Promise<RecoveryCodeVerificationResult> {
  return (await getAuthApplication()).verifyRecoveryCode(formData);
}

export async function readTotpEnrollmentState(): Promise<TotpEnrollmentStateResult> {
  return (await getAuthApplication()).readTotpEnrollmentState();
}

export async function beginTotpEnrollment(
  _previousState: BeginTotpEnrollmentResult | undefined,
  formData: FormData,
): Promise<BeginTotpEnrollmentResult> {
  return (await getAuthApplication()).beginTotpEnrollment(formData);
}

export async function confirmTotpEnrollment(
  _previousState: ConfirmTotpEnrollmentResult | undefined,
  formData: FormData,
): Promise<ConfirmTotpEnrollmentResult> {
  return (await getAuthApplication()).confirmTotpEnrollment(formData);
}

export async function confirmRecoveryCodesSaved(
  _previousState?: ConfirmRecoveryCodesSavedResult,
): Promise<ConfirmRecoveryCodesSavedResult> {
  return (await getAuthApplication()).confirmRecoveryCodesSaved();
}

export type {
  BeginTotpEnrollmentResult,
  ConfirmRecoveryCodesSavedResult,
  ConfirmTotpEnrollmentResult,
  RecoveryCodeVerificationResult,
  SecondFactorChallengeResult,
  SecondFactorVerificationResult,
  TotpEnrollmentStateResult,
};

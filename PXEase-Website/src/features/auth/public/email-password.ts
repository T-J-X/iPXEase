"use server";

import { getAuthApplication } from "../server/application-provider";

import type {
  EmailVerificationStateResult,
  GenericEmailRequestResult,
  PasswordResetResult,
  PasswordResetStateResult,
  PasswordSignInResult,
  RegistrationResult,
  SignOutResult,
} from "./contracts";

export async function registerWithPassword(
  _previousState: RegistrationResult | undefined,
  formData: FormData,
): Promise<RegistrationResult> {
  return (await getAuthApplication()).registerWithPassword(formData);
}

export async function signInWithPassword(
  _previousState: PasswordSignInResult | undefined,
  formData: FormData,
): Promise<PasswordSignInResult> {
  return (await getAuthApplication()).signInWithPassword(formData);
}

export async function requestPasswordReset(
  _previousState: GenericEmailRequestResult | undefined,
  formData: FormData,
): Promise<GenericEmailRequestResult> {
  return (await getAuthApplication()).requestPasswordReset(formData);
}

export async function resetPassword(
  _previousState: PasswordResetResult | undefined,
  formData: FormData,
): Promise<PasswordResetResult> {
  return (await getAuthApplication()).resetPassword(formData);
}

export async function resendVerificationEmail(
  _previousState: GenericEmailRequestResult | undefined,
  formData: FormData,
): Promise<GenericEmailRequestResult> {
  return (await getAuthApplication()).resendVerificationEmail(formData);
}

export async function readEmailVerificationState(): Promise<EmailVerificationStateResult> {
  return (await getAuthApplication()).readEmailVerificationState();
}

export async function readPasswordResetState(): Promise<PasswordResetStateResult> {
  return (await getAuthApplication()).readPasswordResetState();
}

export async function signOut(_previousState?: SignOutResult): Promise<SignOutResult> {
  return (await getAuthApplication()).signOut();
}

export type {
  EmailVerificationStateResult,
  GenericEmailRequestResult,
  PasswordResetResult,
  PasswordResetStateResult,
  PasswordSignInResult,
  RegistrationResult,
  SignOutResult,
};

"use server";

import { getAuthApplication } from "../server/application-provider";

import type { EmailChangeResult, ProfileResult, UpdateProfileResult } from "./contracts";

export async function readProfile(): Promise<ProfileResult> {
  return (await getAuthApplication()).readProfile();
}

export async function updateProfile(
  _previousState: UpdateProfileResult | undefined,
  formData: FormData,
): Promise<UpdateProfileResult> {
  return (await getAuthApplication()).updateProfile(formData);
}

export async function requestEmailChange(
  _previousState: EmailChangeResult | undefined,
  formData: FormData,
): Promise<EmailChangeResult> {
  return (await getAuthApplication()).requestEmailChange(formData);
}

export type { EmailChangeResult, ProfileResult, UpdateProfileResult };

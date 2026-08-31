"use client";

// cspell:words Enrollment
import { passkeyClient } from "@better-auth/passkey/client";
import { createAuthClient } from "better-auth/react";
import { IPXEASE_MUTATION_HEADER, IPXEASE_MUTATION_HEADER_VALUE } from "@/lib/security/origin";

import { preparePasskeyEnrollment, resolvePasskeyReturnPath } from "./passkey-enrolment.action";

import type { PasskeyClientOutcome } from "./contracts";

const authClient = createAuthClient({
  fetchOptions: {
    headers: { [IPXEASE_MUTATION_HEADER]: IPXEASE_MUTATION_HEADER_VALUE },
  },
  plugins: [passkeyClient()],
});

function mapServerGate(
  state: string,
): Exclude<PasskeyClientOutcome, { readonly state: "success" }> {
  switch (state) {
    case "authentication_required":
    case "session_expired":
    case "fresh_auth_required":
    case "mfa_required":
    case "rate_limited":
      return Object.freeze({ state });
    default:
      return Object.freeze({ state: "error" });
  }
}

function mapClientError(
  error: unknown,
): Exclude<PasskeyClientOutcome, { readonly state: "success" }> {
  if (typeof error !== "object" || error === null) return Object.freeze({ state: "error" });
  const candidate = error as Readonly<{ code?: unknown; status?: unknown }>;
  if (
    candidate.code === "AUTH_CANCELLED" ||
    candidate.code === "REGISTRATION_CANCELLED" ||
    candidate.code === "ERROR_CEREMONY_ABORTED" ||
    candidate.code === "ERROR_ABORT"
  ) {
    return Object.freeze({ state: "cancelled" });
  }
  if (candidate.status === 401) return Object.freeze({ state: "authentication_required" });
  if (candidate.status === 429) return Object.freeze({ state: "rate_limited" });
  if (candidate.status === 503) return Object.freeze({ state: "unavailable" });
  return Object.freeze({ state: "error" });
}

export async function isConditionalPasskeyAvailable(): Promise<boolean> {
  if (
    typeof window === "undefined" ||
    typeof PublicKeyCredential === "undefined" ||
    typeof PublicKeyCredential.isConditionalMediationAvailable !== "function"
  ) {
    return false;
  }
  try {
    return await PublicKeyCredential.isConditionalMediationAvailable();
  } catch {
    return false;
  }
}

export async function signInWithPasskey(
  input: Readonly<{
    mediation: "conditional" | "required";
    returnTo: string;
  }>,
): Promise<PasskeyClientOutcome> {
  if (typeof window === "undefined" || typeof PublicKeyCredential === "undefined") {
    return Object.freeze({ state: "unavailable" });
  }

  let returnPath: string;
  try {
    returnPath = await resolvePasskeyReturnPath(input.returnTo);
  } catch {
    return Object.freeze({ state: "unavailable" });
  }

  try {
    /*
     * @better-auth/passkey 1.7.2 uses SimpleWebAuthn's shared abort service.
     * Starting this required attempt creates a new WebAuthn signal and aborts
     * any outstanding conditional mediation before navigator.credentials.get.
     */
    const result = await authClient.signIn.passkey({
      autoFill: input.mediation === "conditional",
    });
    if (result.error !== null) return mapClientError(result.error);
    return Object.freeze({
      state: "success",
      navigation: Object.freeze({ kind: "internal", path: returnPath }),
    });
  } catch {
    return Object.freeze({ state: "error" });
  }
}

export async function createPasskey(
  input: Readonly<{ name: string }>,
): Promise<PasskeyClientOutcome> {
  if (typeof window === "undefined" || typeof PublicKeyCredential === "undefined") {
    return Object.freeze({ state: "unavailable" });
  }

  let gate;
  try {
    gate = await preparePasskeyEnrollment(input.name);
  } catch {
    return Object.freeze({ state: "unavailable" });
  }
  if (gate.state !== "success") return mapServerGate(gate.state);

  try {
    const result = await authClient.passkey.addPasskey({ name: input.name });
    if (result.error !== null) return mapClientError(result.error);
    return Object.freeze({
      state: "success",
      navigation: Object.freeze({
        kind: "internal",
        path: "/account/security",
      }),
    });
  } catch {
    return Object.freeze({ state: "error" });
  }
}

export type { PasskeyClientOutcome };

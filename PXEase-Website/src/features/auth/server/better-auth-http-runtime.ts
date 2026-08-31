import "server-only";

import { createRequestId } from "@/lib/observability/request-id";
import { evaluateStepUp } from "@/lib/security/fresh-auth";
import {
  IPXEASE_MUTATION_HEADER,
  IPXEASE_MUTATION_HEADER_VALUE,
  verifyBrowserMutation,
  verifySameOriginMutationIntent,
} from "@/lib/security/origin";
import { consumeRateLimit } from "@/lib/security/rate-limit";
import {
  mapSecurityFailure,
  problemActionResult,
  type SecurityFailure,
} from "@/lib/security/safe-problem";

import type {
  BetterAuthHttpAuthorization,
  BetterAuthHttpRuntime,
} from "./better-auth-http-provider";
import type { BetterAuthRuntime } from "./better-auth-runtime";
import type { AuthEnvironment } from "./config";
import type { AuthRuntimeDependencies, AuthRuntimePrincipal, AuthTransportContext } from "./ports";
import type { AllowedAuthEndpoint } from "./route-policy";

function denial(failure: SecurityFailure, requestId: string): BetterAuthHttpAuthorization {
  const result = problemActionResult(mapSecurityFailure(failure, requestId));
  if (result.state === "success") throw new Error("Problem mapping returned success");
  return Object.freeze({
    allowed: false,
    result,
  });
}

function sameHostRead(request: Request, environment: AuthEnvironment): boolean {
  let requestURL: URL;
  try {
    requestURL = new URL(request.url);
  } catch {
    return false;
  }
  if (requestURL.origin !== environment.origin) return false;
  const origin = request.headers.get("origin");
  return (
    (origin === null || origin === environment.origin) &&
    request.headers.get("sec-fetch-site") === "same-origin" &&
    request.headers.get(IPXEASE_MUTATION_HEADER) === IPXEASE_MUTATION_HEADER_VALUE
  );
}

function principalPairIsValid(principal: AuthRuntimePrincipal): boolean {
  return (principal.activeOrganisationId === null) === (principal.role === null);
}

export function createBetterAuthHttpRuntime(input: {
  readonly auth: BetterAuthRuntime;
  readonly dependencies: AuthRuntimeDependencies;
  readonly environment: AuthEnvironment;
}): BetterAuthHttpRuntime {
  async function transportFor(request: Request): Promise<AuthTransportContext | null> {
    try {
      return await input.dependencies.transport.read(request);
    } catch {
      return null;
    }
  }

  async function authorize(
    request: Request,
    endpoint: AllowedAuthEndpoint,
  ): Promise<BetterAuthHttpAuthorization> {
    const transport = await transportFor(request);
    if (transport === null) return denial("dependency_unavailable", createRequestId());

    if (request.method === "POST") {
      const origin = verifyBrowserMutation({
        method: transport.method,
        headers: transport.headers,
        trustedOrigins: input.environment.trustedOrigins,
        csrf: verifySameOriginMutationIntent(request.headers),
      });
      if (!origin.allowed) return denial("forbidden", transport.requestId);
    } else if (!sameHostRead(request, input.environment)) {
      return denial("forbidden", transport.requestId);
    }

    const operation =
      endpoint.purpose === "passkey_enrolment"
        ? ("auth.passkey.enrol" as const)
        : ("auth.passkey.authenticate" as const);
    try {
      const rateLimit = await consumeRateLimit(
        input.dependencies.rateLimits,
        operation,
        endpoint.purpose === "passkey_enrolment"
          ? { principal: transport.credentialSubject }
          : {
              network: transport.networkSubject,
              account: transport.credentialSubject,
            },
      );
      if (!rateLimit.allowed) {
        const problem = mapSecurityFailure("rate_limited", transport.requestId, {
          retryAfterSeconds: rateLimit.retryAfterSeconds,
        });
        const result = problemActionResult(problem);
        if (result.state === "success") throw new Error("Problem mapping returned success");
        return Object.freeze({
          allowed: false,
          result,
        });
      }
    } catch {
      return denial("dependency_unavailable", transport.requestId);
    }

    if (endpoint.purpose === "passkey_authentication") {
      return Object.freeze({ allowed: true });
    }

    try {
      const resolution = await input.dependencies.principals.resolve(transport.headers);
      if (resolution.state === "expired") return denial("session_expired", transport.requestId);
      if (resolution.state !== "authenticated" || !resolution.principal.emailVerified) {
        return denial("unauthenticated", transport.requestId);
      }
      if (!principalPairIsValid(resolution.principal)) {
        return denial("dependency_unavailable", transport.requestId);
      }
      const stepUp = evaluateStepUp(
        "account.manage_passkeys",
        resolution.principal.assurance,
        transport.now.getTime(),
      );
      if (!stepUp.allowed) {
        return denial(
          stepUp.requirement === "mfa" ? "mfa_required" : "fresh_auth_required",
          transport.requestId,
        );
      }
      const grantId =
        await input.dependencies.cookies.readOpaqueCeremonyCookie("passkey_enrolment");
      if (grantId === null) return denial("session_expired", transport.requestId);
      const validGrant = await input.dependencies.security.transaction((transaction) =>
        transaction.passkeyGrants.verify({
          grantId,
          userId: resolution.principal.userId,
          sessionId: resolution.principal.sessionId,
          now: transport.now,
        }),
      );
      return validGrant
        ? Object.freeze({ allowed: true })
        : denial("session_expired", transport.requestId);
    } catch {
      return denial("dependency_unavailable", transport.requestId);
    }
  }

  return Object.freeze({
    authorize,
    handle: (request: Request) => input.auth.handler(request),
  });
}

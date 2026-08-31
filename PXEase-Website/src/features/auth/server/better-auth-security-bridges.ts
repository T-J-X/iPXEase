import "server-only";

import { createAuditContext } from "@/lib/security/audit";
import { evaluateStepUp } from "@/lib/security/fresh-auth";
import { verifyBrowserMutation, verifySameOriginMutationIntent } from "@/lib/security/origin";

import type {
  BetterAuthPasskeySecurityBridge,
  BetterAuthSessionSecurityBridge,
} from "./better-auth-runtime";
import type { AuthEnvironment } from "./config";
import type { AuthRuntimeDependencies, AuthTransportContext } from "./ports";
import { validatePasskeyName } from "./validation";

const PASSKEY_CREDENTIAL_ID = /^[A-Za-z0-9_-]{16,1024}$/u;

async function verifiedPasskeyTransport(
  request: Request | undefined,
  dependencies: AuthRuntimeDependencies,
  environment: AuthEnvironment,
): Promise<AuthTransportContext | null> {
  if (request === undefined || request.method !== "POST") return null;
  try {
    const transport = await dependencies.transport.read(request);
    const decision = verifyBrowserMutation({
      method: transport.method,
      headers: transport.headers,
      trustedOrigins: environment.trustedOrigins,
      csrf: verifySameOriginMutationIntent(transport.headers),
    });
    return decision.allowed ? transport : null;
  } catch {
    return null;
  }
}

function principalPairIsValid(input: {
  readonly activeOrganisationId: string | null;
  readonly role: unknown;
}): boolean {
  return (input.activeOrganisationId === null) === (input.role === null);
}

export function createBetterAuthPasskeySecurityBridge(input: {
  readonly dependencies: AuthRuntimeDependencies;
  readonly environment: AuthEnvironment;
}): BetterAuthPasskeySecurityBridge {
  const bridge: BetterAuthPasskeySecurityBridge = {
    async authorizeRegistration(registration) {
      if (!registration.userVerified) return Object.freeze({ allowed: false });
      const transport = await verifiedPasskeyTransport(
        registration.request,
        input.dependencies,
        input.environment,
      );
      if (transport === null) return Object.freeze({ allowed: false });
      try {
        const resolution = await input.dependencies.principals.resolve(transport.headers);
        if (
          resolution.state !== "authenticated" ||
          !resolution.principal.emailVerified ||
          resolution.principal.userId !== registration.userId ||
          !principalPairIsValid(resolution.principal)
        ) {
          return Object.freeze({ allowed: false });
        }
        const stepUp = evaluateStepUp(
          "account.manage_passkeys",
          resolution.principal.assurance,
          transport.now.getTime(),
        );
        if (!stepUp.allowed) return Object.freeze({ allowed: false });

        const validatedName =
          registration.name === null ? null : validatePasskeyName(registration.name);
        if (validatedName !== null && !validatedName.valid) {
          return Object.freeze({ allowed: false });
        }

        const grantId =
          await input.dependencies.cookies.readOpaqueCeremonyCookie("passkey_enrolment");
        if (grantId === null) return Object.freeze({ allowed: false });
        const consumed = await input.dependencies.security.transaction((transaction) =>
          transaction.passkeyGrants.consume({
            grantId,
            userId: resolution.principal.userId,
            sessionId: resolution.principal.sessionId,
            now: transport.now,
          }),
        );
        if (!consumed) return Object.freeze({ allowed: false });
        await input.dependencies.cookies.clearCeremonyCookie("passkey_enrolment");

        return validatedName === null
          ? Object.freeze({ allowed: true })
          : Object.freeze({ allowed: true, name: validatedName.value.name });
      } catch {
        return Object.freeze({ allowed: false });
      }
    },

    async authorizeAuthentication(authentication) {
      if (
        !authentication.userVerified ||
        !PASSKEY_CREDENTIAL_ID.test(authentication.credentialId)
      ) {
        return false;
      }
      return (
        (await verifiedPasskeyTransport(
          authentication.request,
          input.dependencies,
          input.environment,
        )) !== null
      );
    },
  };
  return Object.freeze(bridge);
}

export function createBetterAuthSessionSecurityBridge(input: {
  readonly dependencies: AuthRuntimeDependencies;
  readonly environment: AuthEnvironment;
}): BetterAuthSessionSecurityBridge {
  const bridge: BetterAuthSessionSecurityBridge = {
    async sessionCreated(session) {
      if (session.authPath !== "/passkey/verify-authentication") return;
      const transport = await verifiedPasskeyTransport(
        session.request,
        input.dependencies,
        input.environment,
      );
      if (transport === null) throw new Error("Passkey session lacked verified request context");

      const existing = await input.dependencies.principals.resolve(transport.headers);
      if (
        existing.state === "authenticated" &&
        existing.principal.sessionId === session.sessionId
      ) {
        throw new Error("Passkey authentication did not rotate the session identifier");
      }

      await input.dependencies.security.transaction((transaction) =>
        transaction.assurance.recordPrimaryAuthentication({
          sessionId: session.sessionId,
          method: "passkey",
          authenticatedAt: session.createdAt,
        }),
      );
      await input.dependencies.audit.emit(
        createAuditContext({
          eventId: await input.dependencies.ids.create("audit_event"),
          requestId: transport.requestId,
          event: "auth.passkey_authenticate",
          outcome: "succeeded",
          reason: "allowed",
          actorId: session.userId,
          targetType: "account",
          networkKey: transport.networkSubject,
          authenticationMethod: "passkey",
          occurredAt: session.createdAt,
        }),
      );
    },
  };
  return Object.freeze(bridge);
}

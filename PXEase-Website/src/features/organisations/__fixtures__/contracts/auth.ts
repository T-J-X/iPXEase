import type { AuthenticationAssurance } from "./security";

/** Compile-only W13 actor double. Never imported by production code. */
export interface OrganisationActorContext {
  readonly principal: Readonly<{
    kind: "browser_session";
    subjectId: string;
    sessionId: string;
    organisationId?: string;
    role?: "owner" | "admin" | "billing" | "member";
  }>;
  readonly userId: string;
  readonly email: string;
  readonly emailVerified: boolean;
  readonly mfaEnrolled: boolean;
  readonly sessionId: string;
  readonly activeOrganisationId: string | null;
  readonly assurance: AuthenticationAssurance;
}

export declare const betterAuthOrganisationGateway: import("../../application/ports").BetterAuthOrganisationGateway;
export declare function getOrganisationActorContext(): Promise<OrganisationActorContext | null>;

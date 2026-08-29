import type { OrganisationActorContext } from "../application/ports";
import type { OrganisationService } from "../application/service";
import type { OrganisationAccountPageModel, OrganisationBillingPageModel } from "./types";

export interface OrganisationQueryBindings {
  readonly service: OrganisationService;
  readonly resolveActor: () => Promise<OrganisationActorContext | null>;
  readonly createRequestId: () => string;
}

export interface OrganisationQueries {
  getAccountPage(): Promise<OrganisationAccountPageModel>;
  getBillingPage(): Promise<OrganisationBillingPageModel>;
}

export function createOrganisationQueries(
  bindings: OrganisationQueryBindings,
): OrganisationQueries {
  return {
    async getAccountPage() {
      try {
        return await bindings.service.getAccountPage(
          await bindings.resolveActor(),
          bindings.createRequestId(),
        );
      } catch {
        return {
          state: "degraded",
          message:
            "Live organisation data is temporarily unavailable. No account or access state has changed.",
          retryable: true,
        };
      }
    },
    async getBillingPage() {
      try {
        return await bindings.service.getBillingPage(
          await bindings.resolveActor(),
          bindings.createRequestId(),
        );
      } catch {
        return {
          state: "degraded",
          message:
            "The billing projection is temporarily unavailable. No subscription state has changed.",
          retryable: true,
        };
      }
    },
  };
}

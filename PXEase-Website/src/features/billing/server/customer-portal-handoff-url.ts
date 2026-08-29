import type { ExternalHandoffDecision } from "@/lib/security/origin";

import type { CustomerPortalHandoffUrl } from "../public/create-customer-portal-handoff";

/**
 * Internal purpose gate for W07 decisions. There is deliberately no public or
 * generic URL constructor: only an already-allowed Paddle portal decision can
 * mint the nominal browser-handoff value.
 */
export function customerPortalHandoffUrlFromDecision(
  decision: ExternalHandoffDecision,
): CustomerPortalHandoffUrl | null {
  if (!decision.allowed || decision.purpose !== "paddle.portal") return null;
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- W07 already validated the exact portal purpose, origin, and path
  return decision.url as CustomerPortalHandoffUrl;
}

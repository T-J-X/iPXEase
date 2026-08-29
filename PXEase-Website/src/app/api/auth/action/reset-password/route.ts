import { evaluateSensitiveRequest } from "@/lib/security/cache-policy";

import { PASSWORD_RESET_DESTINATION } from "@/features/auth/public/action-link-contract";
import {
  createAuthActionRedirect,
  readAuthActionReference,
} from "@/features/auth/server/action-link-response";
import { getAuthApplication } from "@/features/auth/server/application-provider";

export const dynamic = "force-dynamic";

export async function GET(request: Request): Promise<Response> {
  if (!evaluateSensitiveRequest(request.headers).allowed) {
    return createAuthActionRedirect(PASSWORD_RESET_DESTINATION);
  }
  try {
    const referenceId = readAuthActionReference(request);
    if (referenceId === null) return createAuthActionRedirect(PASSWORD_RESET_DESTINATION);
    const outcome = await (
      await getAuthApplication()
    ).exchangePasswordResetReference(request, referenceId);
    return createAuthActionRedirect(outcome.destination);
  } catch {
    return createAuthActionRedirect(PASSWORD_RESET_DESTINATION);
  }
}

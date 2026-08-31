import { evaluateSensitiveRequest } from "@/lib/security/cache-policy";

import { EMAIL_VERIFICATION_DESTINATION } from "@/features/auth/public/action-link-contract";
import {
  createAuthActionRedirect,
  readAuthActionReference,
} from "@/features/auth/server/action-link-response";
import { getAuthApplication } from "@/features/auth/server/application-provider";

export const dynamic = "force-dynamic";

export async function GET(request: Request): Promise<Response> {
  if (!evaluateSensitiveRequest(request.headers).allowed) {
    return createAuthActionRedirect(EMAIL_VERIFICATION_DESTINATION);
  }
  try {
    const referenceId = readAuthActionReference(request);
    if (referenceId === null) return createAuthActionRedirect(EMAIL_VERIFICATION_DESTINATION);
    const outcome = await (
      await getAuthApplication()
    ).consumeEmailVerificationReference(request, referenceId);
    return createAuthActionRedirect(outcome.destination);
  } catch {
    return createAuthActionRedirect(EMAIL_VERIFICATION_DESTINATION);
  }
}

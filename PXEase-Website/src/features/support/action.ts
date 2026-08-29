"use server";

import { createRequestId } from "@/lib/observability/request-id";
import { mapSecurityFailure, problemActionResult } from "@/lib/security/safe-problem";

import type { SupportActionState, SupportActionSuccess } from "./types";

/**
 * Phase A deliberately has no production data-collection composition root.
 * W00 must bind executeSupportSubmission only after the W03 privacy approval,
 * W05 persistence, W07 distributed rate-limit/origin, W19 email, and W20
 * request-identity seams exist together on C1.
 */
export async function submitSupportRequest(
  _previousState: SupportActionState,
  _formData: FormData,
): Promise<SupportActionState> {
  const requestId = createRequestId();
  return problemActionResult<SupportActionSuccess>(
    mapSecurityFailure("dependency_unavailable", requestId),
  );
}

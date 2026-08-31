import type { LegalDocument } from "@/content/legal";

export type LegalPublicationReason =
  "record-missing" | "approval-not-current" | "approval-mismatch" | "approved-copy-missing";

export type LegalPublicationDecision =
  | Readonly<{ publish: true; document: LegalDocument }>
  | Readonly<{
      publish: false;
      document?: LegalDocument;
      reason: LegalPublicationReason;
    }>;

/**
 * Consumer-side fail-closed guard. W03 remains the authority for legal status;
 * this boundary additionally requires the exact approved record and its body.
 */
export function resolveLegalPublication(
  document: LegalDocument | undefined,
  currentApproval: LegalDocument | null,
  hasApprovedCopy: boolean,
): LegalPublicationDecision {
  if (!document) return Object.freeze({ publish: false, reason: "record-missing" });
  if (!currentApproval) {
    return Object.freeze({
      publish: false,
      document,
      reason: "approval-not-current",
    });
  }
  if (
    currentApproval.slug !== document.slug ||
    currentApproval.version !== document.version ||
    currentApproval.sourcePath !== document.sourcePath
  ) {
    return Object.freeze({
      publish: false,
      document,
      reason: "approval-mismatch",
    });
  }
  if (!hasApprovedCopy) {
    return Object.freeze({
      publish: false,
      document,
      reason: "approved-copy-missing",
    });
  }
  return Object.freeze({ publish: true, document: currentApproval });
}

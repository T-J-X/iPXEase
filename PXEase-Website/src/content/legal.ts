import { z } from "zod";

import { routeIdSchema } from "./route-ids";
import {
  isoDateSchema,
  nonEmptyStringSchema,
  repositoryPathSchema,
} from "./schema";

export const legalDocumentSlugSchema = z.enum(["privacy", "terms", "eula", "refunds"]);
export type LegalDocumentSlug = z.infer<typeof legalDocumentSlugSchema>;

export const legalDocumentStatusSchema = z.enum(["draft", "approved", "expired"]);

const qualifiedApproverSchema = z
  .object({
    name: nonEmptyStringSchema,
    role: nonEmptyStringSchema,
    qualification: nonEmptyStringSchema,
    approvedAt: isoDateSchema,
  })
  .strict();

export const legalDocumentSchema = z
  .object({
    slug: legalDocumentSlugSchema,
    routeId: routeIdSchema,
    title: nonEmptyStringSchema,
    sourcePath: repositoryPathSchema,
    status: legalDocumentStatusSchema,
    version: nonEmptyStringSchema,
    effectiveDate: isoDateSchema.nullable(),
    lastReviewedDate: isoDateSchema.nullable(),
    nextReviewDate: isoDateSchema.nullable(),
    qualifiedApprover: qualifiedApproverSchema.nullable(),
    approvalRequirement: nonEmptyStringSchema,
  })
  .strict()
  .superRefine((document, context) => {
    if (document.status === "approved") {
      if (!document.effectiveDate || !document.lastReviewedDate || !document.nextReviewDate) {
        context.addIssue({
          code: "custom",
          message: "Approved legal documents require effective and review dates",
        });
      }
      if (!document.qualifiedApprover) {
        context.addIssue({
          code: "custom",
          message: "Approved legal documents require a named qualified approver",
          path: ["qualifiedApprover"],
        });
      }
    }
    if (document.status !== "approved" && document.qualifiedApprover) {
      context.addIssue({
        code: "custom",
        message: "Draft or expired records cannot retain an active approval identity",
        path: ["qualifiedApprover"],
      });
    }
  });

export type LegalDocument = z.infer<typeof legalDocumentSchema>;

export const legalDocuments = z.array(legalDocumentSchema).parse([
  {
    slug: "privacy",
    routeId: "legal-privacy",
    title: "Privacy notice",
    sourcePath: "content/legal/privacy.draft.md",
    status: "draft",
    version: "0.0-draft.1",
    effectiveDate: null,
    lastReviewedDate: null,
    nextReviewDate: null,
    qualifiedApprover: null,
    approvalRequirement:
      "Name a qualified UK privacy reviewer and approve controller, processor, retention, rights, international-transfer and contact terms.",
  },
  {
    slug: "terms",
    routeId: "legal-terms",
    title: "Website and product terms",
    sourcePath: "content/legal/terms.draft.md",
    status: "draft",
    version: "0.0-draft.1",
    effectiveDate: null,
    lastReviewedDate: null,
    nextReviewDate: null,
    qualifiedApprover: null,
    approvalRequirement:
      "Name a qualified UK commercial reviewer and approve consumer, business, merchant-of-record, account and liability terms.",
  },
  {
    slug: "eula",
    routeId: "legal-eula",
    title: "End-user licence agreement",
    sourcePath: "content/legal/eula.draft.md",
    status: "draft",
    version: "0.0-draft.1",
    effectiveDate: null,
    lastReviewedDate: null,
    nextReviewDate: null,
    qualifiedApprover: null,
    approvalRequirement:
      "Name a qualified software-licensing reviewer and define perpetual, updates, commercial use, device, member, transfer, offline and termination rights.",
  },
  {
    slug: "refunds",
    routeId: "legal-refunds",
    title: "Trial, cancellation and refunds policy",
    sourcePath: "content/legal/refunds.draft.md",
    status: "draft",
    version: "0.0-draft.1",
    effectiveDate: null,
    lastReviewedDate: null,
    nextReviewDate: null,
    qualifiedApprover: null,
    approvalRequirement:
      "Name a qualified UK consumer-law reviewer and approve digital-content consent, cancellation, refund, chargeback and entitlement effects with Paddle responsibilities separated.",
  },
]);

const legalDocumentBySlug = new Map(legalDocuments.map((document) => [document.slug, document]));

export function getLegalDocument(slug: LegalDocumentSlug): LegalDocument {
  const document = legalDocumentBySlug.get(slug);
  if (!document) throw new Error(`Unknown legal document ${slug}`);
  return document;
}

export function getApprovedLegalDocument(
  slug: LegalDocumentSlug,
  at: Date = new Date(),
): LegalDocument | null {
  const document = getLegalDocument(slug);
  if (
    document.status !== "approved" ||
    !document.effectiveDate ||
    !document.nextReviewDate ||
    !document.qualifiedApprover
  ) {
    return null;
  }
  const calendarDate = at.toISOString().slice(0, 10);
  if (document.effectiveDate > calendarDate || document.nextReviewDate <= calendarDate) return null;
  return document;
}

export function listApprovedLegalDocuments(at: Date = new Date()): LegalDocument[] {
  return legalDocuments.filter(
    (document) => getApprovedLegalDocument(document.slug, at) !== null,
  );
}

if (new Set(legalDocuments.map((document) => document.slug)).size !== legalDocuments.length) {
  throw new Error("Legal registry contains duplicate slugs");
}

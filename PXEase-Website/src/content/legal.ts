import { z } from "zod";

import { routeIdSchema } from "./route-ids";
import { isoDateSchema, nonEmptyStringSchema, repositoryPathSchema } from "./schema";

export const legalDocumentSlugSchema = z.enum([
  "privacy",
  "terms",
  "eula",
  "refunds",
  "third-party-notices",
]);
export type LegalDocumentSlug = z.infer<typeof legalDocumentSlugSchema>;

export const legalDocumentStatusSchema = z.enum(["draft", "approved", "expired"]);

const qualifiedApproverSchema = z.strictObject({
  name: nonEmptyStringSchema,
  role: nonEmptyStringSchema,
  qualification: nonEmptyStringSchema,
  approvedAt: isoDateSchema,
});

export const legalDocumentSchema = z
  .strictObject({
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
  {
    slug: "third-party-notices",
    routeId: "legal-third-party-notices",
    title: "Third-party notices",
    sourcePath: "content/legal/third-party-notices.draft.md",
    status: "draft",
    version: "0.0-draft.1",
    effectiveDate: null,
    lastReviewedDate: null,
    nextReviewDate: null,
    qualifiedApprover: null,
    approvalRequirement:
      "Name a qualified software-licensing reviewer and approve an exact release-bound body only after its generated inventory, embedded notice index, runtime manifest, any required corresponding-source ZIP, and W05/W18 digest contracts all match.",
  },
]);

const sha256Schema = z.string().regex(/^[a-f0-9]{64}$/);

export const legalDocumentBodyReferenceSchema = z.strictObject({
  slug: legalDocumentSlugSchema,
  version: nonEmptyStringSchema,
  sourcePath: repositoryPathSchema,
  sourceSha256: sha256Schema,
  status: legalDocumentStatusSchema,
});

export type LegalDocumentBodyReference = z.infer<typeof legalDocumentBodyReferenceSchema>;

export const legalDocumentBodyReferences = z.array(legalDocumentBodyReferenceSchema).parse([
  {
    slug: "third-party-notices",
    version: "0.0-draft.1",
    sourcePath: "content/legal/third-party-notices.draft.md",
    sourceSha256: "6240d504e699245d3e46922ff60bbf8883357e83d5dcd605d2869b3fda53cc48",
    status: "draft",
  },
]);

const legalDocumentBySlug = new Map(legalDocuments.map((document) => [document.slug, document]));
const legalDocumentBodyBySlug = new Map(
  legalDocumentBodyReferences.map((reference) => [reference.slug, reference]),
);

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
  return legalDocuments.filter((document) => getApprovedLegalDocument(document.slug, at) !== null);
}

export function getLegalDocumentBodyReference(
  slug: LegalDocumentSlug,
): LegalDocumentBodyReference | null {
  return legalDocumentBodyBySlug.get(slug) ?? null;
}

export function getApprovedLegalDocumentBodyReference(
  slug: LegalDocumentSlug,
  at: Date = new Date(),
): LegalDocumentBodyReference | null {
  const document = getApprovedLegalDocument(slug, at);
  const reference = getLegalDocumentBodyReference(slug);
  if (
    !document ||
    !reference ||
    reference.status !== "approved" ||
    reference.version !== document.version ||
    reference.sourcePath !== document.sourcePath
  ) {
    return null;
  }
  return reference;
}

if (new Set(legalDocuments.map((document) => document.slug)).size !== legalDocuments.length) {
  throw new Error("Legal registry contains duplicate slugs");
}

if (
  new Set(legalDocumentBodyReferences.map((reference) => reference.slug)).size !==
  legalDocumentBodyReferences.length
) {
  throw new Error("Legal body registry contains duplicate slugs");
}

import { z } from "zod";

import inventorySource from "../../content/legal/generated/third-party-notices.inventory.json";
import {
  getLegalDocument,
  getLegalDocumentBodyReference,
  legalDocumentSchema,
  type LegalDocument,
  type LegalDocumentBodyReference,
} from "./legal";
import { routeIdSchema } from "./route-ids";
import {
  httpsUrlSchema,
  isoDateSchema,
  isoDateTimeSchema,
  nonEmptyStringSchema,
  publicPathSchema,
  repositoryPathSchema,
} from "./schema";

// cspell:ignore purl vendored

const sha256Schema = z.string().regex(/^[a-f0-9]{64}$/);
const sourceRevisionSchema = z.string().regex(/^[a-f0-9]{40}$/);
const recordIdSchema = z.string().regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/);

export const thirdPartyNoticeSourceInputSchema = z
  .strictObject({
    id: recordIdSchema,
    application: z.enum(["website", "native"]),
    kind: z.enum([
      "package-lock",
      "generator",
      "generated-sbom",
      "notice-source",
      "verifier",
      "runtime-manifest",
      "source-archive-tool",
      "licence-directory",
    ]),
    sourceRevision: sourceRevisionSchema,
    path: repositoryPathSchema,
    sha256: sha256Schema.nullable(),
    status: z.enum(["verified", "missing", "digest-pending"]),
  })
  .superRefine((input, context) => {
    if (input.status === "verified" && input.sha256 === null) {
      context.addIssue({
        code: "custom",
        message: "Verified source inputs require a SHA-256 digest",
        path: ["sha256"],
      });
    }
    if (input.status !== "verified" && input.sha256 !== null) {
      context.addIssue({
        code: "custom",
        message: "Missing or digest-pending source inputs cannot claim a SHA-256 digest",
        path: ["sha256"],
      });
    }
  });

export const thirdPartyNoticeApplicationIdentitySchema = z.strictObject({
  applicationId: recordIdSchema,
  displayName: nonEmptyStringSchema,
  kind: z.enum(["website", "native"]),
  sourceRevision: sourceRevisionSchema,
  version: nonEmptyStringSchema,
  buildVersion: nonEmptyStringSchema.nullable(),
  sealStatus: z.enum(["unsealed", "sealed"]),
  releaseId: recordIdSchema.nullable(),
  artifactSha256: sha256Schema.nullable(),
  sbomSha256: sha256Schema.nullable(),
  embeddedNoticeIndexSha256: sha256Schema.nullable(),
  runtimeManifestSha256: sha256Schema.nullable(),
  historicalNames: z.array(nonEmptyStringSchema),
});

const digestContractSchema = z.strictObject({
  version: nonEmptyStringSchema,
  digest: sha256Schema,
});

export const thirdPartyNoticeReleaseBindingSchema = z
  .strictObject({
    applicationId: recordIdSchema,
    releaseId: recordIdSchema,
    releaseVersion: nonEmptyStringSchema,
    buildVersion: nonEmptyStringSchema,
    artifactSha256: sha256Schema,
    embeddedNoticeIndexSha256: sha256Schema,
    runtimeManifestSha256: sha256Schema,
    correspondingSourceRequired: z.boolean(),
    correspondingSourceZipSha256: sha256Schema.nullable(),
    w05Contract: digestContractSchema,
    w18Contract: digestContractSchema,
  })
  .superRefine((binding, context) => {
    if (!binding.correspondingSourceRequired && binding.correspondingSourceZipSha256) {
      context.addIssue({
        code: "custom",
        message: "A release without a corresponding-source requirement cannot bind a source ZIP",
        path: ["correspondingSourceZipSha256"],
      });
    }
  });

export const thirdPartyNoticeDistributionScopeSchema = z.enum([
  "website-deployment-runtime",
  "website-build-only",
  "native-shipped-runtime",
  "native-conditional-runtime",
  "native-build-only",
  "test-qualification-only",
  "corresponding-source-only",
]);

const shippedDistributionScopes = new Set<z.infer<typeof thirdPartyNoticeDistributionScopeSchema>>([
  "website-deployment-runtime",
  "native-shipped-runtime",
  "native-conditional-runtime",
]);

export const thirdPartyNoticeFileReferenceSchema = z.strictObject({
  id: recordIdSchema,
  path: repositoryPathSchema,
  sha256: sha256Schema,
});

export const thirdPartyNoticePublicReferenceSchema = z.strictObject({
  id: recordIdSchema,
  kind: z.enum(["notice", "source"]),
  label: nonEmptyStringSchema,
  href: publicPathSchema,
  sha256: sha256Schema,
  reviewStatus: z.enum(["pending", "reviewed"]),
});

const thirdPartyNoticeSourceIdentitySchema = z
  .strictObject({
    upstreamUrl: httpsUrlSchema,
    revision: nonEmptyStringSchema.nullable(),
    tag: nonEmptyStringSchema.nullable(),
    archiveSha256: sha256Schema.nullable(),
    sourceTreeSha256: sha256Schema.nullable(),
  })
  .superRefine((source, context) => {
    if (!source.revision && !source.tag) {
      context.addIssue({
        code: "custom",
        message: "Component source identity requires a revision or tag",
      });
    }
    if (!source.archiveSha256 && !source.sourceTreeSha256) {
      context.addIssue({
        code: "custom",
        message: "Component source identity requires an archive or source-tree digest",
      });
    }
  });

const thirdPartyNoticeProvenanceSchema = z.strictObject({
  sourceInputIds: z.array(recordIdSchema).min(1),
  reachability: z.enum([
    "shipped",
    "conditional",
    "build-only",
    "test-qualification-only",
    "corresponding-source-only",
  ]),
  reachabilityEvidenceInputIds: z.array(recordIdSchema).min(1),
  inputIdentitySha256: sha256Schema,
});

const thirdPartyNoticeSourceOfferSchema = z
  .strictObject({
    disposition: z.enum(["not-required", "required-pending", "required-sealed"]),
    evidenceInputIds: z.array(recordIdSchema),
  })
  .superRefine((sourceOffer, context) => {
    if (
      sourceOffer.disposition === "required-sealed" &&
      sourceOffer.evidenceInputIds.length === 0
    ) {
      context.addIssue({
        code: "custom",
        message: "A sealed corresponding-source disposition requires evidence input IDs",
        path: ["evidenceInputIds"],
      });
    }
  });

export const thirdPartyNoticeComponentSchema = z
  .strictObject({
    id: recordIdSchema,
    applicationId: recordIdSchema,
    ecosystem: z.enum([
      "npm",
      "swift-package-manager",
      "native-binary",
      "vendored-source",
      "system",
      "other",
    ]),
    purl: z
      .string()
      .regex(/^pkg:[a-z0-9.+-]+\/\S+$/)
      .nullable(),
    packageName: nonEmptyStringSchema,
    version: nonEmptyStringSchema,
    publicationClass: z.enum(["shipped", "non-shipped"]),
    distributionScopes: z.array(thirdPartyNoticeDistributionScopeSchema).min(1),
    licenceExpression: nonEmptyStringSchema,
    licenceTextReferences: z.array(thirdPartyNoticeFileReferenceSchema).min(1),
    requiredNoticeReferences: z.array(thirdPartyNoticeFileReferenceSchema).min(1),
    copyrightOrNotice: nonEmptyStringSchema,
    sourceIdentity: thirdPartyNoticeSourceIdentitySchema,
    sourceOffer: thirdPartyNoticeSourceOfferSchema,
    provenance: thirdPartyNoticeProvenanceSchema,
    publicReferences: z.array(thirdPartyNoticePublicReferenceSchema),
  })
  .superRefine((component, context) => {
    const hasShippedScope = component.distributionScopes.some((scope) =>
      shippedDistributionScopes.has(scope),
    );
    if ((component.publicationClass === "shipped") !== hasShippedScope) {
      context.addIssue({
        code: "custom",
        message: "Publication class must match the component distribution scopes",
        path: ["publicationClass"],
      });
    }
    if (["npm", "swift-package-manager"].includes(component.ecosystem) && component.purl === null) {
      context.addIssue({
        code: "custom",
        message: "Package ecosystems require a stable package URL identity",
        path: ["purl"],
      });
    }
    const referenceIds = [
      ...component.licenceTextReferences,
      ...component.requiredNoticeReferences,
      ...component.publicReferences,
    ].map((reference) => reference.id);
    if (new Set(referenceIds).size !== referenceIds.length) {
      context.addIssue({
        code: "custom",
        message: "Component reference IDs must be unique",
      });
    }
    const shippedReachability = ["shipped", "conditional"].includes(
      component.provenance.reachability,
    );
    if ((component.publicationClass === "shipped") !== shippedReachability) {
      context.addIssue({
        code: "custom",
        message: "Reachability evidence must match the publication class",
        path: ["provenance", "reachability"],
      });
    }
  });

export const thirdPartyNoticePublicComponentSchema = z.strictObject({
  id: recordIdSchema,
  ecosystem: z.enum([
    "npm",
    "swift-package-manager",
    "native-binary",
    "vendored-source",
    "system",
    "other",
  ]),
  purl: z
    .string()
    .regex(/^pkg:[a-z0-9.+-]+\/\S+$/)
    .nullable(),
  packageName: nonEmptyStringSchema,
  version: nonEmptyStringSchema,
  distributionScopes: z.array(thirdPartyNoticeDistributionScopeSchema).min(1),
  licenceExpression: nonEmptyStringSchema,
  copyrightOrNotice: nonEmptyStringSchema,
  references: z.array(
    thirdPartyNoticePublicReferenceSchema.extend({ reviewStatus: z.literal("reviewed") }),
  ),
});

const inventoryReviewSchema = z
  .strictObject({
    status: z.enum(["unreviewed", "approved", "expired"]),
    reviewedAt: isoDateTimeSchema.nullable(),
    effectiveDate: isoDateSchema.nullable(),
    nextReviewDate: isoDateSchema.nullable(),
    qualifiedApprover: z
      .strictObject({
        name: nonEmptyStringSchema,
        role: nonEmptyStringSchema,
        qualification: nonEmptyStringSchema,
        approvedAt: isoDateSchema,
      })
      .nullable(),
  })
  .superRefine((review, context) => {
    if (
      review.status === "approved" &&
      (!review.reviewedAt ||
        !review.effectiveDate ||
        !review.nextReviewDate ||
        !review.qualifiedApprover)
    ) {
      context.addIssue({
        code: "custom",
        message: "Approved inventories require current review dates and a qualified approver",
      });
    }
    if (review.status !== "approved" && review.qualifiedApprover) {
      context.addIssue({
        code: "custom",
        message: "Unreviewed or expired inventories cannot retain an active approval identity",
        path: ["qualifiedApprover"],
      });
    }
  });

export const thirdPartyNoticeInventorySchema = z
  .strictObject({
    schemaVersion: z.literal("1"),
    $comment: z.literal("cspell:ignoreRegExp /xcodeproj|xcworkspace|xcshareddata|swiftpm/g"),
    id: recordIdSchema,
    status: z.enum(["unavailable", "generated", "reviewed", "approved"]),
    generatedAt: isoDateTimeSchema.nullable(),
    generator: z
      .strictObject({
        id: recordIdSchema,
        version: nonEmptyStringSchema,
        sha256: sha256Schema,
      })
      .nullable(),
    sourceInputs: z.array(thirdPartyNoticeSourceInputSchema).min(1),
    applications: z.array(thirdPartyNoticeApplicationIdentitySchema).min(1),
    releaseBinding: thirdPartyNoticeReleaseBindingSchema.nullable(),
    components: z.array(thirdPartyNoticeComponentSchema),
    componentCount: z.number().int().nonnegative(),
    review: inventoryReviewSchema,
    unresolvedRequirements: z.array(nonEmptyStringSchema),
  })
  .superRefine((inventory, context) => {
    if (inventory.componentCount !== inventory.components.length) {
      context.addIssue({
        code: "custom",
        message: "Component count must equal the generated component records",
        path: ["componentCount"],
      });
    }
    if (inventory.status === "approved" && (!inventory.generatedAt || !inventory.generator)) {
      context.addIssue({
        code: "custom",
        message: "Approved inventories require deterministic generator identity",
      });
    }
    if (inventory.status === "approved" && inventory.unresolvedRequirements.length > 0) {
      context.addIssue({
        code: "custom",
        message: "Approved inventories cannot retain unresolved requirements",
        path: ["unresolvedRequirements"],
      });
    }
    const registryIds = [
      ["sourceInputs", inventory.sourceInputs.map((input) => input.id)],
      ["applications", inventory.applications.map((application) => application.applicationId)],
      ["components", inventory.components.map((component) => component.id)],
    ] as const;
    for (const [path, ids] of registryIds) {
      if (new Set(ids).size !== ids.length) {
        context.addIssue({
          code: "custom",
          message: `${path} IDs must be unique`,
          path: [path],
        });
      }
    }
  });

export type ThirdPartyNoticeInventory = z.infer<typeof thirdPartyNoticeInventorySchema>;
export type ThirdPartyNoticeReleaseBinding = z.infer<typeof thirdPartyNoticeReleaseBindingSchema>;

export const thirdPartyNoticeBodySchema = z
  .strictObject({
    slug: z.literal("third-party-notices"),
    routeId: z.literal("legal-third-party-notices"),
    version: nonEmptyStringSchema,
    status: z.enum(["draft", "approved", "expired"]),
    sourcePath: repositoryPathSchema,
    sourceSha256: sha256Schema,
    inventoryId: recordIdSchema,
    inventorySha256: sha256Schema,
    releaseId: recordIdSchema.nullable(),
    sections: z.array(
      z.strictObject({
        id: recordIdSchema,
        heading: nonEmptyStringSchema,
        body: z.array(nonEmptyStringSchema).min(1),
      }),
    ),
    privacyCrossReference: z.null(),
  })
  .superRefine((body, context) => {
    if (body.status === "approved" && (!body.releaseId || body.sections.length === 0)) {
      context.addIssue({
        code: "custom",
        message: "Approved notice bodies require a release identity and reviewed sections",
      });
    }
  });

export type ThirdPartyNoticeBody = z.infer<typeof thirdPartyNoticeBodySchema>;

export const thirdPartyNoticeRouteCopy = z
  .strictObject({
    routeId: routeIdSchema,
    eyebrow: nonEmptyStringSchema,
    title: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    statusLabel: nonEmptyStringSchema,
    tableOfContentsLabel: nonEmptyStringSchema,
    privacyCrossReference: z.null(),
    blocked: z.strictObject({
      heading: nonEmptyStringSchema,
      body: nonEmptyStringSchema,
    }),
  })
  .parse({
    routeId: "legal-third-party-notices",
    eyebrow: "Legal · unpublished draft",
    title: "Third-party notices",
    summary:
      "Exact website and native notices will appear only when a generated inventory matches the sealed application or release and receives qualified legal approval.",
    statusLabel: "Unpublished",
    tableOfContentsLabel: "On this page",
    privacyCrossReference: null,
    blocked: {
      heading: "Third-party notices are not published",
      body: "No current, version-bound component inventory has qualified legal approval. Do not present this page as a complete notice set or a source offer. Public distribution of a native build remains blocked until its exact notice bundle and any required corresponding-source ZIP are approved. Privacy, commerce and support-data gates remain separate.",
    },
  });

export const thirdPartyNoticeInventorySourceSha256 =
  "5b735302baa438036d1e15488485f12f6985230d2e8e268eabb684a840107dd4" as const;

export const thirdPartyNoticeInventory = thirdPartyNoticeInventorySchema.parse(inventorySource);

export const thirdPartyNoticeBody = thirdPartyNoticeBodySchema.parse({
  slug: "third-party-notices",
  routeId: "legal-third-party-notices",
  version: "0.0-draft.1",
  status: "draft",
  sourcePath: "content/legal/third-party-notices.draft.md",
  sourceSha256: "6240d504e699245d3e46922ff60bbf8883357e83d5dcd605d2869b3fda53cc48",
  inventoryId: thirdPartyNoticeInventory.id,
  inventorySha256: thirdPartyNoticeInventorySourceSha256,
  releaseId: null,
  sections: [],
  privacyCrossReference: null,
});

export const thirdPartyNoticeExpectedBindingSchema = z.strictObject({
  releaseBinding: thirdPartyNoticeReleaseBindingSchema,
  inventorySha256: sha256Schema,
});

export type ThirdPartyNoticeExpectedBinding = z.infer<typeof thirdPartyNoticeExpectedBindingSchema>;

export const thirdPartyNoticePublicationBlockReasonSchema = z.enum([
  "legal-not-approved",
  "body-reference-not-approved",
  "body-not-approved",
  "body-identity-mismatch",
  "inventory-unavailable",
  "inventory-identity-mismatch",
  "inventory-review-not-current",
  "source-input-unverified",
  "application-identity-unsealed",
  "release-binding-missing",
  "embedded-notice-index-mismatch",
  "runtime-manifest-mismatch",
  "corresponding-source-mismatch",
  "corresponding-source-missing",
  "digest-contract-mismatch",
  "component-record-incomplete",
]);

export const thirdPartyNoticePublicationSchema = z.discriminatedUnion("status", [
  z.strictObject({
    status: z.literal("blocked"),
    routeId: z.literal("legal-third-party-notices"),
    reason: thirdPartyNoticePublicationBlockReasonSchema,
    heading: nonEmptyStringSchema,
    body: nonEmptyStringSchema,
    privacyCrossReference: z.null(),
  }),
  z.strictObject({
    status: z.literal("approved"),
    routeId: z.literal("legal-third-party-notices"),
    legalDocument: legalDocumentSchema,
    body: thirdPartyNoticeBodySchema,
    publicationIdentity: z.strictObject({
      inventoryId: recordIdSchema,
      inventorySha256: sha256Schema,
      releaseId: recordIdSchema,
      generatedAt: isoDateTimeSchema,
      applications: z.array(
        z.strictObject({
          applicationId: recordIdSchema,
          displayName: nonEmptyStringSchema,
          version: nonEmptyStringSchema,
          buildVersion: nonEmptyStringSchema.nullable(),
        }),
      ),
    }),
    components: z.array(thirdPartyNoticePublicComponentSchema).min(1),
    privacyCrossReference: z.null(),
  }),
]);

export type ThirdPartyNoticePublication = z.infer<typeof thirdPartyNoticePublicationSchema>;

export type ThirdPartyNoticePublicationInput = {
  legalDocument: LegalDocument;
  bodyReference: LegalDocumentBodyReference | null;
  body: ThirdPartyNoticeBody;
  inventory: ThirdPartyNoticeInventory;
  inventorySourceSha256: string;
  expectedBinding: ThirdPartyNoticeExpectedBinding | null;
};

function blocked(
  reason: z.infer<typeof thirdPartyNoticePublicationBlockReasonSchema>,
): ThirdPartyNoticePublication {
  return thirdPartyNoticePublicationSchema.parse({
    status: "blocked",
    routeId: "legal-third-party-notices",
    reason,
    ...thirdPartyNoticeRouteCopy.blocked,
    privacyCrossReference: null,
  });
}

function isCurrentApproval(
  effectiveDate: string | null,
  nextReviewDate: string | null,
  at: Date,
): boolean {
  if (!effectiveDate || !nextReviewDate) return false;
  const calendarDate = at.toISOString().slice(0, 10);
  return effectiveDate <= calendarDate && nextReviewDate > calendarDate;
}

function projectReviewedShippedComponents(
  inventory: ThirdPartyNoticeInventory,
): z.infer<typeof thirdPartyNoticePublicComponentSchema>[] {
  const components: z.infer<typeof thirdPartyNoticePublicComponentSchema>[] = [];
  for (const component of inventory.components) {
    if (component.publicationClass === "shipped") {
      components.push(
        thirdPartyNoticePublicComponentSchema.parse({
          id: component.id,
          ecosystem: component.ecosystem,
          purl: component.purl,
          packageName: component.packageName,
          version: component.version,
          distributionScopes: component.distributionScopes,
          licenceExpression: component.licenceExpression,
          copyrightOrNotice: component.copyrightOrNotice,
          references: component.publicReferences.filter(
            (reference) => reference.reviewStatus === "reviewed",
          ),
        }),
      );
    }
  }
  return components;
}

export function verifyThirdPartyNoticePublication(
  input: ThirdPartyNoticePublicationInput,
  at: Date = new Date(),
): ThirdPartyNoticePublication {
  const { legalDocument, bodyReference, body, inventory, expectedBinding } = input;

  if (
    legalDocument.slug !== "third-party-notices" ||
    legalDocument.status !== "approved" ||
    !legalDocument.qualifiedApprover ||
    !isCurrentApproval(legalDocument.effectiveDate, legalDocument.nextReviewDate, at)
  ) {
    return blocked("legal-not-approved");
  }
  if (!bodyReference || bodyReference.status !== "approved") {
    return blocked("body-reference-not-approved");
  }
  if (body.status !== "approved") return blocked("body-not-approved");
  if (
    bodyReference.slug !== legalDocument.slug ||
    bodyReference.version !== legalDocument.version ||
    bodyReference.sourcePath !== legalDocument.sourcePath ||
    body.version !== bodyReference.version ||
    body.sourcePath !== bodyReference.sourcePath ||
    body.sourceSha256 !== bodyReference.sourceSha256
  ) {
    return blocked("body-identity-mismatch");
  }
  if (inventory.status !== "approved") return blocked("inventory-unavailable");
  const parsedInventory = thirdPartyNoticeInventorySchema.safeParse(inventory);
  if (!parsedInventory.success) return blocked("component-record-incomplete");
  const approvedInventory = parsedInventory.data;
  if (
    body.inventoryId !== approvedInventory.id ||
    body.inventorySha256 !== input.inventorySourceSha256 ||
    expectedBinding?.inventorySha256 !== input.inventorySourceSha256
  ) {
    return blocked("inventory-identity-mismatch");
  }
  if (
    approvedInventory.review.status !== "approved" ||
    !approvedInventory.review.qualifiedApprover ||
    !isCurrentApproval(
      approvedInventory.review.effectiveDate,
      approvedInventory.review.nextReviewDate,
      at,
    )
  ) {
    return blocked("inventory-review-not-current");
  }
  if (approvedInventory.sourceInputs.some((sourceInput) => sourceInput.status !== "verified")) {
    return blocked("source-input-unverified");
  }
  if (
    approvedInventory.applications.some(
      (application) =>
        application.sealStatus !== "sealed" ||
        !application.releaseId ||
        !application.artifactSha256 ||
        (application.kind === "website" && !application.sbomSha256),
    )
  ) {
    return blocked("application-identity-unsealed");
  }

  const releaseBinding = approvedInventory.releaseBinding;
  if (!releaseBinding || !expectedBinding || body.releaseId !== releaseBinding.releaseId) {
    return blocked("release-binding-missing");
  }
  const releaseApplication = approvedInventory.applications.find(
    (application) => application.applicationId === releaseBinding.applicationId,
  );
  if (
    !releaseApplication ||
    releaseApplication.kind !== "native" ||
    releaseApplication.releaseId !== releaseBinding.releaseId ||
    releaseApplication.version !== releaseBinding.releaseVersion ||
    releaseApplication.buildVersion !== releaseBinding.buildVersion ||
    releaseApplication.artifactSha256 !== releaseBinding.artifactSha256
  ) {
    return blocked("application-identity-unsealed");
  }
  if (
    releaseApplication.embeddedNoticeIndexSha256 !== releaseBinding.embeddedNoticeIndexSha256 ||
    releaseBinding.embeddedNoticeIndexSha256 !==
      expectedBinding.releaseBinding.embeddedNoticeIndexSha256
  ) {
    return blocked("embedded-notice-index-mismatch");
  }
  if (
    releaseApplication.runtimeManifestSha256 !== releaseBinding.runtimeManifestSha256 ||
    releaseBinding.runtimeManifestSha256 !== expectedBinding.releaseBinding.runtimeManifestSha256
  ) {
    return blocked("runtime-manifest-mismatch");
  }
  const applicationIds = new Set(
    approvedInventory.applications.map((application) => application.applicationId),
  );
  const sourceInputIds = new Set(
    approvedInventory.sourceInputs.map((sourceInput) => sourceInput.id),
  );
  if (
    approvedInventory.components.length === 0 ||
    approvedInventory.componentCount !== approvedInventory.components.length ||
    approvedInventory.components.some(
      (component) =>
        !applicationIds.has(component.applicationId) ||
        component.provenance.sourceInputIds.some((id) => !sourceInputIds.has(id)) ||
        component.provenance.reachabilityEvidenceInputIds.some((id) => !sourceInputIds.has(id)) ||
        component.sourceOffer.evidenceInputIds.some((id) => !sourceInputIds.has(id)) ||
        component.publicReferences.some((reference) => reference.reviewStatus !== "reviewed") ||
        (component.publicationClass === "shipped" &&
          !component.publicReferences.some((reference) => reference.kind === "notice")) ||
        (component.sourceOffer.disposition === "required-sealed" &&
          !component.publicReferences.some((reference) => reference.kind === "source")),
    )
  ) {
    return blocked("component-record-incomplete");
  }
  const componentRequiresSource = approvedInventory.components.some(
    (component) => component.sourceOffer.disposition !== "not-required",
  );
  if (
    componentRequiresSource !== releaseBinding.correspondingSourceRequired ||
    releaseBinding.correspondingSourceRequired !==
      expectedBinding.releaseBinding.correspondingSourceRequired
  ) {
    return blocked("corresponding-source-mismatch");
  }
  if (
    componentRequiresSource &&
    (approvedInventory.components.some(
      (component) =>
        component.sourceOffer.disposition !== "not-required" &&
        component.sourceOffer.disposition !== "required-sealed",
    ) ||
      !releaseBinding.correspondingSourceZipSha256 ||
      releaseBinding.correspondingSourceZipSha256 !==
        expectedBinding.releaseBinding.correspondingSourceZipSha256)
  ) {
    return blocked("corresponding-source-missing");
  }
  if (
    releaseBinding.releaseId !== expectedBinding.releaseBinding.releaseId ||
    releaseBinding.artifactSha256 !== expectedBinding.releaseBinding.artifactSha256 ||
    releaseBinding.w05Contract.version !== expectedBinding.releaseBinding.w05Contract.version ||
    releaseBinding.w05Contract.digest !== expectedBinding.releaseBinding.w05Contract.digest ||
    releaseBinding.w18Contract.version !== expectedBinding.releaseBinding.w18Contract.version ||
    releaseBinding.w18Contract.digest !== expectedBinding.releaseBinding.w18Contract.digest
  ) {
    return blocked("digest-contract-mismatch");
  }
  const publicComponents = projectReviewedShippedComponents(approvedInventory);
  if (publicComponents.length === 0) return blocked("component-record-incomplete");

  return thirdPartyNoticePublicationSchema.parse({
    status: "approved",
    routeId: "legal-third-party-notices",
    legalDocument,
    body,
    publicationIdentity: {
      inventoryId: approvedInventory.id,
      inventorySha256: input.inventorySourceSha256,
      releaseId: releaseBinding.releaseId,
      generatedAt: approvedInventory.generatedAt,
      applications: approvedInventory.applications.map((application) => ({
        applicationId: application.applicationId,
        displayName: application.displayName,
        version: application.version,
        buildVersion: application.buildVersion,
      })),
    },
    components: publicComponents,
    privacyCrossReference: null,
  });
}

export function selectThirdPartyNoticePublication(
  at: Date = new Date(),
): ThirdPartyNoticePublication {
  return verifyThirdPartyNoticePublication(
    {
      legalDocument: getLegalDocument("third-party-notices"),
      bodyReference: getLegalDocumentBodyReference("third-party-notices"),
      body: thirdPartyNoticeBody,
      inventory: thirdPartyNoticeInventory,
      inventorySourceSha256: thirdPartyNoticeInventorySourceSha256,
      expectedBinding: null,
    },
    at,
  );
}

export function getApprovedThirdPartyNoticeBody(
  at: Date = new Date(),
): ThirdPartyNoticeBody | null {
  const publication = selectThirdPartyNoticePublication(at);
  return publication.status === "approved" ? publication.body : null;
}

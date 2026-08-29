import { z } from "zod";

const metadataSchema = z.record(z.string(), z.unknown());
const isoTimestamp = z.string().datetime({ offset: true });
const nullableTimestamp = isoTimestamp.nullable();
const resourceIdentifierSchema = z.object({
  id: z.string().min(1).max(255),
  type: z.string().min(1).max(64),
});
const relationshipSchema = z.object({
  data: resourceIdentifierSchema.nullable(),
});

export const keygenErrorDocumentSchema = z.object({
  errors: z
    .array(
      z.object({
        title: z.string().max(512).optional(),
        detail: z.string().max(4_096).optional(),
        code: z.string().max(128).optional(),
        source: z
          .object({
            pointer: z.string().max(512).optional(),
            parameter: z.string().max(512).optional(),
          })
          .optional(),
      }),
    )
    .min(1)
    .max(50),
});

const keygenLicenceAttributesSchema = z
  .object({
    name: z.string().max(255).nullable().optional(),
    expiry: nullableTimestamp,
    status: z.enum(["ACTIVE", "INACTIVE", "EXPIRING", "EXPIRED", "SUSPENDED", "BANNED"]),
    protected: z.boolean(),
    suspended: z.boolean(),
    scheme: z.string().max(128).nullable(),
    strict: z.boolean(),
    floating: z.boolean(),
    maxMachines: z.number().int().nonnegative().nullable(),
    metadata: metadataSchema,
    created: isoTimestamp,
    updated: isoTimestamp,
  })
  .strict();

const keygenLicenceRelationshipsSchema = z.object({
  account: relationshipSchema,
  product: relationshipSchema,
  policy: relationshipSchema,
  owner: relationshipSchema.optional(),
  group: relationshipSchema.optional(),
});

export const keygenLicenceResourceSchema = z.object({
  id: z.string().uuid(),
  type: z.literal("licenses"),
  attributes: keygenLicenceAttributesSchema,
  relationships: keygenLicenceRelationshipsSchema,
});

export const keygenSensitiveLicenceResourceSchema = z.object({
  id: z.string().uuid(),
  type: z.literal("licenses"),
  attributes: keygenLicenceAttributesSchema.extend({
    key: z.string().min(6).max(4_096),
  }),
  relationships: keygenLicenceRelationshipsSchema,
});

export const keygenLicenceDocumentSchema = z.object({
  data: keygenLicenceResourceSchema,
});

export const keygenSensitiveLicenceDocumentSchema = z.object({
  data: keygenSensitiveLicenceResourceSchema,
});

export const keygenLicenceListDocumentSchema = z.object({
  data: z.array(keygenLicenceResourceSchema).max(100),
  links: z.record(z.string(), z.unknown()).optional(),
});

export const keygenMachineResourceSchema = z.object({
  id: z.string().uuid(),
  type: z.literal("machines"),
  attributes: z.object({
    fingerprint: z.string().min(1).max(4_096),
    name: z.string().max(255).nullable(),
    platform: z.string().max(255).nullable(),
    hostname: z.string().max(255).nullable().optional(),
    lastHeartbeat: nullableTimestamp.optional(),
    metadata: metadataSchema,
    created: isoTimestamp,
    updated: isoTimestamp,
  }),
  relationships: z.object({
    license: relationshipSchema,
  }),
});

export const keygenMachineDocumentSchema = z.object({
  data: keygenMachineResourceSchema,
});

export const keygenMachineListDocumentSchema = z.object({
  data: z.array(keygenMachineResourceSchema).max(100),
  links: z.record(z.string(), z.unknown()).optional(),
});

export const keygenPolicyResourceSchema = z.object({
  id: z.string().uuid(),
  type: z.literal("policies"),
  attributes: z.object({
    name: z.string().min(1).max(255),
    duration: z.number().int().positive().nullable(),
    strict: z.boolean(),
    floating: z.boolean(),
    protected: z.boolean(),
    maxMachines: z.number().int().nonnegative().nullable(),
    requireVersionScope: z.boolean(),
    requireCheckIn: z.boolean(),
    machineUniquenessStrategy: z.string().max(128),
    expirationStrategy: z.string().max(128),
    expirationBasis: z.string().max(128),
    overageStrategy: z.string().max(128),
    authenticationStrategy: z.string().max(128),
    scheme: z.string().max(128).nullable(),
    metadata: metadataSchema,
    created: isoTimestamp,
    updated: isoTimestamp,
  }),
  relationships: z.object({
    product: relationshipSchema,
  }),
});

export const keygenPolicyDocumentSchema = z.object({
  data: keygenPolicyResourceSchema,
});

export const keygenProductResourceSchema = z.object({
  id: z.string().uuid(),
  type: z.literal("products"),
  attributes: z.object({
    name: z.string().min(1).max(255),
    code: z.string().max(255).nullable().optional(),
    metadata: metadataSchema,
    created: isoTimestamp,
    updated: isoTimestamp,
  }),
});

export const keygenProductDocumentSchema = z.object({
  data: keygenProductResourceSchema,
});

export const keygenEnvironmentResourceSchema = z.object({
  id: z.string().uuid(),
  type: z.literal("environments"),
  attributes: z.object({
    name: z.string().min(1).max(255),
    code: z.string().min(1).max(64),
    isolationStrategy: z.enum(["ISOLATED", "SHARED"]),
    created: isoTimestamp,
    updated: isoTimestamp,
  }),
});

export const keygenEnvironmentDocumentSchema = z.object({
  data: keygenEnvironmentResourceSchema,
});

export const keygenLicenceFileDocumentSchema = z.object({
  data: z.object({
    id: z.string().uuid(),
    type: z.literal("license-files"),
    attributes: z.object({
      certificate: z.string().min(64).max(2_000_000),
      algorithm: z.enum([
        "base64+ed25519",
        "base64+ecdsa-p256",
        "base64+rsa-pss-sha256",
        "base64+rsa-sha256",
        "aes-256-gcm+ed25519",
        "aes-256-gcm+ecdsa-p256",
        "aes-256-gcm+rsa-pss-sha256",
        "aes-256-gcm+rsa-sha256",
      ]),
      includes: z.array(z.string().max(64)).max(20),
      ttl: z.number().int().min(3_600),
      expiry: isoTimestamp,
      issued: isoTimestamp,
    }),
  }),
});

export type KeygenLicenceResource = z.infer<typeof keygenLicenceResourceSchema>;
export type KeygenSensitiveLicenceResource = z.infer<typeof keygenSensitiveLicenceResourceSchema>;
export type KeygenMachineResource = z.infer<typeof keygenMachineResourceSchema>;
export type KeygenPolicyResource = z.infer<typeof keygenPolicyResourceSchema>;
export type KeygenEnvironmentResource = z.infer<typeof keygenEnvironmentResourceSchema>;

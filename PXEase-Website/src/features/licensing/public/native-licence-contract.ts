import { z } from "zod";

export const NATIVE_LICENSING_API_ENABLED = false as const;

export const NATIVE_LICENSING_OAUTH_SCOPES = Object.freeze({
  readLicence: "licence:read",
  activateLicence: "licence:activate",
  manageDevices: "device:manage",
} as const);

const opaqueReference = z
  .string()
  .min(1)
  .max(255)
  .regex(/^[A-Za-z0-9._:-]+$/u);
const isoTimestamp = z.iso.datetime({ offset: true });

export const nativeLicenceDtoSchema = z.strictObject({
  version: z.literal(1),
  licence: z.strictObject({
    id: opaqueReference,
    plan: z.enum(["trial", "personal", "pro", "business"]),
    state: z.enum([
      "paid_provisioning",
      "active",
      "past_due_grace",
      "cancel_scheduled",
      "expired",
      "refunded",
      "chargeback_hold",
      "revoked",
      "manual_review",
    ]),
    maskedKey: z.string().max(128).nullable(),
    expiresAt: isoTimestamp.nullable(),
    maximumMajorVersion: z.number().int().positive().nullable(),
    maxDevices: z.number().int().positive(),
    activeDevices: z.number().int().nonnegative(),
    offlineAccess: z.boolean(),
    reconciledAt: isoTimestamp,
  }),
});

export type NativeLicenceDto = Readonly<z.infer<typeof nativeLicenceDtoSchema>>;

export const nativeActivationRequestSchema = z.strictObject({
  requestKey: z
    .string()
    .min(16)
    .max(255)
    .regex(/^[A-Za-z0-9._:-]+$/u),
  fingerprint: z
    .string()
    .min(1)
    .max(4_096)
    .refine((value) => !/[\r\n\0]/u.test(value)),
  device: z.strictObject({
    label: z.string().trim().min(1).max(255),
    platform: z.literal("macos"),
    architecture: z.string().trim().min(1).max(64).nullable(),
  }),
});

export type NativeActivationRequest = Readonly<z.infer<typeof nativeActivationRequestSchema>>;

export const nativeActivationResultSchema = z.discriminatedUnion("status", [
  z.strictObject({
    status: z.literal("activated"),
    deviceId: opaqueReference,
    activatedAt: isoTimestamp,
    lease: z
      .strictObject({
        certificate: z.string().min(1).max(1_000_000),
        algorithm: z.enum([
          "base64+ed25519",
          "base64+ecdsa-p256",
          "base64+rsa-pss-sha256",
          "base64+rsa-sha256",
        ]),
        issuedAt: isoTimestamp,
        expiresAt: isoTimestamp,
        entitlementEndsAt: isoTimestamp,
      })
      .nullable(),
  }),
  z.strictObject({ status: z.literal("duplicate"), deviceId: opaqueReference }),
  z.strictObject({ status: z.literal("limit_reached") }),
  z.strictObject({ status: z.literal("request_conflict") }),
  z.strictObject({
    status: z.literal("queued"),
    retryAfterSeconds: z.number().int().nonnegative().nullable(),
  }),
]);

export type NativeActivationResult = Readonly<z.infer<typeof nativeActivationResultSchema>>;

export const nativeDeviceDeactivationParamsSchema = z.strictObject({
  deviceId: opaqueReference,
  requestKey: z
    .string()
    .min(16)
    .max(255)
    .regex(/^[A-Za-z0-9._:-]+$/u),
});

export type NativeDeviceDeactivationParams = Readonly<
  z.infer<typeof nativeDeviceDeactivationParamsSchema>
>;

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
const isoTimestamp = z.string().datetime({ offset: true });

export const nativeLicenceDtoSchema = z
  .object({
    version: z.literal(1),
    licence: z
      .object({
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
      })
      .strict(),
  })
  .strict();

export type NativeLicenceDto = Readonly<z.infer<typeof nativeLicenceDtoSchema>>;

export const nativeActivationRequestSchema = z
  .object({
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
    device: z
      .object({
        label: z.string().trim().min(1).max(255),
        platform: z.literal("macos"),
        architecture: z.string().trim().min(1).max(64).nullable(),
      })
      .strict(),
  })
  .strict();

export type NativeActivationRequest = Readonly<z.infer<typeof nativeActivationRequestSchema>>;

export const nativeActivationResultSchema = z.discriminatedUnion("status", [
  z
    .object({
      status: z.literal("activated"),
      deviceId: opaqueReference,
      activatedAt: isoTimestamp,
      lease: z
        .object({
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
        .strict()
        .nullable(),
    })
    .strict(),
  z.object({ status: z.literal("duplicate"), deviceId: opaqueReference }).strict(),
  z.object({ status: z.literal("limit_reached") }).strict(),
  z.object({ status: z.literal("request_conflict") }).strict(),
  z
    .object({
      status: z.literal("queued"),
      retryAfterSeconds: z.number().int().nonnegative().nullable(),
    })
    .strict(),
]);

export type NativeActivationResult = Readonly<z.infer<typeof nativeActivationResultSchema>>;

export const nativeDeviceDeactivationParamsSchema = z
  .object({
    deviceId: opaqueReference,
    requestKey: z
      .string()
      .min(16)
      .max(255)
      .regex(/^[A-Za-z0-9._:-]+$/u),
  })
  .strict();

export type NativeDeviceDeactivationParams = Readonly<
  z.infer<typeof nativeDeviceDeactivationParamsSchema>
>;

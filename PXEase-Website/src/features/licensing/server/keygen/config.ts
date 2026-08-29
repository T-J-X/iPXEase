import { enforceLicensingServerOnly } from "../only";
enforceLicensingServerOnly();

import { z } from "zod";

import { LICENCE_PLANS, type LicencePlan } from "../../domain/licensing-types";

export const KEYGEN_API_ORIGIN = "https://api.keygen.sh" as const;
export const KEYGEN_API_VERSION = "1.8" as const;
export const KEYGEN_MEDIA_TYPE = "application/vnd.api+json" as const;

const uuid = z.string().uuid();
const policyIdsSchema = z.object({
  trial: uuid,
  personal: uuid,
  pro: uuid,
  business: uuid,
});

const keygenConfigSchema = z
  .object({
    mode: z.enum(["sandbox", "live"]),
    accountId: uuid,
    productId: uuid,
    environmentId: uuid,
    environmentCode: z
      .string()
      .min(1)
      .max(64)
      .regex(/^[a-z0-9][a-z0-9_-]*$/u),
    environmentToken: z.string().min(20).max(8_192),
    policyIds: policyIdsSchema,
    signatureAlgorithm: z.enum(["ed25519", "ecdsa-p256", "rsa-pss-sha256", "rsa-sha256"]),
    signaturePublicKey: z.string().min(64).max(16_384),
    webhookHost: z
      .string()
      .min(1)
      .max(253)
      .regex(/^[A-Za-z0-9.-]+(?::[0-9]{1,5})?$/u),
    webhookPath: z.string().regex(/^\/[A-Za-z0-9/_-]+$/u),
    liveMutationsEnabled: z.boolean(),
    timeoutMs: z.number().int().min(250).max(15_000),
    maxResponseBytes: z.number().int().min(1_024).max(5_000_000),
  })
  .superRefine((value, context) => {
    if (value.mode === "sandbox" && value.environmentCode !== "sandbox") {
      context.addIssue({
        code: "custom",
        path: ["environmentCode"],
        message: "Sandbox mode requires the isolated sandbox environment code",
      });
    }

    if (value.mode === "live" && value.environmentCode === "sandbox") {
      context.addIssue({
        code: "custom",
        path: ["environmentCode"],
        message: "Live mode cannot use the sandbox environment code",
      });
    }

    if (new Set(Object.values(value.policyIds)).size !== LICENCE_PLANS.length) {
      context.addIssue({
        code: "custom",
        path: ["policyIds"],
        message: "Each launch plan must use a distinct Keygen policy",
      });
    }

    if (
      value.signatureAlgorithm === "ed25519" &&
      !/^[a-fA-F0-9]{64}$/u.test(value.signaturePublicKey)
    ) {
      context.addIssue({
        code: "custom",
        path: ["signaturePublicKey"],
        message: "The Ed25519 verification key must be the 32-byte Keygen hex key",
      });
    }
  });

export type KeygenConfig = Readonly<z.infer<typeof keygenConfigSchema>>;

export function parseKeygenConfig(input: unknown): KeygenConfig {
  const parsed = keygenConfigSchema.parse(input);
  const config = {
    ...parsed,
    policyIds: Object.freeze({ ...parsed.policyIds }),
  };
  Object.defineProperty(config, "environmentToken", {
    value: parsed.environmentToken,
    configurable: false,
    enumerable: false,
    writable: false,
  });
  return Object.freeze(config);
}

export function loadKeygenConfig(environment: NodeJS.ProcessEnv = process.env): KeygenConfig {
  return parseKeygenConfig({
    mode: environment.KEYGEN_MODE,
    accountId: environment.KEYGEN_ACCOUNT_ID,
    productId: environment.KEYGEN_PRODUCT_ID,
    environmentId: environment.KEYGEN_ENVIRONMENT_ID,
    environmentCode: environment.KEYGEN_ENVIRONMENT_CODE,
    environmentToken: environment.KEYGEN_ENVIRONMENT_TOKEN,
    policyIds: {
      trial: environment.KEYGEN_TRIAL_POLICY_ID,
      personal: environment.KEYGEN_PERSONAL_POLICY_ID,
      pro: environment.KEYGEN_PRO_POLICY_ID,
      business: environment.KEYGEN_BUSINESS_POLICY_ID,
    },
    signatureAlgorithm: environment.KEYGEN_SIGNATURE_ALGORITHM ?? "ed25519",
    signaturePublicKey: environment.KEYGEN_SIGNATURE_PUBLIC_KEY,
    webhookHost: environment.KEYGEN_WEBHOOK_HOST,
    webhookPath: environment.KEYGEN_WEBHOOK_PATH ?? "/api/webhooks/keygen",
    liveMutationsEnabled: environment.KEYGEN_ENABLE_LIVE_MUTATIONS === "true",
    timeoutMs: Number(environment.KEYGEN_TIMEOUT_MS ?? "5000"),
    maxResponseBytes: Number(environment.KEYGEN_MAX_RESPONSE_BYTES ?? "1048576"),
  });
}

export function assertKeygenMutationAllowed(config: KeygenConfig): void {
  if (config.mode === "live" && !config.liveMutationsEnabled) {
    throw new KeygenLiveMutationDisabledError();
  }
}

export function keygenPolicyIdForPlan(config: KeygenConfig, plan: LicencePlan): string {
  return config.policyIds[plan];
}

export class KeygenLiveMutationDisabledError extends Error {
  readonly code = "KEYGEN_LIVE_MUTATION_DISABLED";

  constructor() {
    super("Keygen live mutations are disabled");
    this.name = "KeygenLiveMutationDisabledError";
  }
}

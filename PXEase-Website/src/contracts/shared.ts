/** Shared scalar contracts. Values are branded only at compile time. */
declare const contractBrand: unique symbol;

export type Brand<Value, Name extends string> = Value & {
  readonly [contractBrand]: Name;
};

export type UUID = Brand<string, "UUID">;
/** Better Auth 1.7.2 identifiers remain opaque text; application rows use UUIDv7. */
export type UserId = Brand<string, "UserId">;
export type SessionId = Brand<string, "SessionId">;
export type OrganizationId = Brand<string, "OrganizationId">;
export type RequestId = Brand<UUID, "RequestId">;
export type OperationId = Brand<UUID, "OperationId">;
export type AuditEventId = Brand<UUID, "AuditEventId">;
export type WebhookEventId = Brand<UUID, "WebhookEventId">;
export type JobId = Brand<UUID, "JobId">;
export type IsoDateTime = Brand<string, "IsoDateTime">;
export type IsoDate = Brand<string, "IsoDate">;
export type Sha256Digest = Brand<string, "Sha256Digest">;
export type OpaqueReference = Brand<string, "OpaqueReference">;
export type LocaleCode = Brand<string, "LocaleCode">;
export type CurrencyCode = Brand<string, "CurrencyCode">;
export type MoneyMinor = Brand<bigint, "MoneyMinor">;
export type PositiveInteger = Brand<number, "PositiveInteger">;
export type NonNegativeInteger = Brand<number, "NonNegativeInteger">;

export const DEPLOYMENT_ENVIRONMENTS = ["test", "sandbox", "production"] as const;
export type DeploymentEnvironment = (typeof DEPLOYMENT_ENVIRONMENTS)[number];

/** Provider-native namespace; Paddle calls its production environment `live`. */
export type ProviderEnvironment = DeploymentEnvironment | "live";

export type JsonPrimitive = boolean | number | string | null;
export type JsonValue =
  JsonPrimitive | readonly JsonValue[] | { readonly [key: string]: JsonValue };

/** Internal ownership established by trusted server code, never by a client DTO. */
export type OwnerRef =
  | Readonly<{ kind: "user"; userId: UserId }>
  | Readonly<{ kind: "organization"; organizationId: OrganizationId }>;

export type PageCursor = Brand<string, "PageCursor">;

export interface PageRequest {
  readonly cursor?: PageCursor;
  readonly limit: number;
}

export interface PageResult<Item> {
  readonly items: readonly Item[];
  readonly nextCursor?: PageCursor;
}

export type ProviderName = "paddle" | "keygen" | "better_auth" | "internal";

export interface ProviderObjectRef {
  readonly provider: ProviderName;
  readonly environment: ProviderEnvironment;
  readonly objectType: string;
  readonly objectId: string;
}

export interface VersionedProjection {
  readonly projectionVersion: bigint;
  readonly providerUpdatedAt?: IsoDateTime;
  readonly reconciledAt?: IsoDateTime;
}

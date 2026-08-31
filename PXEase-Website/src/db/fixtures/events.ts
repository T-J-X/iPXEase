import type { PaddleBillingEvent } from "../../contracts/billing";
import type { KeygenLicensingEvent } from "../../contracts/licensing";
import type { IsoDateTime, Sha256Digest } from "../../contracts/shared";

const dateTime = (value: string): IsoDateTime => {
  if (!Number.isFinite(Date.parse(value))) throw new TypeError("Invalid fixture time");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- validated ISO fixture branding
  return value as IsoDateTime;
};
const digest = (character: string): Sha256Digest => {
  const value = character.repeat(64);
  if (!/^[0-9a-f]{64}$/u.test(value)) throw new TypeError("Invalid fixture digest");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- validated digest fixture branding
  return value as Sha256Digest;
};

const paddleOlder: PaddleBillingEvent = {
  provider: "paddle",
  environment: "sandbox",
  providerEventId: "synthetic-paddle-event-older",
  eventType: "subscription.updated",
  occurredAt: dateTime("2026-08-28T10:00:00.000Z"),
  resourceType: "subscription",
  resourceId: "synthetic-paddle-subscription-individual",
  resourceUpdatedAt: dateTime("2026-08-28T09:59:58.000Z"),
  payloadDigest: digest("1"),
  receivedAt: dateTime("2026-08-28T10:00:03.000Z"),
};

const paddleNewer: PaddleBillingEvent = {
  ...paddleOlder,
  providerEventId: "synthetic-paddle-event-newer",
  eventType: "subscription.activated",
  occurredAt: dateTime("2026-08-28T10:00:05.000Z"),
  resourceUpdatedAt: dateTime("2026-08-28T10:00:04.000Z"),
  payloadDigest: digest("2"),
  receivedAt: dateTime("2026-08-28T10:00:01.000Z"),
};

const keygenOlder: KeygenLicensingEvent = {
  provider: "keygen",
  environment: "sandbox",
  providerEventId: "synthetic-keygen-event-older",
  idempotencyTokenDigest: digest("3"),
  eventType: "license.updated",
  occurredAt: dateTime("2026-08-28T11:00:00.000Z"),
  resourceType: "license",
  resourceId: "synthetic-keygen-license-individual",
  resourceUpdatedAt: dateTime("2026-08-28T10:59:59.000Z"),
  payloadDigest: digest("4"),
  receivedAt: dateTime("2026-08-28T11:00:04.000Z"),
};

const keygenNewer: KeygenLicensingEvent = {
  ...keygenOlder,
  providerEventId: "synthetic-keygen-event-newer",
  idempotencyTokenDigest: digest("5"),
  eventType: "license.reinstated",
  occurredAt: dateTime("2026-08-28T11:00:06.000Z"),
  resourceUpdatedAt: dateTime("2026-08-28T11:00:05.000Z"),
  payloadDigest: digest("6"),
  receivedAt: dateTime("2026-08-28T11:00:02.000Z"),
};

/** Canonical unique events, ordered by provider resource version. */
export const SYNTHETIC_PADDLE_EVENTS = [paddleOlder, paddleNewer] as const;
export const SYNTHETIC_KEYGEN_EVENTS = [keygenOlder, keygenNewer] as const;

/** Canonical delivery order: newer first, then stale, then exact duplicate. */
export const SYNTHETIC_DUPLICATE_AND_OUT_OF_ORDER_EVENTS = {
  paddle: [paddleNewer, paddleOlder, paddleNewer],
  keygen: [keygenNewer, keygenOlder, keygenNewer],
} as const satisfies Readonly<{
  paddle: readonly PaddleBillingEvent[];
  keygen: readonly KeygenLicensingEvent[];
}>;

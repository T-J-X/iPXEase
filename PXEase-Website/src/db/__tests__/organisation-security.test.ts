// @vitest-environment node

import { describe, expect, it, vi } from "vitest";
import {
  consumeRateLimit,
  type AtomicRateLimitStore,
  type RateLimitCounterResult,
  type RateLimitRequest,
} from "../../lib/security/rate-limit";
import type { Database } from "../client";
import { createOrganisationRateLimitSubjectResolver } from "../organisation-security";

vi.mock("server-only", () => ({}));
vi.mock("@/lib/security/rate-limit", () => import("../../lib/security/rate-limit"));

const HMAC_KEY = "ipxease-test-rate-limit-key-32-bytes-minimum";
const ACCEPTANCE_POLICY_DIMENSIONS = ["network", "account", "resource", "global"] as const;

function databaseThatRejectsReads(): Readonly<{
  database: Database;
  readCount: () => number;
}> {
  let reads = 0;
  const target = new Proxy(
    {},
    {
      get() {
        reads += 1;
        throw new Error("Invitation storage was read before rate limiting");
      },
    },
  );
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- deliberate rejecting DB test double
  const database = target as Database;
  return Object.freeze({ database, readCount: () => reads });
}

class RecordingRateLimitStore implements AtomicRateLimitStore {
  public requests: readonly RateLimitRequest[] = Object.freeze([]);

  public async consume(
    requests: readonly RateLimitRequest[],
  ): Promise<readonly RateLimitCounterResult[]> {
    this.requests = Object.freeze([...requests]);
    return Object.freeze(
      requests.map((request) =>
        Object.freeze({
          key: request.key,
          allowed: true,
          remaining: request.max - 1,
          retryAfterSeconds: null,
        }),
      ),
    );
  }
}

const actor = Object.freeze({
  userId: "user_accepting_invitation",
  email: "member@example.test",
  activeOrganisationId: null,
});

describe("organisation invitation acceptance rate-limit subjects", () => {
  it("consumes every canonical policy dimension before an unknown reference can query storage", async () => {
    const rejecting = databaseThatRejectsReads();
    const resolver = createOrganisationRateLimitSubjectResolver(rejecting.database, {
      hmacKey: HMAC_KEY,
    });
    const subjects = await resolver.resolveSubjects({
      operation: "organisation.invitation.accept",
      actor,
      networkAddress: "198.51.100.24",
      invitationId: "unknown_invitation_reference",
    });

    expect(rejecting.readCount()).toBe(0);
    const store = new RecordingRateLimitStore();
    await expect(
      consumeRateLimit(store, "organisation.invitation.accept", subjects),
    ).resolves.toEqual({ allowed: true, remaining: 9 });
    expect(store.requests.map((request) => request.dimension)).toEqual(
      ACCEPTANCE_POLICY_DIMENSIONS,
    );
    expect(rejecting.readCount()).toBe(0);
  });

  it("uses one state-independent pseudonym path for known-shaped, unknown, and replayed references", async () => {
    const rejecting = databaseThatRejectsReads();
    const resolver = createOrganisationRateLimitSubjectResolver(rejecting.database, {
      hmacKey: HMAC_KEY,
    });
    const request = {
      operation: "organisation.invitation.accept" as const,
      actor,
      networkAddress: "198.51.100.24",
    };

    const first = await resolver.resolveSubjects({
      ...request,
      invitationId: "invitation_reference_a",
    });
    const replay = await resolver.resolveSubjects({
      ...request,
      invitationId: "invitation_reference_a",
    });
    const other = await resolver.resolveSubjects({
      ...request,
      invitationId: "invitation_reference_b",
    });
    const replayStore = new RecordingRateLimitStore();
    const otherStore = new RecordingRateLimitStore();
    await consumeRateLimit(replayStore, "organisation.invitation.accept", replay);
    await consumeRateLimit(otherStore, "organisation.invitation.accept", other);

    expect(first).toEqual(replay);
    expect(first.network).toBe(other.network);
    expect(first.account).toBe(other.account);
    expect(first.resource).not.toBe(other.resource);
    expect(first.resource).not.toContain("invitation_reference_a");
    expect(other.resource).not.toContain("invitation_reference_b");
    expect(replayStore.requests.map((rateLimitRequest) => rateLimitRequest.dimension)).toEqual(
      ACCEPTANCE_POLICY_DIMENSIONS,
    );
    expect(otherStore.requests.map((rateLimitRequest) => rateLimitRequest.dimension)).toEqual(
      ACCEPTANCE_POLICY_DIMENSIONS,
    );
    expect(rejecting.readCount()).toBe(0);
  });
});

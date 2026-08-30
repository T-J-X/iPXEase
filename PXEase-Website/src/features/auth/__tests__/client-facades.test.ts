import assert from "node:assert/strict";
// cspell:words enrollment unstub
import { afterEach, beforeEach, describe, test, vi } from "vitest";

import { RECOVERY_SECRET_RESPONSE_HEADERS } from "../public/recovery-code-response";

type ClosedResult = Readonly<{
  state: string;
  data?: unknown;
  requestId?: string;
  problem?: unknown;
}>;

const mocks = vi.hoisted(() => ({
  resolveReturnPath: vi.fn<(value: string) => Promise<string>>(),
  preparePasskey: vi.fn<(name: string) => Promise<ClosedResult>>(),
  signInPasskey: vi.fn<(input: unknown) => Promise<Readonly<{ error: unknown }>>>(),
  addPasskey: vi.fn<(input: unknown) => Promise<Readonly<{ error: unknown }>>>(),
  prepareRecoveryReveal: vi.fn<(purpose: string) => Promise<ClosedResult>>(),
  prepareRecoveryStatus: vi.fn<() => Promise<ClosedResult>>(),
}));

vi.mock("@better-auth/passkey/client", () => ({ passkeyClient: () => ({}) }));
vi.mock("better-auth/react", () => ({
  createAuthClient: () => ({
    signIn: { passkey: mocks.signInPasskey },
    passkey: { addPasskey: mocks.addPasskey },
  }),
}));
vi.mock("../public/passkey-enrolment.action", () => ({
  preparePasskeyEnrollment: mocks.preparePasskey,
  resolvePasskeyReturnPath: mocks.resolveReturnPath,
}));
vi.mock("../public/recovery-code-reveal.action", () => ({
  prepareRecoveryCodesRevealRequest: mocks.prepareRecoveryReveal,
  prepareRecoveryCodesRevealStatusRequest: mocks.prepareRecoveryStatus,
}));

import {
  createPasskey,
  isConditionalPasskeyAvailable,
  signInWithPasskey,
} from "../public/passkeys.client";
import {
  isExactHandoff,
  readRecoveryCodesRevealStatus,
  revealRecoveryCodes,
  type RecoveryCodesRevealHandoffDto,
} from "../public/recovery-codes.client";

const REQUEST_ID = "01234567-89ab-4def-8abc-0123456789ab";
const OPERATION_REFERENCE = "operation_reference_abcdefghijklmnopqrstuvwxyz123456";
const HANDOFF = Object.freeze({
  state: "ready",
  endpoint: "/api/auth/recovery-codes/reveal",
  method: "POST",
  statusEndpoint: "/api/auth/recovery-codes/reveal/status",
  statusMethod: "POST",
  purposeHeaderName: "x-ipxease-recovery-purpose",
  operationHeaderName: "x-ipxease-recovery-operation",
  purpose: "rotation",
  operationReference: OPERATION_REFERENCE,
  expiresAt: "2026-08-29T12:15:00.000Z",
}) satisfies RecoveryCodesRevealHandoffDto;
const RECOVERY_CODES = [
  "AAAA-BBBB-CCCC",
  "DDDD-EEEE-FFFF",
  "GGGG-HHHH-IIII",
  "JJJJ-KKKK-LLLL",
  "MMMM-NNNN-OOOO",
  "PPPP-QQQQ-RRRR",
];
const RECOVERY_REVEAL_STATUSES = [
  "not_started",
  "pending",
  "completed_secret_lost",
  "failed",
  "expired",
  "not_found",
] as const;

function installPublicKeyCredential(conditional: () => Promise<boolean> = async () => true): void {
  Object.defineProperty(globalThis, "PublicKeyCredential", {
    configurable: true,
    value: Object.freeze({ isConditionalMediationAvailable: conditional }),
  });
}

type FetchImplementation = (...arguments_: Parameters<typeof fetch>) => ReturnType<typeof fetch>;

function createFetchMock(response: () => Promise<Response>) {
  return vi.fn<FetchImplementation>(response);
}

function recoveryHeaders(): Headers {
  const headers = new Headers({
    "Content-Type": "application/json; charset=utf-8",
  });
  for (const [name, value] of Object.entries(RECOVERY_SECRET_RESPONSE_HEADERS)) {
    headers.set(name, value);
  }
  headers.set(
    "Vary",
    "rsc, next-router-state-tree, next-router-prefetch, next-router-segment-prefetch, Cookie, Authorization",
  );
  return headers;
}

beforeEach(() => {
  mocks.resolveReturnPath.mockReset().mockResolvedValue("/account");
  mocks.preparePasskey.mockReset().mockResolvedValue({ state: "success", data: {} });
  mocks.signInPasskey.mockReset().mockResolvedValue({ error: null });
  mocks.addPasskey.mockReset().mockResolvedValue({ error: null });
  mocks.prepareRecoveryReveal.mockReset().mockResolvedValue({
    state: "success",
    data: { headerName: "x-ipxease-csrf", token: "csrf_token" },
  });
  mocks.prepareRecoveryStatus.mockReset().mockResolvedValue({
    state: "success",
    data: { headerName: "x-ipxease-csrf", token: "csrf_token" },
  });
  installPublicKeyCredential();
});

afterEach(() => {
  vi.unstubAllGlobals();
});

describe("passkey browser facade", () => {
  test("detects conditional mediation without surfacing browser exceptions", async () => {
    assert.equal(await isConditionalPasskeyAvailable(), true);
    installPublicKeyCredential(async () => {
      throw new Error("browser capability failure");
    });
    assert.equal(await isConditionalPasskeyAvailable(), false);
    Object.defineProperty(globalThis, "PublicKeyCredential", {
      configurable: true,
      value: undefined,
    });
    assert.equal(await isConditionalPasskeyAvailable(), false);
  });

  test("maps required and conditional sign-in outcomes to the closed client union", async () => {
    assert.deepEqual(await signInWithPasskey({ mediation: "required", returnTo: "/account" }), {
      state: "success",
      navigation: { kind: "internal", path: "/account" },
    });
    assert.deepEqual(mocks.signInPasskey.mock.calls[0]?.[0], {
      autoFill: false,
    });

    const cases = [
      [{ code: "AUTH_CANCELLED" }, "cancelled"],
      [{ status: 401 }, "authentication_required"],
      [{ status: 429 }, "rate_limited"],
      [{ status: 503 }, "unavailable"],
      [{ status: 400 }, "error"],
      ["vendor text", "error"],
    ] as const;
    const states = await Promise.all(
      cases.map(async ([error]) => {
        mocks.signInPasskey.mockResolvedValueOnce({ error });
        return (
          await signInWithPasskey({
            mediation: "conditional",
            returnTo: "/account",
          })
        ).state;
      }),
    );
    assert.deepEqual(
      states,
      cases.map(([, state]) => state),
    );
    mocks.resolveReturnPath.mockRejectedValueOnce(new Error("offline"));
    assert.equal(
      (await signInWithPasskey({ mediation: "required", returnTo: "/account" })).state,
      "unavailable",
    );
    mocks.signInPasskey.mockRejectedValueOnce(new Error("ceremony failure"));
    assert.equal(
      (await signInWithPasskey({ mediation: "required", returnTo: "/account" })).state,
      "error",
    );
  });

  test("gates enrolment server-side before invoking Better Auth", async () => {
    assert.deepEqual(await createPasskey({ name: "Laptop" }), {
      state: "success",
      navigation: { kind: "internal", path: "/account/security" },
    });
    const gateStates = [
      "authentication_required",
      "session_expired",
      "fresh_auth_required",
      "mfa_required",
      "rate_limited",
      "error",
    ] as const;
    const mappedStates = await Promise.all(
      gateStates.map(async (state) => {
        mocks.preparePasskey.mockResolvedValueOnce({ state });
        return (await createPasskey({ name: "Laptop" })).state;
      }),
    );
    assert.deepEqual(mappedStates, gateStates);
    mocks.preparePasskey.mockRejectedValueOnce(new Error("offline"));
    assert.equal((await createPasskey({ name: "Laptop" })).state, "unavailable");
    mocks.addPasskey.mockResolvedValueOnce({
      error: { code: "REGISTRATION_CANCELLED" },
    });
    assert.equal((await createPasskey({ name: "Laptop" })).state, "cancelled");
    mocks.addPasskey.mockRejectedValueOnce(new Error("protocol failure"));
    assert.equal((await createPasskey({ name: "Laptop" })).state, "error");
  });
});

describe("one-time recovery-code browser facade", () => {
  test("validates the handoff at runtime without trusting an action payload cast", () => {
    assert.equal(isExactHandoff(HANDOFF), true);
    assert.equal(isExactHandoff({ ...HANDOFF, purpose: "totp_enrolment" }), true);
    assert.equal(isExactHandoff(null), false);
    assert.equal(isExactHandoff({ ...HANDOFF, endpoint: "/attacker" }), false);
    assert.equal(isExactHandoff({ ...HANDOFF, purpose: "unknown" }), false);
    assert.equal(isExactHandoff({ ...HANDOFF, statusMethod: "GET" }), false);
    assert.equal(isExactHandoff({ ...HANDOFF, operationReference: "short" }), false);
    assert.equal(isExactHandoff({ ...HANDOFF, expiresAt: "not-a-date" }), false);
    assert.equal(isExactHandoff({ ...HANDOFF, extra: "field" }), false);
  });

  test("reveals a bounded response once with exact private headers and correlation", async () => {
    const fetchMock = createFetchMock(
      async () =>
        new Response(
          JSON.stringify({
            state: "revealed",
            requestId: REQUEST_ID,
            purpose: "rotation",
            recoveryCodes: RECOVERY_CODES,
          }),
          { status: 200, headers: recoveryHeaders() },
        ),
    );
    vi.stubGlobal("fetch", fetchMock);
    const result = await revealRecoveryCodes(HANDOFF);
    assert.equal(result.state, "revealed");
    assert.equal(fetchMock.mock.calls.length, 1);
    const requestInit = fetchMock.mock.calls[0]?.[1];
    assert.equal(requestInit?.cache, "no-store");
    assert.equal(requestInit?.credentials, "same-origin");
    assert.equal(
      new Headers(requestInit?.headers).get(HANDOFF.operationHeaderName),
      OPERATION_REFERENCE,
    );
  });

  test("rejects missing policy, mismatched status, malformed bodies and ambiguous networks", async () => {
    assert.equal((await revealRecoveryCodes({ ...HANDOFF, method: "GET" })).state, "error");

    mocks.prepareRecoveryReveal.mockRejectedValueOnce(new Error("offline"));
    assert.equal((await revealRecoveryCodes(HANDOFF)).state, "unavailable");
    mocks.prepareRecoveryReveal.mockResolvedValueOnce({
      state: "session_expired",
      requestId: REQUEST_ID,
      problem: { requestId: REQUEST_ID },
    });
    assert.equal((await revealRecoveryCodes(HANDOFF)).state, "session_expired");

    vi.stubGlobal(
      "fetch",
      createFetchMock(
        async () =>
          new Response(JSON.stringify({ state: "error" }), {
            status: 400,
            headers: { "Content-Type": "application/json" },
          }),
      ),
    );
    assert.equal((await revealRecoveryCodes(HANDOFF)).state, "outcome_unknown");

    vi.stubGlobal(
      "fetch",
      createFetchMock(
        async () =>
          new Response(
            JSON.stringify({
              state: "revealed",
              requestId: REQUEST_ID,
              purpose: "rotation",
              recoveryCodes: RECOVERY_CODES,
            }),
            { status: 409, headers: recoveryHeaders() },
          ),
      ),
    );
    assert.equal((await revealRecoveryCodes(HANDOFF)).state, "outcome_unknown");

    vi.stubGlobal(
      "fetch",
      createFetchMock(async () => new Response("{", { status: 200, headers: recoveryHeaders() })),
    );
    assert.equal((await revealRecoveryCodes(HANDOFF)).state, "outcome_unknown");

    vi.stubGlobal(
      "fetch",
      createFetchMock(async () => {
        throw new Error("ambiguous network failure");
      }),
    );
    assert.equal((await revealRecoveryCodes(HANDOFF)).state, "outcome_unknown");
  });

  test("distinguishes cancellation before dispatch from an ambiguous post-dispatch abort", async () => {
    const before = new AbortController();
    before.abort();
    assert.deepEqual(await revealRecoveryCodes(HANDOFF, { signal: before.signal }), {
      state: "cancelled_before_dispatch",
      operationReference: OPERATION_REFERENCE,
    });

    const after = new AbortController();
    vi.stubGlobal(
      "fetch",
      createFetchMock(
        () =>
          new Promise<Response>(() => {
            after.abort();
          }),
      ),
    );
    assert.deepEqual(await revealRecoveryCodes(HANDOFF, { signal: after.signal }), {
      state: "outcome_unknown",
      operationReference: OPERATION_REFERENCE,
    });
    assert.equal(
      (await revealRecoveryCodes(HANDOFF, { deadlineMilliseconds: 999 })).state,
      "error",
    );
  });

  test("maps only proven pre-commit guards and fences server outcome ambiguity", async () => {
    const responses = [
      new Response(
        JSON.stringify({
          state: "authentication_required",
          requestId: REQUEST_ID,
          problem: { requestId: REQUEST_ID },
        }),
        { status: 401, headers: recoveryHeaders() },
      ),
      new Response(
        JSON.stringify({
          state: "error",
          requestId: REQUEST_ID,
          problem: { requestId: REQUEST_ID },
        }),
        { status: 503, headers: recoveryHeaders() },
      ),
      new Response(
        JSON.stringify({
          state: "status",
          requestId: REQUEST_ID,
          operation: { status: "completed_secret_lost", purpose: "rotation" },
        }),
        { status: 200, headers: recoveryHeaders() },
      ),
      new Response(
        JSON.stringify({
          state: "authentication_required",
          requestId: REQUEST_ID,
          problem: { requestId: REQUEST_ID },
        }),
        { status: 200, headers: recoveryHeaders() },
      ),
    ];
    vi.stubGlobal(
      "fetch",
      createFetchMock(async () => {
        const response = responses.shift();
        assert.ok(response);
        return response;
      }),
    );

    assert.equal((await revealRecoveryCodes(HANDOFF)).state, "authentication_required");
    assert.deepEqual(await revealRecoveryCodes(HANDOFF), {
      state: "outcome_unknown",
      operationReference: OPERATION_REFERENCE,
      requestId: REQUEST_ID,
    });
    assert.deepEqual(await revealRecoveryCodes(HANDOFF), {
      state: "outcome_unknown",
      operationReference: OPERATION_REFERENCE,
      requestId: REQUEST_ID,
    });
    assert.equal((await revealRecoveryCodes(HANDOFF)).state, "outcome_unknown");
  });

  test.each(RECOVERY_REVEAL_STATUSES)(
    "reads canonical secret-free status %s without bigint transport",
    async (status) => {
      vi.stubGlobal(
        "fetch",
        createFetchMock(
          async () =>
            new Response(
              JSON.stringify({
                state: "status",
                requestId: REQUEST_ID,
                operation: {
                  status,
                  purpose: "rotation",
                  expiresAt: "2026-08-29T12:15:00.000Z",
                },
              }),
              { status: 200, headers: recoveryHeaders() },
            ),
        ),
      );
      const result = await readRecoveryCodesRevealStatus(HANDOFF);
      assert.equal(result.state, "status");
      if (result.state === "status") {
        assert.equal(result.operation.status, status);
        assert.equal("version" in result.operation, false);
      }
    },
  );

  test("keeps status transport closed, cancellable and manually retryable", async () => {
    assert.equal(
      (await readRecoveryCodesRevealStatus({ ...HANDOFF, statusMethod: "GET" })).state,
      "error",
    );
    assert.equal(
      (
        await readRecoveryCodesRevealStatus(HANDOFF, {
          deadlineMilliseconds: 31_000,
        })
      ).state,
      "error",
    );
    const cancelled = new AbortController();
    cancelled.abort();
    assert.deepEqual(
      await readRecoveryCodesRevealStatus(HANDOFF, {
        signal: cancelled.signal,
      }),
      { state: "cancelled" },
    );

    mocks.prepareRecoveryStatus.mockResolvedValueOnce({
      state: "session_expired",
      requestId: REQUEST_ID,
      problem: { requestId: REQUEST_ID },
    });
    assert.equal((await readRecoveryCodesRevealStatus(HANDOFF)).state, "session_expired");

    vi.stubGlobal(
      "fetch",
      createFetchMock(
        async () =>
          new Response("{}", {
            headers: { "Content-Type": "application/json" },
          }),
      ),
    );
    assert.equal((await readRecoveryCodesRevealStatus(HANDOFF)).state, "error");

    vi.stubGlobal(
      "fetch",
      createFetchMock(
        async () =>
          new Response("{", {
            status: 200,
            headers: recoveryHeaders(),
          }),
      ),
    );
    assert.equal((await readRecoveryCodesRevealStatus(HANDOFF)).state, "unavailable");

    vi.stubGlobal(
      "fetch",
      createFetchMock(async () => {
        throw new Error("status network unavailable");
      }),
    );
    assert.equal((await readRecoveryCodesRevealStatus(HANDOFF)).state, "unavailable");
  });
});

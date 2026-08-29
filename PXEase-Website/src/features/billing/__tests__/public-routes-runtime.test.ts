import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import { GET as pricingGet } from "@/app/api/public/pricing/route";
import { POST as checkoutPost } from "@/app/api/billing/checkout/route";
import { GET as overviewGet } from "@/app/api/billing/overview/route";
import { GET as summaryGet } from "@/app/api/billing/summary/route";
import { GET as historyGet } from "@/app/api/billing/history/route";
import { GET as invoiceGet } from "@/app/api/billing/invoices/[reference]/route";
import { POST as portalPost } from "@/app/api/billing/portal/route";
import { POST as changePreviewPost } from "@/app/api/billing/subscription/change/preview/route";
import { POST as changeApplyPost } from "@/app/api/billing/subscription/change/apply/route";
import { POST as cancellationPreviewPost } from "@/app/api/billing/subscription/cancel/preview/route";
import { POST as cancellationApplyPost } from "@/app/api/billing/subscription/cancel/apply/route";
import { POST as webhookPost } from "@/app/api/webhooks/paddle/route";

import { BillingError } from "../domain/errors";
import type { FakeBillingHarness } from "../__fixtures__/fake-runtime";
import { createFakeBillingHarness } from "../__fixtures__/fake-runtime";
import { signedPaddleFixture } from "../__fixtures__/paddle-events";
import { getOrganisationBillingProjection } from "../public/get-organisation-billing-projection";
import { installBillingFeature } from "../server/install-billing-feature";
import { readPaddleServerConfig } from "../server/environment";
import { billingProblem, readBoundedRequestText, readStrictJson } from "../server/http";
import {
  installBillingApplication,
  installBillingHttpSecurity,
  requireBillingApplication,
  requireBillingHttpSecurity,
  resetBillingApplicationForTests,
  type BillingHttpSecurity,
} from "../server/runtime";
import {
  installBillingDependencies,
  requireBillingDependencies,
  resetBillingDependenciesForTests,
} from "../server/server-dependencies";

interface SecurityCall {
  scope: string;
  mutation: boolean;
}

let harness: FakeBillingHarness;
let securityCalls: SecurityCall[];
let securityFailure: unknown;
let security: BillingHttpSecurity;

function jsonRequest(url: string, body: unknown): Request {
  return new Request(url, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
  });
}

function requiredString(value: unknown, key: string): string {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new TypeError("Expected a JSON object");
  }
  const candidate = Object.fromEntries(Object.entries(value))[key];
  if (typeof candidate !== "string") throw new TypeError(`Expected ${key}`);
  return candidate;
}

function paddleEnvironment(values: Record<string, string> = {}): NodeJS.ProcessEnv {
  return { NODE_ENV: "test", ...values };
}

function resetRuntime(): void {
  resetBillingApplicationForTests();
  resetBillingDependenciesForTests();
}

beforeEach(() => {
  resetRuntime();
  harness = createFakeBillingHarness();
  securityCalls = [];
  securityFailure = null;
  security = {
    async protect(_request, options) {
      securityCalls.push(options);
      if (securityFailure !== null) throw securityFailure;
    },
  };
  installBillingFeature({ dependencies: harness.dependencies, httpSecurity: security });
});

afterEach(() => {
  resetRuntime();
});

describe("billing public and HTTP boundaries", () => {
  it("executes the complete principal-scoped route workflow without browser authority", async () => {
    harness.paddle.transactionPage = {
      items: [
        {
          vendorTransactionId: "txn_sandbox_history_fixture",
          occurredAt: "2026-08-28T12:00:00.000Z",
          status: "paid",
          total: { amount: "1500", currencyCode: "GBP" },
          formattedTotal: "£15.00",
          invoiceAvailable: true,
          description: "IPXEase Pro",
        },
      ],
      nextCursor: "txn_next_fixture",
    };

    const pricing = await pricingGet(
      new Request("https://ipxease.test/api/public/pricing?locale=en-GB"),
    );
    expect(pricing.status).toBe(200);
    expect(await pricing.json()).toMatchObject({ state: "success", source: "paddle" });

    const overview = await overviewGet(new Request("https://ipxease.test/api/billing/overview"));
    expect(await overview.json()).toMatchObject({ state: "ready" });

    const summary = await summaryGet(new Request("https://ipxease.test/api/billing/summary"));
    expect(await summary.json()).toMatchObject({ state: "ready" });

    const history = await historyGet(
      new Request("https://ipxease.test/api/billing/history?cursor=cursor_fixture_123456"),
    );
    expect(await history.json()).toMatchObject({
      state: "ready",
      items: [expect.objectContaining({ formattedTotal: "£15.00" })],
    });
    expect(harness.paddle.lastHistoryInput?.cursor).toBe("cursor_fixture_123456");

    const invoiceReference = harness.store.invoiceReferences.keys().next().value;
    if (typeof invoiceReference !== "string") throw new Error("Expected invoice reference");
    const invoice = await invoiceGet(
      new Request(`https://ipxease.test/api/billing/invoices/${invoiceReference}`),
      { params: Promise.resolve({ reference: invoiceReference }) },
    );
    expect(await invoice.json()).toMatchObject({ state: "ready" });

    const checkout = await checkoutPost(
      jsonRequest("https://ipxease.test/api/billing/checkout", {
        offerKey: "pro",
        billingTerm: "annual",
      }),
    );
    expect(await checkout.json()).toMatchObject({
      state: "ready",
      completionState: "pending_webhook",
    });
    expect(harness.paddle.lastCheckoutInput).toMatchObject({
      vendorCustomerId: harness.context.vendorCustomerId,
      vendorPriceId: "pri_sandbox_pro_annual_fixture",
    });

    const portal = await portalPost(jsonRequest("https://ipxease.test/api/billing/portal", {}));
    expect(await portal.json()).toMatchObject({ state: "ready" });

    const changePreview = await changePreviewPost(
      jsonRequest("https://ipxease.test/api/billing/subscription/change/preview", {
        offerKey: "pro",
        billingTerm: "annual",
      }),
    );
    const changePreviewBody: unknown = await changePreview.json();
    expect(changePreviewBody).toMatchObject({ state: "ready" });
    const changeToken = requiredString(changePreviewBody, "previewToken");
    const changed = await changeApplyPost(
      jsonRequest("https://ipxease.test/api/billing/subscription/change/apply", {
        previewToken: changeToken,
      }),
    );
    expect(await changed.json()).toMatchObject({ state: "applied" });

    const cancellationPreview = await cancellationPreviewPost(
      jsonRequest("https://ipxease.test/api/billing/subscription/cancel/preview", {}),
    );
    const cancellationBody: unknown = await cancellationPreview.json();
    expect(cancellationBody).toMatchObject({ state: "ready", effect: "cancel_at_period_end" });
    const cancellationToken = requiredString(cancellationBody, "previewToken");
    const canceled = await cancellationApplyPost(
      jsonRequest("https://ipxease.test/api/billing/subscription/cancel/apply", {
        previewToken: cancellationToken,
      }),
    );
    expect(await canceled.json()).toMatchObject({ state: "applied" });

    expect(securityCalls).toEqual(
      expect.arrayContaining([
        { scope: "public-pricing", mutation: false },
        { scope: "billing.checkout.create", mutation: true },
        { scope: "billing.portal.create", mutation: true },
        { scope: "billing.subscription.change", mutation: true },
      ]),
    );
    expect(Object.keys(harness.paddle.lastCheckoutInput ?? {})).toEqual([
      "vendorCustomerId",
      "vendorPriceId",
      "correlationId",
    ]);
    expect(JSON.stringify(harness.paddle.lastCheckoutInput)).not.toMatch(
      /ownerId|organisationId|amount|ctm_browser_supplied/iu,
    );
  });

  it("exercises the organisation-only public projection wrapper", async () => {
    await expect(getOrganisationBillingProjection()).rejects.toMatchObject({
      code: "access_denied",
    });

    harness.principal.organisationId = "org_fixture_owner";
    harness.store.contexts.set(harness.context.accountId, {
      ...harness.context,
      organisationId: "org_fixture_owner",
      activeOfferCode: "business:annual",
    });
    const snapshot = harness.store.snapshots.get(harness.context.accountId);
    if (snapshot === undefined) throw new Error("Expected billing snapshot");
    Object.assign(snapshot, {
      offerCode: "business:annual",
    });
    await expect(getOrganisationBillingProjection()).resolves.toMatchObject({
      state: "ready",
      organisationId: "org_fixture_owner",
    });
  });

  it("acknowledges a verified webhook and maps forged or oversized input safely", async () => {
    const timestampSeconds = Math.floor(Date.parse("2026-08-29T12:00:00.000Z") / 1_000);
    const fixture = signedPaddleFixture({ timestampSeconds });
    const request = new Request("https://ipxease.test/api/webhooks/paddle", {
      method: "POST",
      headers: { "paddle-signature": fixture.signature },
      body: fixture.rawBody,
    });
    const accepted = await webhookPost(request);
    expect(accepted.status).toBe(200);
    expect(await accepted.json()).toEqual({ ok: true });
    expect(harness.store.webhookEvents.size).toBe(1);

    const forged = await webhookPost(
      new Request("https://ipxease.test/api/webhooks/paddle", {
        method: "POST",
        headers: { "paddle-signature": fixture.signature.replace(/h1=./u, "h1=0") },
        body: fixture.rawBody,
      }),
    );
    expect(forged.status).toBe(400);
    expect(await forged.json()).toMatchObject({
      type: "https://ipxease.app/problems/webhook_invalid",
    });

    const oversized = await webhookPost(
      new Request("https://ipxease.test/api/webhooks/paddle", {
        method: "POST",
        headers: {
          "content-length": String(1_048_577),
          "paddle-signature": fixture.signature,
        },
        body: "{}",
      }),
    );
    expect(oversized.status).toBe(413);
  });

  it("rejects browser authority, malformed bodies, invalid selections and denied requests", async () => {
    const authority = await checkoutPost(
      jsonRequest("https://ipxease.test/api/billing/checkout", {
        offerKey: "pro",
        billingTerm: "annual",
        customerId: "ctm_browser_supplied",
      }),
    );
    expect(authority.status).toBe(400);

    const invalidCheckout = await checkoutPost(
      jsonRequest("https://ipxease.test/api/billing/checkout", {
        offerKey: "unknown",
        billingTerm: "annual",
      }),
    );
    expect(invalidCheckout.status).toBe(400);

    const invalidPreview = await changePreviewPost(
      jsonRequest("https://ipxease.test/api/billing/subscription/change/preview", {
        offerKey: "pro",
        billingTerm: "daily",
      }),
    );
    expect(invalidPreview.status).toBe(400);

    const invalidChange = await changeApplyPost(
      jsonRequest("https://ipxease.test/api/billing/subscription/change/apply", {
        previewToken: 42,
      }),
    );
    expect(invalidChange.status).toBe(400);
    const invalidCancellation = await cancellationApplyPost(
      jsonRequest("https://ipxease.test/api/billing/subscription/cancel/apply", {
        previewToken: null,
      }),
    );
    expect(invalidCancellation.status).toBe(400);

    const wrongMedia = await portalPost(
      new Request("https://ipxease.test/api/billing/portal", {
        method: "POST",
        body: "{}",
      }),
    );
    expect(wrongMedia.status).toBe(400);

    securityFailure = new BillingError("access_denied", "Synthetic denial", {
      httpStatus: 403,
    });
    const denied = await summaryGet(new Request("https://ipxease.test/api/billing/summary"));
    expect(denied.status).toBe(403);
    expect(await denied.json()).toMatchObject({
      type: "https://ipxease.app/problems/access_denied",
      retryable: false,
    });
  });

  it("fails closed when HTTP security or the application composition is absent", async () => {
    resetRuntime();
    const missingSecurity = await overviewGet(
      new Request("https://ipxease.test/api/billing/overview"),
    );
    expect(missingSecurity.status).toBe(503);

    installBillingHttpSecurity(security);
    const missingApplication = await pricingGet(
      new Request("https://ipxease.test/api/public/pricing"),
    );
    expect(missingApplication.status).toBe(503);
    expect(await missingApplication.json()).toEqual({
      type: "https://ipxease.app/problems/billing-unavailable",
      title: "Billing service unavailable",
      status: 503,
      retryable: true,
    });
  });
});

describe("billing HTTP primitives", () => {
  it("handles empty, declared-large, malformed UTF-8 and strict JSON bodies", async () => {
    await expect(
      readBoundedRequestText(new Request("https://ipxease.test/empty"), 10),
    ).resolves.toBe("");
    await expect(
      readBoundedRequestText(
        new Request("https://ipxease.test/large", {
          method: "POST",
          headers: { "content-length": "11" },
          body: "x",
        }),
        10,
      ),
    ).rejects.toMatchObject({ code: "payload_too_large", httpStatus: 413 });
    await expect(
      readBoundedRequestText(
        new Request("https://ipxease.test/utf8", {
          method: "POST",
          body: new Uint8Array([0xff]),
        }),
        10,
      ),
    ).rejects.toMatchObject({ code: "invalid_input", httpStatus: 400 });

    await expect(
      readStrictJson(
        new Request("https://ipxease.test/json", {
          method: "POST",
          headers: { "content-type": "application/json; charset=utf-8" },
          body: JSON.stringify({ token: "fixture" }),
        }),
        ["token"],
      ),
    ).resolves.toEqual({ token: "fixture" });
    await expect(
      readStrictJson(
        new Request("https://ipxease.test/json", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: "{",
        }),
        [],
      ),
    ).rejects.toMatchObject({ code: "invalid_input" });
  });

  it("maps every safe problem family without exposing messages", async () => {
    const cases: ReadonlyArray<{ error: unknown; status: number; suffix: string }> = [
      {
        error: new BillingError("authentication_required", "private", { httpStatus: 401 }),
        status: 401,
        suffix: "authentication_required",
      },
      { error: { decision: { requirement: "mfa" } }, status: 401, suffix: "mfa_required" },
      {
        error: { decision: { requirement: "object_relationship_denied" } },
        status: 404,
        suffix: "resource_unavailable",
      },
      {
        error: new BillingError("invalid_input", "private", { httpStatus: 400 }),
        status: 400,
        suffix: "invalid_request",
      },
      {
        error: new BillingError("offer_unavailable", "private", {
          httpStatus: 409,
          retryable: false,
        }),
        status: 409,
        suffix: "offer_unavailable",
      },
    ];
    await Promise.all(
      cases.map(async (item) => {
        const response = billingProblem(item.error);
        expect(response.status).toBe(item.status);
        const body: unknown = await response.json();
        expect(requiredString(body, "type")).toMatch(new RegExp(`${item.suffix}$`, "u"));
        expect(JSON.stringify(body)).not.toContain("private");
      }),
    );
  });
});

describe("billing composition and environment guards", () => {
  it("installs idempotently, rejects replacement singletons and resets fail-closed", () => {
    const installedApplication = requireBillingApplication();
    expect(requireBillingDependencies()).toBe(harness.dependencies);
    expect(requireBillingHttpSecurity()).toBe(security);
    expect(() => installBillingApplication(installedApplication)).not.toThrow();
    expect(() => installBillingDependencies(harness.dependencies)).not.toThrow();
    expect(() => installBillingHttpSecurity(security)).not.toThrow();

    const replacement = createFakeBillingHarness();
    expect(() => installBillingApplication(replacement.application)).toThrow(/already installed/u);
    expect(() => installBillingDependencies(replacement.dependencies)).toThrow(
      /already installed/u,
    );
    expect(() => installBillingHttpSecurity({ protect: async () => undefined })).toThrow(
      /already installed/u,
    );

    resetRuntime();
    expect(() => requireBillingApplication()).toThrow(/composition root/u);
    expect(() => requireBillingDependencies()).toThrow(/composition root/u);
    expect(() => requireBillingHttpSecurity()).toThrow(/composition root/u);
  });

  it("defaults to sandbox and rejects missing, crossed or unconfirmed credentials", () => {
    expect(() => readPaddleServerConfig(paddleEnvironment())).toThrowError(BillingError);
    expect(() =>
      readPaddleServerConfig(paddleEnvironment({ PADDLE_ENVIRONMENT: "preview" })),
    ).toThrow(/Invalid PADDLE_ENVIRONMENT/u);
    expect(() =>
      readPaddleServerConfig(
        paddleEnvironment({
          PADDLE_SANDBOX_API_KEY: "short",
          PADDLE_SANDBOX_WEBHOOK_SECRET: "fixture-webhook-secret-material",
        }),
      ),
    ).toThrow(/PADDLE_SANDBOX_API_KEY/u);
    expect(() =>
      readPaddleServerConfig(
        paddleEnvironment({
          PADDLE_SANDBOX_API_KEY: "fixture-sandbox-key-material",
          PADDLE_SANDBOX_WEBHOOK_SECRET: "short",
        }),
      ),
    ).toThrow(/PADDLE_SANDBOX_WEBHOOK_SECRET/u);
    expect(() =>
      readPaddleServerConfig(
        paddleEnvironment({
          PADDLE_SANDBOX_API_KEY: "fixture-live-key-material",
          PADDLE_SANDBOX_WEBHOOK_SECRET: "fixture-webhook-secret-material",
        }),
      ),
    ).toThrow(/Live Paddle key rejected/u);
    expect(() =>
      readPaddleServerConfig(
        paddleEnvironment({
          PADDLE_ENVIRONMENT: "live",
          PADDLE_LIVE_API_KEY: "fixture-production-key-material",
          PADDLE_LIVE_WEBHOOK_SECRET: "fixture-webhook-secret-material",
        }),
      ),
    ).toThrow(/Live Paddle access is disabled/u);
    expect(() =>
      readPaddleServerConfig(
        paddleEnvironment({
          PADDLE_ENVIRONMENT: "live",
          IPXEASE_PADDLE_LIVE_ENABLED: "true",
          PADDLE_LIVE_API_KEY: "fixture-sdbx-key-material",
          PADDLE_LIVE_WEBHOOK_SECRET: "fixture-webhook-secret-material",
        }),
      ),
    ).toThrow(/Sandbox Paddle key rejected/u);
  });

  it("accepts only complete synthetic sandbox or explicitly enabled live configuration", () => {
    expect(
      readPaddleServerConfig({
        NODE_ENV: "test",
        PADDLE_SANDBOX_API_KEY: "fixture-sandbox-key-material",
        PADDLE_SANDBOX_WEBHOOK_SECRET: "fixture-webhook-secret-material",
      }),
    ).toEqual({
      environment: "sandbox",
      apiKey: "fixture-sandbox-key-material",
      webhookSecret: "fixture-webhook-secret-material",
    });
    expect(
      readPaddleServerConfig({
        NODE_ENV: "test",
        PADDLE_ENVIRONMENT: "live",
        IPXEASE_PADDLE_LIVE_ENABLED: "true",
        PADDLE_LIVE_API_KEY: "fixture-production-key-material",
        PADDLE_LIVE_WEBHOOK_SECRET: "fixture-webhook-secret-material",
      }),
    ).toEqual({
      environment: "live",
      apiKey: "fixture-production-key-material",
      webhookSecret: "fixture-webhook-secret-material",
    });
  });
});

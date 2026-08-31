import { delay, http, HttpResponse } from "msw";

import { syntheticLicenceProjection, syntheticUsers } from "../synthetic-identities";
import { getVendorScenario } from "./scenario";

export const fakeVendorOrigins = {
  betterAuth: "https://better-auth.test.invalid",
  paddle: "https://paddle-sandbox.test.invalid",
  keygen: "https://keygen-sandbox.test.invalid",
  resend: "https://resend-sandbox.test.invalid",
  artifacts: "https://artifacts-sandbox.test.invalid",
} as const;

async function scenarioDelay(): Promise<void> {
  const milliseconds = getVendorScenario().responseDelayMilliseconds;
  if (milliseconds > 0) {
    await delay(milliseconds);
  }
}

export const vendorHandlers = [
  http.get(`${fakeVendorOrigins.betterAuth}/api/auth/get-session`, async () => {
    await scenarioDelay();
    const { authStatus } = getVendorScenario();

    if (authStatus === "anonymous" || authStatus === "expired") {
      return HttpResponse.json(null, {
        headers: { "cache-control": "no-store", pragma: "no-cache" },
      });
    }

    return HttpResponse.json(
      {
        session: {
          id: "session-synthetic-0001",
          expiresAt: "2026-08-29T10:00:00.000Z",
        },
        user: syntheticUsers.ada,
      },
      { headers: { "cache-control": "no-store", pragma: "no-cache" } },
    );
  }),

  http.get(`${fakeVendorOrigins.paddle}/transactions/:transactionId`, async ({ params }) => {
    await scenarioDelay();
    const status = getVendorScenario().paddleStatus;
    return HttpResponse.json(
      {
        data: {
          id: String(params.transactionId),
          status: status === 200 ? "completed" : "unavailable",
          environment: "sandbox",
        },
      },
      { status },
    );
  }),

  http.get(`${fakeVendorOrigins.keygen}/licenses/:licenceId`, async ({ params }) => {
    await scenarioDelay();
    const status = getVendorScenario().keygenStatus;
    return HttpResponse.json(
      {
        data: {
          id: String(params.licenceId),
          type: "licenses",
          attributes: {
            status: status === 200 ? "active" : "unavailable",
            maskedKey: syntheticLicenceProjection.maskedKey,
          },
        },
      },
      { status },
    );
  }),

  http.post(`${fakeVendorOrigins.resend}/emails`, async () => {
    await scenarioDelay();
    const status = getVendorScenario().resendStatus;
    return HttpResponse.json({ id: status < 300 ? "email-synthetic-0001" : null }, { status });
  }),

  http.get(`${fakeVendorOrigins.artifacts}/releases/:releaseId/download`, async ({ params }) => {
    await scenarioDelay();
    const status = getVendorScenario().artifactStatus;
    return HttpResponse.json(
      {
        releaseId: String(params.releaseId),
        status: status === 200 ? "available" : "unavailable",
        href: status === 200 ? "https://download.test.invalid/synthetic-artifact" : null,
      },
      { status },
    );
  }),
];

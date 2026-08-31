// @vitest-environment node
// oxlint-disable typescript/no-unsafe-type-assertion -- Runtime installer doubles deliberately exercise composition guards without constructing unrelated ports.
// oxlint-disable vitest/require-mock-type-parameters -- Dynamic module-isolation tests are type-checked through the imported runtime contracts.

import { beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import type { BillingEntitlementDependencies } from "../application/process-billing-entitlement";
import type { PrincipalLicensingApplication } from "../application/principal-licensing-service";

beforeEach(() => {
  vi.resetModules();
  vi.clearAllMocks();
  vi.doUnmock("../application/process-billing-entitlement");
  vi.doUnmock("../webhooks/keygen-webhook-route");
  vi.doUnmock("@/features/licensing/server/licence-reveal-route");
  vi.doUnmock("@/features/licensing/server/keygen-webhook-runtime");
});

function throwingApplication(error: Error, calls: string[]): PrincipalLicensingApplication {
  return {
    getMaskedLicenceSummary: async () => {
      calls.push("summary");
      throw error;
    },
    listLicenceDevices: async () => {
      calls.push("devices");
      throw error;
    },
    getOrganisationLicensingLinks: async () => {
      calls.push("organisation-links");
      throw error;
    },
    revealLicenceKey: async () => {
      calls.push("reveal");
      throw error;
    },
    rotateLicenceKey: async (input) => {
      calls.push(`rotate:${input.requestKey}`);
      throw error;
    },
    revokeLicence: async (input) => {
      calls.push(`revoke:${input.requestKey}`);
      throw error;
    },
    deactivateLicenceDevice: async (input) => {
      calls.push(`deactivate:${input.deviceId}:${input.requestKey}`);
      throw error;
    },
    getDownloadEntitlement: async () => {
      calls.push("download");
      throw error;
    },
  };
}

describe("licensing composition runtimes", () => {
  it("fails closed until the principal application is installed and rejects replacement", async () => {
    const runtime = await import("../server/licensing-runtime");
    expect(() => runtime.getPrincipalLicensingApplication()).toThrow("has not been installed");

    const first = throwingApplication(new Error("first"), []);
    runtime.installPrincipalLicensingApplication(first);
    runtime.installPrincipalLicensingApplication(first);
    expect(runtime.getPrincipalLicensingApplication()).toBe(first);

    expect(() =>
      runtime.installPrincipalLicensingApplication(throwingApplication(new Error("second"), [])),
    ).toThrow("already installed");
  });

  it("routes every public principal seam through the installed server application", async () => {
    const delegated = new Error("delegated by installed application");
    const calls: string[] = [];
    const runtime = await import("../server/licensing-runtime");
    runtime.installPrincipalLicensingApplication(throwingApplication(delegated, calls));

    const summary = await import("../public/get-masked-licence-summary");
    const devices = await import("../public/list-licence-devices");
    const links = await import("../public/get-organisation-licensing-links");
    const download = await import("../public/get-download-entitlement");
    const rotate = await import("../public/rotate-licence-key");
    const revoke = await import("../public/revoke-licence");
    const deactivate = await import("../public/deactivate-licence-device");

    await expect(summary.getMaskedLicenceSummary()).rejects.toBe(delegated);
    await expect(devices.listLicenceDevices()).rejects.toBe(delegated);
    await expect(links.getOrganisationLicensingLinks()).rejects.toBe(delegated);
    await expect(download.getDownloadEntitlement()).rejects.toBe(delegated);
    await expect(rotate.rotateLicenceKey({ requestKey: "rotation-request-00000001" })).rejects.toBe(
      delegated,
    );
    await expect(revoke.revokeLicence({ requestKey: "revocation-request-0000001" })).rejects.toBe(
      delegated,
    );
    await expect(
      deactivate.deactivateLicenceDevice({
        deviceId: "device_local_0001",
        requestKey: "deactivation-request-0001",
      }),
    ).rejects.toBe(delegated);

    expect(calls).toEqual([
      "summary",
      "devices",
      "organisation-links",
      "download",
      "rotate:rotation-request-00000001",
      "revoke:revocation-request-0000001",
      "deactivate:device_local_0001:deactivation-request-0001",
    ]);
  });

  it("fails closed before billing installation and delegates after one idempotent install", async () => {
    const result = { status: "ignored_pending_payment" as const };
    const processEvent = vi.fn(async () => result);
    vi.doMock("../application/process-billing-entitlement", () => ({
      processBillingEntitlementEvent: processEvent,
    }));
    const runtime = await import("../server/billing-entitlement-runtime");
    const publicSeam = await import("../public/process-billing-entitlement-event");
    expect(() => runtime.consumeInstalledBillingEntitlementEvent({})).toThrow("not installed");

    const dependencies = {} as BillingEntitlementDependencies;
    runtime.installBillingEntitlementConsumer(dependencies);
    runtime.installBillingEntitlementConsumer(dependencies);
    await expect(publicSeam.processBillingEntitlementEvent("durable-json")).resolves.toBe(result);
    expect(processEvent).toHaveBeenCalledWith(dependencies, "durable-json");

    expect(() =>
      runtime.installBillingEntitlementConsumer({} as BillingEntitlementDependencies),
    ).toThrow("already installed");
  });

  it("returns a bounded retry response before webhook installation and delegates afterward", async () => {
    const installedResponse = new Response(null, { status: 204 });
    const handler = vi.fn(async () => installedResponse);
    const createRoute = vi.fn(() => handler);
    vi.doMock("../webhooks/keygen-webhook-route", () => ({
      createKeygenWebhookRoute: createRoute,
    }));
    const runtime = await import("../server/keygen-webhook-runtime");
    const request = new Request("https://app.ipxease.test/api/webhooks/keygen", {
      method: "POST",
    });

    const unavailable = await runtime.handleKeygenWebhookRequest(request);
    expect(unavailable.status).toBe(503);
    expect(unavailable.headers.get("retry-after")).toBe("5");
    expect(unavailable.headers.get("cache-control")).toBe("no-store");

    const dependencies = {} as Parameters<typeof runtime.installKeygenWebhookRoute>[0];
    runtime.installKeygenWebhookRoute(dependencies);
    expect(() => runtime.installKeygenWebhookRoute(dependencies)).toThrow("already installed");
    await expect(runtime.handleKeygenWebhookRequest(request)).resolves.toBe(installedResponse);
    expect(createRoute).toHaveBeenCalledWith(dependencies);
    expect(handler).toHaveBeenCalledWith(request);
  });
});

describe("licensing API route delegates", () => {
  it("delegates reveal and webhook POST requests to their server-only handlers", async () => {
    const revealResponse = new Response(null, { status: 202 });
    const webhookResponse = new Response(null, { status: 204 });
    const revealHandler = vi.fn(async () => revealResponse);
    const webhookHandler = vi.fn(async () => webhookResponse);
    vi.doMock("@/features/licensing/server/licence-reveal-route", () => ({
      handleLicenceRevealRequest: revealHandler,
    }));
    vi.doMock("@/features/licensing/server/keygen-webhook-runtime", () => ({
      handleKeygenWebhookRequest: webhookHandler,
    }));

    const revealRoute = await import("@/app/api/licensing/reveal/route");
    const webhookRoute = await import("@/app/api/webhooks/keygen/route");
    const revealRequest = new Request("https://app.ipxease.test/api/licensing/reveal", {
      method: "POST",
    });
    const webhookRequest = new Request("https://app.ipxease.test/api/webhooks/keygen", {
      method: "POST",
    });

    await expect(revealRoute.POST(revealRequest)).resolves.toBe(revealResponse);
    await expect(webhookRoute.POST(webhookRequest)).resolves.toBe(webhookResponse);
    expect(revealRoute.runtime).toBe("nodejs");
    expect(webhookRoute.runtime).toBe("nodejs");
    expect(revealHandler).toHaveBeenCalledWith(revealRequest);
    expect(webhookHandler).toHaveBeenCalledWith(webhookRequest);
  });

  it("keeps every future native route disabled and private", async () => {
    const licence = await import("@/app/api/native/v1/licence/route");
    const activations = await import("@/app/api/native/v1/activations/route");
    const activation = await import("@/app/api/native/v1/activations/[id]/route");

    await Promise.all(
      [licence.GET(), activations.POST(), activation.DELETE()].map(async (response) => {
        expect(response.status).toBe(404);
        expect(response.headers.get("cache-control")).toContain("private, no-store");
        await expect(response.text()).resolves.toBe("");
      }),
    );
  });
});

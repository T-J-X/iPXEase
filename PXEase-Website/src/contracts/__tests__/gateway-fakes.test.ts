import { describe, expect, it } from "vitest";
import type { AuditEvent } from "../audit";
import type {
  BillingSubscriptionDto,
  BillingSummaryDto,
  EntitlementSummaryDto,
  StartCheckoutCommand,
} from "../billing";
import type { PricePreviewDto } from "../catalogue";
import type { EmailIntent } from "../email";
import type { ReleaseArtifactDto } from "../releases";
import type { IsoDateTime, OwnerRef, RequestId, Sha256Digest } from "../shared";
import {
  FakeArtifactStore,
  FakeAuditSink,
  FakeBillingGateway,
  FakeClock,
  FakeEmailGateway,
  FakeLicensingGateway,
  FakeOneTimeLicenceSecret,
  SequenceIdGenerator,
} from "../gateways/fakes";
import type {
  KeygenLicenceId,
  KeygenLicenceSnapshot,
  KeygenMachineId,
  KeygenMachineSnapshot,
  KeygenPolicyId,
} from "../gateways/licensing";

// cspell:words diskimage

// oxlint-disable-next-line typescript/no-unnecessary-type-parameters -- reusable branded fixture boundary
function fixture<T>(value: unknown): T {
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- checked test fixture boundary
  return value as T;
}

const NOW = fixture<IsoDateTime>("2026-08-29T10:00:00.000Z");
const LATER = fixture<IsoDateTime>("2026-08-29T10:05:00.000Z");
const REQUEST_ID = fixture<RequestId>("018f0000-0000-7000-8000-000000000001");
const DIGEST = fixture<Sha256Digest>("a".repeat(64));

describe("credential-free gateway fakes", () => {
  it("issues and revokes immutable artifacts without exposing storage credentials", async () => {
    const artifact = fixture<ReleaseArtifactDto>({
      id: "018f0000-0000-7000-8000-000000000101",
      immutableObjectKey: "releases/1.0/IPXEase.dmg",
      versionId: "version-1",
      artifactKind: "dmg",
      fileName: "IPXEase.dmg",
      sizeBytes: 42n,
      contentType: "application/x-apple-diskimage",
      sha256: DIGEST,
      architectureBindings: [],
      provenance: {},
      evidence: [],
    });
    const store = new FakeArtifactStore(
      [artifact],
      LATER,
      fixture("018f0000-0000-7000-8000-000000000102"),
      fixture("018f0000-0000-7000-8000-000000000103"),
    );

    await expect(store.inspect(artifact.id)).resolves.toBe(artifact);
    await expect(store.inspect(fixture("missing"))).rejects.toThrow("fake_artifact_not_found");
    await expect(store.issueDownload(artifact, REQUEST_ID)).resolves.toMatchObject({
      downloadReference: `fake-download:${artifact.id}`,
      expiresAt: LATER,
      sizeBytes: 42n,
      grantLimits: { maxRequests: 8, maxBytes: 126n },
    });
    await store.revokeNewDownloads(artifact.id);
    await expect(store.issueDownload(artifact, REQUEST_ID)).rejects.toThrow(
      "fake_artifact_revoked",
    );
  });

  it("records audit and email outcomes deterministically", async () => {
    const audit = new FakeAuditSink();
    const event = fixture<AuditEvent>({
      id: "audit-1",
      action: "fixture.executed",
    });
    await audit.append(event);
    expect(audit.events).toEqual([event]);

    const gateway = new FakeEmailGateway(NOW);
    const intent = fixture<EmailIntent>({
      id: "018f0000-0000-7000-8000-000000000201",
      kind: "support_acknowledgement",
      recipient: { address: "person@example.test" },
      locale: "en-GB",
      occurredAt: NOW,
      dedupeKeyDigest: DIGEST,
      presentation: { supportReference: "SUP-1", categoryLabel: "Technical" },
    });
    await expect(gateway.send(intent)).resolves.toMatchObject({
      status: "accepted",
      providerMessageId: "fake-email-1",
    });
    await expect(gateway.send(intent)).resolves.toEqual({
      status: "deduplicated",
    });
    await expect(
      gateway.send(
        fixture<EmailIntent>({
          ...intent,
          dedupeKeyDigest: "b".repeat(64),
          expiresAt: NOW,
        }),
      ),
    ).resolves.toEqual({ status: "expired" });
    expect(gateway.sent).toEqual([intent]);
  });

  it("models billing reads, mutations, and missing subscriptions", async () => {
    const subscription = fixture<BillingSubscriptionDto>({
      id: "018f0000-0000-7000-8000-000000000301",
      state: "active",
      plan: "pro",
      currentPeriodStartsAt: NOW,
      currentPeriodEndsAt: LATER,
      cancelAtPeriodEnd: false,
      projectionVersion: 1n,
      updatedAt: NOW,
    });
    const summary = fixture<BillingSummaryDto>({
      subscription,
      recentTransactions: [],
      managementAvailable: true,
      reconciliationPending: false,
    });
    const entitlement = fixture<EntitlementSummaryDto>({ id: "entitlement-1" });
    const preview = fixture<PricePreviewDto>({ offerKey: "pro" });
    const gateway = new FakeBillingGateway({
      preview,
      summary,
      entitlements: [entitlement],
      checkoutExpiresAt: LATER,
    });
    const principal = fixture<StartCheckoutCommand["principal"]>({
      kind: "user",
      userId: "u1",
    });
    const checkout = fixture<StartCheckoutCommand>({
      principal,
      offerKey: "pro",
      billingTerm: "monthly",
      requestId: REQUEST_ID,
      idempotencyKeyDigest: DIGEST,
    });

    await expect(gateway.previewPrice(fixture({}))).resolves.toBe(preview);
    await expect(gateway.startCheckout(checkout)).resolves.toMatchObject({
      transactionId: REQUEST_ID,
      checkoutReference: `fake-checkout:${REQUEST_ID}`,
    });
    await expect(gateway.changeSubscription(fixture({}))).resolves.toBe(subscription);
    await expect(gateway.cancelSubscription(fixture({}))).resolves.toBe(subscription);
    await expect(gateway.getAuthoritativeSummary(fixture<OwnerRef>({}))).resolves.toBe(summary);
    await expect(
      gateway.getAuthoritativeEntitlements(fixture<OwnerRef>({}), REQUEST_ID),
    ).resolves.toEqual([entitlement]);
    expect(gateway.calls).toEqual([
      "previewPrice",
      "startCheckout",
      "changeSubscription",
      "cancelSubscription",
      "getAuthoritativeSummary",
      "getAuthoritativeEntitlements",
    ]);

    const { subscription: _subscription, ...summaryWithoutSubscription } = summary;
    const missing = new FakeBillingGateway({
      preview,
      summary: summaryWithoutSubscription,
      entitlements: [],
      checkoutExpiresAt: LATER,
    });
    await expect(missing.changeSubscription(fixture({}))).rejects.toThrow(
      "fake_subscription_missing",
    );
    await expect(missing.cancelSubscription(fixture({}))).rejects.toThrow(
      "fake_subscription_missing",
    );
  });

  it("provides deterministic clocks and every canonical ID family", () => {
    const clock = new FakeClock(NOW);
    expect(clock.now()).toBe(NOW);
    clock.set(LATER);
    expect(clock.now()).toBe(LATER);

    const ids = new SequenceIdGenerator();
    const generated = [
      ids.uuid(),
      ids.requestId(),
      ids.operationId(),
      ids.auditEventId(),
      ids.webhookEventId(),
      ids.jobId(),
    ];
    expect(new Set(generated)).toHaveLength(6);
    expect(generated).toEqual(
      generated.map(
        (_, index) => `018f0000-0000-7000-8000-${(index + 1).toString(16).padStart(12, "0")}`,
      ),
    );
  });

  it("models redacted Keygen primitives and one-use disclosure", async () => {
    const licenceId = fixture<KeygenLicenceId>("keygen-licence-1");
    const policyId = fixture<KeygenPolicyId>("keygen-policy-1");
    const machineId = fixture<KeygenMachineId>("keygen-machine-1");
    const licence = fixture<KeygenLicenceSnapshot>({
      environment: "sandbox",
      licenceId,
      policyId,
      status: "active",
      keySuffix: "ABCD",
      activationLimit: 2,
      activeActivationCount: 1,
      authoritativeAt: NOW,
    });
    const machine = fixture<KeygenMachineSnapshot>({
      environment: "sandbox",
      machineId,
      licenceId,
      status: "active",
      platform: "macos",
      architecture: "arm64",
      activatedAt: NOW,
    });
    const secret = new FakeOneTimeLicenceSecret("server-only-key");
    const gateway = new FakeLicensingGateway(
      [{ provisioningKey: "provision-1", licence }],
      [machine],
      { outcome: "available", secret },
    );

    await expect(
      gateway.provision(fixture({ environment: "sandbox", provisioningKey: "provision-1" })),
    ).resolves.toEqual({ disposition: "unchanged", licence });
    await expect(gateway.findByProvisioningKey("sandbox", "provision-1")).resolves.toBe(licence);
    await expect(
      gateway.findByProvisioningKey("production", "provision-1"),
    ).resolves.toBeUndefined();
    await expect(gateway.getLicence("sandbox", licenceId)).resolves.toBe(licence);
    await expect(gateway.getLicence("production", licenceId)).resolves.toBeUndefined();
    await expect(gateway.listMachines("sandbox", licenceId)).resolves.toEqual([machine]);
    await expect(gateway.listMachines("production", licenceId)).resolves.toEqual([]);
    await expect(
      gateway.activateMachine(fixture({ environment: "sandbox", licenceId })),
    ).resolves.toBe(machine);
    await expect(
      gateway.activateMachine(fixture({ environment: "production", licenceId })),
    ).rejects.toThrow("fake_machine_missing");
    await expect(
      gateway.deactivateMachine("sandbox", machineId, REQUEST_ID),
    ).resolves.toMatchObject({
      status: "deactivated",
    });
    await expect(gateway.deactivateMachine("production", machineId, REQUEST_ID)).rejects.toThrow(
      "fake_machine_missing",
    );
    await expect(gateway.revokeLicence("sandbox", licenceId, REQUEST_ID)).resolves.toMatchObject({
      status: "revoked",
    });
    await expect(gateway.revokeLicence("production", licenceId, REQUEST_ID)).rejects.toThrow(
      "fake_licence_missing",
    );
    await expect(
      gateway.retrieveOneTimeDisclosure("sandbox", licenceId, REQUEST_ID),
    ).resolves.toEqual({ outcome: "available", secret });
    await expect(secret.consume(async (value) => value.length)).resolves.toBe(15);
    await expect(secret.consume(async (value) => value)).rejects.toThrow(
      "fake_licence_secret_already_consumed",
    );
  });
});

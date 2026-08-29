// cspell:words Miyuki Þórsdóttir
import { describe, expect, it } from "vitest";

import { allPreviewRequests, previewRequest } from "../../../../emails/preview-fixtures";
import { buildEmailCopy } from "./catalogue";
import { EMAIL_TEMPLATE_IDS } from "./template-types";

describe("email template catalogue", () => {
  it("has one deterministic template for every declared lifecycle ID", () => {
    const requests = allPreviewRequests();
    expect(requests).toHaveLength(39);
    expect(new Set(EMAIL_TEMPLATE_IDS).size).toBe(EMAIL_TEMPLATE_IDS.length);
    expect(requests.map(({ templateId }) => templateId).toSorted()).toEqual(
      EMAIL_TEMPLATE_IDS.toSorted(),
    );
  });

  it("builds bounded subjects, preheader text and content for every synthetic preview", () => {
    for (const request of allPreviewRequests()) {
      const copy = buildEmailCopy(request);
      expect(copy.subject.length).toBeGreaterThan(0);
      expect(copy.subject.length).toBeLessThanOrEqual(160);
      expect(copy.preheader.length).toBeLessThanOrEqual(200);
      expect(copy.subject).not.toMatch(/[\r\n]/u);
      expect(copy.heading.length).toBeGreaterThan(0);
      expect(copy.paragraphs.length).toBeGreaterThan(0);
    }
  });

  it("does not place sensitive fixture values or private details in subjects", () => {
    for (const request of allPreviewRequests()) {
      const { subject } = buildEmailCopy(request);
      expect(subject).not.toContain("Miyuki");
      expect(subject).not.toContain("SUPPORT-2026-0042");
      expect(subject).not.toContain("£120.00");
      expect(subject).not.toContain("1.4.0");
    }
  });

  it("avoids common spam-style urgency and punctuation in every subject", () => {
    const subjects = allPreviewRequests().map((request) => buildEmailCopy(request).subject);

    expect(subjects.join("\n")).not.toMatch(/(?:act now|buy now|free money|limited time|winner)/iu);
    expect(subjects.join("\n")).not.toMatch(/[!?]{2,}/u);
    expect(subjects.every((subject) => subject !== subject.toLocaleUpperCase("en-GB"))).toBe(true);
  });

  it("separates essential email from marketing preference controls", () => {
    const copies = allPreviewRequests().map(buildEmailCopy);
    const essentialLabels = copies
      .filter((copy) => copy.category === "essential")
      .flatMap((copy) => [copy.primaryAction?.label, copy.secondaryAction?.label])
      .filter((label) => label !== undefined)
      .join(" ");
    const marketingLabels = copies
      .filter((copy) => copy.category === "marketing")
      .flatMap((copy) => [copy.primaryAction?.label, copy.secondaryAction?.label]);

    expect(essentialLabels).not.toMatch(/preference|unsubscribe/iu);
    expect(marketingLabels).toContain("Manage email preferences");
  });

  it("accepts international names and rejects control-character injection", () => {
    const request = previewRequest("email_verification_requested");
    expect(
      buildEmailCopy({
        ...request,
        payload: { ...request.payload, recipientDisplayName: "李 Miyuki García Þórsdóttir" },
      }).greeting,
    ).toBe("Hello 李 Miyuki García Þórsdóttir,");

    expect(() =>
      buildEmailCopy({
        ...request,
        payload: {
          ...request.payload,
          recipientDisplayName: "Injected\r\nBcc: victim@example.invalid",
        },
      }),
    ).toThrow(/control characters/u);

    expect(() =>
      buildEmailCopy({
        ...request,
        payload: { ...request.payload, recipientDisplayName: "界".repeat(81) },
      }),
    ).toThrow(/too long/u);
  });

  it("distinguishes both recipients of an ownership transfer without naming the organisation", () => {
    const request = previewRequest("organisation_ownership_transferred");
    const newOwner = buildEmailCopy(request);
    const previousOwner = buildEmailCopy({
      ...request,
      payload: { ...request.payload, recipientRole: "previous_owner" },
    });

    expect(newOwner.paragraphs.join(" ")).toContain("became the owner");
    expect(previousOwner.paragraphs.join(" ")).toContain("no longer the owner");
    expect([...newOwner.paragraphs, ...previousOwner.paragraphs].join(" ")).not.toContain(
      "Private Research Tenant",
    );
  });
});

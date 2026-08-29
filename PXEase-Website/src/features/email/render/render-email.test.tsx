import { createHash } from "node:crypto";

import { describe, expect, it } from "vitest";

import { allPreviewRequests, previewRequest } from "../../../../emails/preview-fixtures";
import { EXPECTED_RENDER_SHA256 } from "./__snapshots__/lifecycle-render-sha256";
import { renderEmail } from "./render-email";

describe("React Email rendering", () => {
  it("renders every lifecycle template with HTML/plain-text parity and no image dependency", async () => {
    const results = await Promise.all(
      allPreviewRequests().map(async (request) => ({
        rendered: await renderEmail(request),
        templateId: request.templateId,
      })),
    );

    for (const { rendered } of results) {
      expect(rendered.html).toMatch(/^<!DOCTYPE html/iu);
      expect(rendered.html).toMatch(/<html[^>]+\blang="en"/iu);
      expect(rendered.html).toContain("<h1");
      expect(rendered.html.match(/<h1\b/giu)).toHaveLength(1);
      expect(rendered.html).toContain('role="presentation"');
      expect(rendered.html).not.toMatch(/<img\b/iu);
      expect(rendered.html).not.toMatch(/utm_/iu);
      expect(rendered.html).not.toMatch(/<a\b[^>]*>\s*<\/a>/iu);
      expect(rendered.text.length).toBeGreaterThan(80);
      expect(rendered.text).not.toMatch(/<[^>]+>/u);
      expect(Math.max(...rendered.text.split("\n").map((line) => line.length))).toBeLessThan(300);
    }

    const renderHashes = Object.fromEntries(
      results.map(({ rendered, templateId }) => [
        templateId,
        createHash("sha256").update(JSON.stringify(rendered)).digest("hex"),
      ]),
    );
    expect(renderHashes).toEqual(EXPECTED_RENDER_SHA256);
  }, 30_000);

  it("escapes hostile display text in HTML while retaining readable plain text", async () => {
    const base = previewRequest("email_verification_requested");
    const rendered = await renderEmail({
      ...base,
      payload: {
        ...base.payload,
        recipientDisplayName: '<script>alert("email")</script>',
      },
    });

    expect(rendered.html).not.toContain("<script>alert");
    expect(rendered.html).toContain("&lt;script&gt;");
    expect(rendered.text).toContain('<script>alert("email")</script>');
  });

  it("keeps consent management out of an essential security email", async () => {
    const rendered = await renderEmail(previewRequest("password_changed"));
    expect(rendered.text).toContain("It is not marketing.");
    expect(rendered.text).not.toMatch(/unsubscribe|email preferences/iu);
  });

  it("includes preference management in optional product email", async () => {
    const rendered = await renderEmail(previewRequest("marketing_double_opt_in_requested"));
    expect(rendered.text).toMatch(/Manage (?:your )?email preferences/iu);
  });
});

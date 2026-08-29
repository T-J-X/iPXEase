import { describe, expect, it } from "vitest";

import type { EmailCopy, RenderedEmail } from "../model/delivery";
import { assertRecipientNotRepeated, assertRenderedEmailPolicy } from "./rendered-email-policy";

const copy: EmailCopy = {
  category: "essential",
  subject: "Safe subject",
  preheader: "Safe preheader",
  heading: "Safe heading",
  greeting: "Hello,",
  paragraphs: ["Safe body."],
};

const rendered: RenderedEmail = {
  category: "essential",
  templateId: "test",
  subject: "Safe subject",
  preheader: "Safe preheader",
  html: "<html><body><h1>Safe heading</h1><p>Hello,</p><p>Safe body.</p></body></html>",
  text: "Safe heading\n\nHello,\n\nSafe body.",
};

describe("rendered email policy", () => {
  it("accepts semantically equivalent HTML and plain text", () => {
    expect(() => assertRenderedEmailPolicy(rendered, copy)).not.toThrow();
  });

  it.each([
    '<img src="https://tracker.example/pixel">',
    "<script>alert(1)</script>",
    '<a href="javascript:alert(1)">bad</a>',
    '<form action="https://example.invalid">bad</form>',
  ])("rejects active or tracking HTML: %s", (html) => {
    expect(() =>
      assertRenderedEmailPolicy({ ...rendered, html: rendered.html + html }, copy),
    ).toThrow(/forbidden/iu);
  });

  it.each([
    "API key re_0123456789abcdefghijkl",
    "Bearer abcdefghijklmnopqrstuvwxyz",
    "Licence TEST-ONLY-SAFE-CODE",
    "Card 4111 1111 1111 1111",
  ])("rejects secret or payment-like content: %s", (secret) => {
    expect(() =>
      assertRenderedEmailPolicy(
        {
          ...rendered,
          html: `${rendered.html}<p>${secret}</p>`,
          text: `${rendered.text}\n${secret}`,
        },
        copy,
      ),
    ).toThrow(/contains|payment-card/iu);
  });

  it("rejects recipient PII repeated in the content", () => {
    expect(() =>
      assertRecipientNotRepeated(
        { ...rendered, text: `${rendered.text}\ncustomer@example.invalid` },
        "customer@example.invalid",
      ),
    ).toThrow(/recipient/iu);
  });
});

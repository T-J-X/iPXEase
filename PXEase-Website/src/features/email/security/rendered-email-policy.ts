import type { EmailCopy, RenderedEmail } from "../model/delivery";
import { assertSafeHeaderValue } from "./presentation-values";

const FORBIDDEN_HTML = [
  /<script\b/iu,
  /<form\b/iu,
  /<iframe\b/iu,
  /<img\b/iu,
  /javascript:/iu,
  /data:text\/html/iu,
  /utm_(?:source|medium|campaign|term|content)=/iu,
];

const SECRET_PATTERNS = [
  { name: "provider API key", pattern: /\b(?:re|sk)_[A-Za-z0-9_-]{16,}\b/u },
  { name: "bearer credential", pattern: /\bBearer\s+[A-Za-z0-9._~+/-]{12,}=*/iu },
  {
    name: "licence or recovery code",
    pattern: /\b[A-Z0-9]{4,8}(?:-[A-Z0-9]{4,8}){3,}\b/u,
  },
];

export function assertRenderedEmailPolicy(rendered: RenderedEmail, copy: EmailCopy): void {
  assertSafeHeaderValue(rendered.subject, "subject", 160);
  assertSafeHeaderValue(rendered.preheader, "preheader", 200);

  if (rendered.html.length === 0 || rendered.html.length > 250_000) {
    throw new RenderedEmailPolicyError("HTML size is outside the permitted range.");
  }
  if (rendered.text.length === 0 || rendered.text.length > 50_000) {
    throw new RenderedEmailPolicyError("Plain-text size is outside the permitted range.");
  }

  for (const pattern of FORBIDDEN_HTML) {
    if (pattern.test(rendered.html)) {
      throw new RenderedEmailPolicyError(
        "Rendered HTML contains forbidden active or tracking content.",
      );
    }
  }

  assertNoSecretMaterial(withoutUrls(rendered.html));
  assertNoSecretMaterial(withoutUrls(rendered.text));
  assertNoPaymentCard(rendered.text);
  assertTextParity(rendered.text, copy);

  if (copy.category === "essential" && /unsubscribe/iu.test(rendered.html)) {
    throw new RenderedEmailPolicyError("Essential email contains unsubscribe wording.");
  }

  if (
    copy.category === "marketing" &&
    !/Manage (?:your )?email preferences/iu.test(rendered.text)
  ) {
    throw new RenderedEmailPolicyError("Marketing email has no preference-management link.");
  }
}

export function assertRecipientNotRepeated(rendered: RenderedEmail, recipient: string): void {
  const address = recipient.toLocaleLowerCase("en-GB");
  if (
    rendered.html.toLocaleLowerCase("en-GB").includes(address) ||
    rendered.text.toLocaleLowerCase("en-GB").includes(address)
  ) {
    throw new RenderedEmailPolicyError("Recipient address is repeated in message content.");
  }
}

function assertTextParity(text: string, copy: EmailCopy): void {
  const normalisedText = normalise(text);
  const required = [
    copy.heading,
    copy.greeting,
    ...copy.paragraphs,
    ...(copy.details?.flatMap((detail) => [detail.label, detail.value]) ?? []),
    ...(copy.primaryAction === undefined ? [] : [copy.primaryAction.label]),
    ...(copy.secondaryAction === undefined ? [] : [copy.secondaryAction.label]),
  ];

  for (const value of required) {
    if (!normalisedText.includes(normalise(value))) {
      throw new RenderedEmailPolicyError(`Plain text is missing required content: ${value}`);
    }
  }
}

function assertNoSecretMaterial(value: string): void {
  for (const { name, pattern } of SECRET_PATTERNS) {
    if (pattern.test(value)) {
      throw new RenderedEmailPolicyError(`Rendered email contains a ${name}.`);
    }
  }
}

function assertNoPaymentCard(value: string): void {
  const candidates = value.match(/(?:\d[ -]?){13,19}/gu) ?? [];
  for (const candidate of candidates) {
    const digits = candidate.replace(/\D/gu, "");
    if (digits.length >= 13 && digits.length <= 19 && luhnValid(digits)) {
      throw new RenderedEmailPolicyError("Rendered email contains payment-card-like data.");
    }
  }
}

function luhnValid(digits: string): boolean {
  let total = 0;
  let doubleDigit = false;
  for (let index = digits.length - 1; index >= 0; index -= 1) {
    let value = Number(digits[index]);
    if (doubleDigit) {
      value *= 2;
      if (value > 9) value -= 9;
    }
    total += value;
    doubleDigit = !doubleDigit;
  }
  return total % 10 === 0;
}

function withoutUrls(value: string): string {
  return value.replace(/https:\/\/[^\s<>'"]+/giu, "[secure link]");
}

function normalise(value: string): string {
  return value.normalize("NFC").replace(/\s+/gu, " ").trim().toLocaleLowerCase("en-GB");
}

export class RenderedEmailPolicyError extends Error {
  readonly code = "unsafe_rendered_email";

  constructor(message: string) {
    super(message);
    this.name = "RenderedEmailPolicyError";
  }
}

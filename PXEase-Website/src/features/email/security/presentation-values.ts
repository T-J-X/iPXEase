export function safeInlineText(value: string, field: string, maximumLength = 160): string {
  const canonical = value.normalize("NFC");

  if (hasControlCharacter(canonical)) {
    throw new EmailPresentationError(field, "contains control characters");
  }

  const normalised = canonical.trim().replace(/\s+/gu, " ");

  if (normalised.length === 0) {
    throw new EmailPresentationError(field, "must not be empty");
  }

  if (Array.from(normalised).length > maximumLength) {
    throw new EmailPresentationError(field, "is too long");
  }

  return normalised;
}

export function optionalRecipientName(value: string | undefined): string | undefined {
  if (value === undefined || value.trim().length === 0) {
    return undefined;
  }

  return safeInlineText(value, "recipient display name", 80);
}

export function assertSafeHeaderValue(value: string, field: string, maximumLength: number): void {
  if (value.length === 0 || value.length > maximumLength) {
    throw new EmailPresentationError(field, "has an invalid length");
  }

  if (value.includes("\r") || value.includes("\n") || value.includes("\u0000")) {
    throw new EmailPresentationError(field, "contains a header delimiter");
  }
}

export function assertRecipientAddress(value: string): void {
  if (value.length === 0 || value.length > 320 || hasControlCharacter(value)) {
    throw new EmailPresentationError("recipient", "is invalid");
  }

  if (/\s/u.test(value)) {
    throw new EmailPresentationError("recipient", "contains whitespace");
  }

  const separator = value.lastIndexOf("@");
  if (separator < 1 || separator === value.length - 1) {
    throw new EmailPresentationError("recipient", "is invalid");
  }
}

function hasControlCharacter(value: string): boolean {
  for (const character of value) {
    const codePoint = character.codePointAt(0);
    if (
      codePoint !== undefined &&
      (codePoint <= 0x1f ||
        (codePoint >= 0x7f && codePoint <= 0x9f) ||
        codePoint === 0x2028 ||
        codePoint === 0x2029)
    ) {
      return true;
    }
  }
  return false;
}

export function assertIdempotencyKey(value: string): void {
  if (value.length === 0 || value.length > 200) {
    throw new EmailPresentationError("dedupe key", "has an invalid length");
  }

  if (!/^email\/[A-Za-z0-9_./:-]+$/u.test(value)) {
    throw new EmailPresentationError(
      "dedupe key",
      "must be an opaque email key without recipient data",
    );
  }
}

export class EmailPresentationError extends Error {
  readonly code = "invalid_email_presentation";

  constructor(field: string, reason: string) {
    super(`Email ${field} ${reason}.`);
    this.name = "EmailPresentationError";
  }
}

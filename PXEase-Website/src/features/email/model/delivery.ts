export type EmailCategory = "essential" | "marketing";

declare const safeEmailUrlBrand: unique symbol;

/**
 * A URL produced by the server-side email link allowlist. Do not cast arbitrary
 * strings to this type. Use the builders in `links/safe-email-links`.
 */
export type SafeEmailUrl = string & { readonly [safeEmailUrlBrand]: true };

export interface EmailAction {
  readonly label: string;
  readonly url: SafeEmailUrl;
  readonly expiresAtLabel?: string;
}

export interface EmailDetail {
  readonly label: string;
  readonly value: string;
}

export interface EmailCopy {
  readonly category: EmailCategory;
  readonly subject: string;
  readonly preheader: string;
  readonly heading: string;
  readonly greeting: string;
  readonly paragraphs: readonly string[];
  readonly details?: readonly EmailDetail[];
  readonly primaryAction?: EmailAction;
  readonly secondaryAction?: EmailAction;
}

export interface RenderedEmail {
  readonly category: EmailCategory;
  readonly templateId: string;
  readonly subject: string;
  readonly preheader: string;
  readonly html: string;
  readonly text: string;
}

export interface EmailDeliveryRequest extends RenderedEmail {
  readonly dedupeKey: string;
  readonly recipient: string;
}

export type EmailDeliveryOutcome =
  | {
      readonly status: "sent";
      readonly providerId: string;
    }
  | {
      readonly status: "rejected";
      readonly code: string;
      readonly providerStatusCode: number | null;
      readonly retryable: boolean;
    };

/** Internal transport port. The C1 adapter binds this to W05's EmailGateway. */
export interface EmailDeliveryTransport {
  send(request: EmailDeliveryRequest): Promise<EmailDeliveryOutcome>;
}

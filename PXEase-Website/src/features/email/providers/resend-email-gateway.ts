import "server-only";

import { Resend } from "resend";

import type { EmailIntent, EmailSendResult } from "@/contracts/email";
import type { Clock } from "@/contracts/gateways/clock";
import type { EmailGateway } from "@/contracts/gateways/email";

import type {
  EmailDeliveryOutcome,
  EmailDeliveryRequest,
  EmailDeliveryTransport,
} from "../model/delivery";
import { isRetryableProviderFailure } from "../outbox/retry-policy";
import {
  assertIdempotencyKey,
  assertRecipientAddress,
  assertSafeHeaderValue,
} from "../security/presentation-values";
import { assertRecipientNotRepeated } from "../security/rendered-email-policy";
import type { RenderEmailIntent } from "../templates/project-email-intent";

export type ResendDeliveryEnvironment = "production" | "staging";

export type ResendDeliveryAuthorisation =
  "operator_authorised_production" | "operator_authorised_staging_sandbox";

export interface ResendEmailGatewayConfiguration {
  readonly apiKey: string;
  readonly authorisation: ResendDeliveryAuthorisation;
  readonly environment: ResendDeliveryEnvironment;
  readonly from: string;
  readonly replyTo?: string;
  /** Exact recipient allowlist required for a staging sandbox. */
  readonly sandboxRecipients?: readonly string[];
}

export interface ResendEmailGatewayDependencies {
  readonly clock: Clock;
  readonly render: RenderEmailIntent;
}

/** Canonical W05 gateway. Rendering and Resend stay behind EmailGateway. */
export function createResendEmailGateway(
  configuration: ResendEmailGatewayConfiguration,
  dependencies: ResendEmailGatewayDependencies,
): EmailGateway {
  const transport = createResendDeliveryTransport(configuration);

  return {
    async send(intent): Promise<EmailSendResult> {
      try {
        const expiryCheckAt = dependencies.clock.now();
        if (intent.expiresAt !== undefined && isExpired(intent.expiresAt, expiryCheckAt)) {
          return { status: "expired" };
        }

        const rendered = await dependencies.render(intent);
        const outcome = await transport.send({
          ...rendered,
          recipient: intent.recipient.address,
          dedupeKey: providerDedupeKey(intent),
        });

        if (outcome.status === "sent") {
          return {
            status: "accepted",
            providerMessageId: outcome.providerId,
            acceptedAt: dependencies.clock.now(),
          };
        }

        return {
          status: outcome.retryable ? "rejected_retryable" : "rejected_permanent",
          safeErrorCode: outcome.code,
        };
      } catch {
        return { status: "rejected_permanent", safeErrorCode: "render_policy_rejected" };
      }
    },
  };
}

/**
 * Resend 6.25.0 transport. Local, test and preview environments are absent by
 * design and must use the fake inbox instead.
 */
function createResendDeliveryTransport(
  configuration: ResendEmailGatewayConfiguration,
): EmailDeliveryTransport {
  assertGatewayConfiguration(configuration);
  const resend = new Resend(configuration.apiKey);
  const sandboxRecipients = new Set(
    configuration.sandboxRecipients?.map((recipient) => recipient.toLocaleLowerCase("en-GB")),
  );

  return {
    async send(request): Promise<EmailDeliveryOutcome> {
      assertDeliveryRequest(request);
      assertRecipientNotRepeated(request, request.recipient);

      if (
        configuration.environment === "staging" &&
        !sandboxRecipients.has(request.recipient.toLocaleLowerCase("en-GB"))
      ) {
        return rejected("sandbox_recipient_not_allowlisted", null, false);
      }

      try {
        const { data, error } = await resend.emails.send(
          {
            from: configuration.from,
            to: [request.recipient],
            subject: request.subject,
            html: request.html,
            text: request.text,
            ...(configuration.replyTo === undefined ? {} : { replyTo: configuration.replyTo }),
          },
          { idempotencyKey: request.dedupeKey },
        );

        if (error !== null) {
          return rejected(
            error.name,
            error.statusCode,
            isRetryableProviderFailure(error.name, error.statusCode),
          );
        }

        return { status: "sent", providerId: data.id };
      } catch {
        return rejected("application_error", null, true);
      }
    },
  };
}

function providerDedupeKey(intent: EmailIntent): string {
  const value = `email/${intent.kind}/${intent.dedupeKeyDigest}`;
  assertIdempotencyKey(value);
  return value;
}

function isExpired(expiresAt: string, now: string): boolean {
  const expiry = new Date(expiresAt).getTime();
  const current = new Date(now).getTime();
  if (!Number.isFinite(expiry) || !Number.isFinite(current)) {
    throw new ResendEmailConfigurationError("Canonical email timestamps are invalid.");
  }
  return expiry <= current;
}

function assertGatewayConfiguration(configuration: ResendEmailGatewayConfiguration): void {
  if (configuration.environment !== "production" && configuration.environment !== "staging") {
    throw new ResendEmailConfigurationError(
      "Development, test and preview must use the fake inbox.",
    );
  }

  if (
    configuration.environment === "production" &&
    configuration.authorisation !== "operator_authorised_production"
  ) {
    throw new ResendEmailConfigurationError("Production delivery is not explicitly authorised.");
  }

  if (
    configuration.environment === "staging" &&
    configuration.authorisation !== "operator_authorised_staging_sandbox"
  ) {
    throw new ResendEmailConfigurationError(
      "Staging sandbox delivery is not explicitly authorised.",
    );
  }

  if (configuration.environment === "staging" && !configuration.sandboxRecipients?.length) {
    throw new ResendEmailConfigurationError("Staging sandbox recipients are not allowlisted.");
  }

  if (!configuration.apiKey.startsWith("re_") || configuration.apiKey.length < 16) {
    throw new ResendEmailConfigurationError("Resend credential is missing or malformed.");
  }

  assertSafeHeaderValue(configuration.from, "sender", 320);
  if (configuration.replyTo !== undefined) {
    assertSafeHeaderValue(configuration.replyTo, "reply-to", 320);
  }
}

function assertDeliveryRequest(request: EmailDeliveryRequest): void {
  assertRecipientAddress(request.recipient);
  assertIdempotencyKey(request.dedupeKey);
  assertSafeHeaderValue(request.subject, "subject", 160);

  if (request.html.length === 0 || request.text.length === 0) {
    throw new ResendEmailConfigurationError("Both HTML and plain text are required.");
  }
}

function rejected(
  code: string,
  providerStatusCode: number | null,
  retryable: boolean,
): EmailDeliveryOutcome {
  return { status: "rejected", code, providerStatusCode, retryable };
}

export class ResendEmailConfigurationError extends Error {
  readonly code = "invalid_resend_email_configuration";

  constructor(message: string) {
    super(message);
    this.name = "ResendEmailConfigurationError";
  }
}

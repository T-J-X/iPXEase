"use client";

import Link from "next/link";
import { useActionState, useCallback, useEffect, useRef } from "react";

import { PrimaryButton } from "@/components/ui/Button";
import { Checkbox } from "@/components/ui/Checkbox";
import { ErrorSummary, type ErrorSummaryItem } from "@/components/ui/ErrorSummary";
import { Field, TextField } from "@/components/ui/Field";
import { InfoNotice, SuccessNotice, WarningNotice } from "@/components/ui/Notice";
import { Select, type SelectOption } from "@/components/ui/Select";
import {
  submitSupportRequest,
  INITIAL_SUPPORT_ACTION_STATE,
  SUPPORT_CONSENT_VERSION,
  SUPPORT_FORM_FIELDS,
  type SupportActionState,
  type SupportActionSuccess,
  type SupportFormField,
  type SupportTopic,
} from "@/features/support/public";
import type { SafeFieldErrorCode } from "@/lib/security/safe-problem";

import styles from "./trust-support-legal.module.css";

const TOPIC_OPTIONS = Object.freeze([
  { value: "", label: "Choose a topic", disabled: true },
  { value: "account-access", label: "Account access" },
  { value: "licensing-activation", label: "Licensing or activation" },
  { value: "billing-purchase", label: "Billing or purchase" },
  { value: "release-download", label: "Release or download" },
  { value: "security-concern", label: "Security concern" },
  { value: "other", label: "Something else" },
] satisfies readonly SelectOption[]);

function firstError(state: SupportActionState, field: SupportFormField): string | undefined {
  const code = state.state === "validation_error" ? state.fieldErrors[field]?.[0] : undefined;
  return code ? fieldErrorCopy(field, code) : undefined;
}

function summaryItems(state: SupportActionState): ErrorSummaryItem[] {
  if (state.state !== "validation_error") return [];
  return SUPPORT_FORM_FIELDS.flatMap((field) =>
    (state.fieldErrors[field] ?? []).map((code) => ({
      fieldId: field === "form" ? "support-form" : `support-${field}`,
      message: fieldErrorCopy(field, code),
    })),
  );
}

const ACKNOWLEDGEMENT_COPY = Object.freeze({
  queued: "An acknowledgement has been queued.",
  "already-recorded":
    "This request was already recorded; no additional acknowledgement was queued.",
  delayed: "An email acknowledgement may be delayed; do not resubmit the same request.",
} satisfies Readonly<Record<SupportActionSuccess["confirmation"], string>>);

function acknowledgementCopy(confirmation: SupportActionSuccess["confirmation"]): string {
  return ACKNOWLEDGEMENT_COPY[confirmation];
}

const DEFAULT_ERROR_COPY: Readonly<Record<SafeFieldErrorCode, string>> = {
  required: "Enter a value.",
  invalid: "Check this value and try again.",
  too_short: "Add more detail.",
  too_long: "Shorten this value.",
  mismatch: "The values do not match.",
  already_used: "This value has already been used.",
  unsupported: "Remove unsupported content.",
};

const FIELD_ERROR_COPY: Readonly<
  Partial<Record<SupportFormField, Readonly<Partial<Record<SafeFieldErrorCode, string>>>>>
> = {
  form: {
    invalid: "Check the submitted details and try again.",
    too_long: "The request is too large. Shorten the message and try again.",
    unsupported: "Remove unexpected fields or attachments before submitting.",
  },
  name: {
    invalid: "Submit one name value.",
    too_long: "Use 80 characters or fewer for your name.",
  },
  email: {
    required: "Enter your email address.",
    invalid: "Enter one valid email address.",
    too_long: "Use an email address with 254 characters or fewer.",
  },
  topic: {
    required: "Choose what you need help with.",
    invalid: "Choose one listed support topic.",
  },
  message: {
    required: "Describe the issue.",
    invalid: "Submit one message value.",
    too_short: "Describe the issue in at least 20 characters.",
    too_long: "Keep the message to 4,000 characters or fewer.",
    unsupported: "Remove control characters, secrets, credentials, and extra email addresses.",
  },
  consent: {
    required: "Confirm that IPXEase may use these details to answer this request.",
    invalid: "Confirm the current support-contact consent.",
  },
};

function fieldErrorCopy(field: SupportFormField, code: SafeFieldErrorCode): string {
  return FIELD_ERROR_COPY[field]?.[code] ?? DEFAULT_ERROR_COPY[code];
}

function ProblemReference({ state }: { readonly state: SupportActionState }) {
  if (state.state === "idle" || state.state === "success" || state.state === "validation_error") {
    return null;
  }
  return <span className={styles.reference}>Reference {state.problem.requestId}</span>;
}

function createSubmissionKey(): string {
  return crypto.randomUUID().replaceAll("-", "_");
}

export interface SupportContactFormProps {
  readonly defaultTopic?: SupportTopic;
  readonly enabled: boolean;
}

export function SupportContactForm({ defaultTopic, enabled }: SupportContactFormProps) {
  if (!enabled) {
    return (
      <WarningNotice title="Contact collection is not available yet">
        <span>
          Named privacy approval and verified delivery, consent, and retention controls are required
          before IPXEase can collect a support message. No details are collected on this page.
          Review the self-service routes or return after every stated gate is resolved.
        </span>
      </WarningNotice>
    );
  }

  return <EnabledSupportContactForm {...(defaultTopic ? { defaultTopic } : {})} />;
}

function EnabledSupportContactForm({
  defaultTopic,
}: Pick<SupportContactFormProps, "defaultTopic">) {
  const [state, formAction, pending] = useActionState(
    submitSupportRequest,
    INITIAL_SUPPORT_ACTION_STATE,
  );
  const errorSummaryRef = useRef<HTMLDivElement>(null);
  const initialiseIdempotencyInput = useCallback((input: HTMLInputElement | null) => {
    if (input && input.value === "") input.value = createSubmissionKey();
  }, []);

  useEffect(() => {
    if (state.state === "validation_error") errorSummaryRef.current?.focus();
  }, [state]);

  const errors = summaryItems(state);
  const messageError = firstError(state, "message");

  return (
    <div className={styles.claimGroup}>
      <ErrorSummary errors={errors} ref={errorSummaryRef} />

      {state.state === "success" ? (
        <SuccessNotice live="polite" title="Your request was received">
          <span>
            {state.data.supportReference ? `Keep reference ${state.data.supportReference}. ` : ""}
            {acknowledgementCopy(state.data.confirmation)}
          </span>
        </SuccessNotice>
      ) : null}

      {state.state === "rate_limited" ? (
        <WarningNotice live="polite" title="Try again later">
          <span>
            This request path has reached its abuse limit. No support-capacity or response-time
            promise is implied. <ProblemReference state={state} />
          </span>
        </WarningNotice>
      ) : null}

      {state.state !== "idle" &&
      state.state !== "success" &&
      state.state !== "validation_error" &&
      state.state !== "rate_limited" ? (
        <WarningNotice live="polite" title="The request was not collected">
          <span>
            The support path stopped safely before confirming completion. Review the privacy state
            and try again only after the stated gate is open. <ProblemReference state={state} />
          </span>
        </WarningNotice>
      ) : null}

      <form action={formAction} className={styles.form} id="support-form">
        <InfoNotice title="Before you write">
          <span>
            Attachments are not accepted. Do not include passwords, recovery codes, licence keys,
            access tokens, IP addresses, or another person&apos;s contact details.
          </span>
        </InfoNotice>

        <input name="idempotencyKey" readOnly ref={initialiseIdempotencyInput} type="hidden" />

        <TextField
          autoComplete="name"
          error={firstError(state, "name")}
          id="support-name"
          label="Name"
          maxLength={80}
          name="name"
        />

        <TextField
          autoComplete="email"
          error={firstError(state, "email")}
          id="support-email"
          label="Email address"
          maxLength={254}
          name="email"
          required
          spellCheck={false}
          type="email"
        />

        <Select
          autoComplete="off"
          defaultValue={defaultTopic ?? ""}
          error={firstError(state, "topic")}
          id="support-topic"
          label="What do you need help with?"
          name="topic"
          options={TOPIC_OPTIONS}
          required
        />

        <Field
          error={messageError}
          hint="20–4,000 characters. Plain text only; include safe reproduction steps rather than secrets."
          id="support-message"
          label="Message"
          required
        >
          <textarea
            autoComplete="off"
            className={styles.textarea}
            maxLength={4_000}
            minLength={20}
            name="message"
            required
            rows={10}
          />
        </Field>

        <Checkbox
          error={firstError(state, "consent")}
          id="support-consent"
          label="IPXEase may use these details to answer this request."
          hint={
            <>
              This consent version applies only to this reply. Read the{" "}
              <Link className={styles.textLink} href="/legal/privacy">
                privacy notice
              </Link>
              .
            </>
          }
          name="consent"
          required
          value={SUPPORT_CONSENT_VERSION}
        />

        <div aria-hidden="true" className={styles.honeypot}>
          <label htmlFor="support-company">Leave this field empty</label>
          <input autoComplete="off" id="support-company" name="company" tabIndex={-1} type="text" />
        </div>

        <div className={styles.actionRow}>
          <PrimaryButton
            disabled={state.state === "success"}
            isPending={pending}
            pendingLabel="Submitting request…"
            type="submit"
          >
            Submit support request
          </PrimaryButton>
        </div>

        <noscript className={styles.noscript}>
          The contact action needs JavaScript for client-generated duplicate protection. The support
          and licensing guides remain available without JavaScript.
        </noscript>
      </form>
      <p className={styles.printFormNotice}>
        The interactive support form is omitted from print. Use the current online privacy and
        delivery state before sharing any contact details.
      </p>
    </div>
  );
}

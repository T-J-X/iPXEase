"use client";

// cspell:words Faccount Flicence noarchive remask

import Link from "next/link";
import { useCallback, useEffect, useId, useRef, useState, useTransition } from "react";
import type { FormEvent } from "react";

import { PrimaryButton, QuietButton } from "@/components/ui/Button";
import { CopyButton } from "@/components/ui/CopyButton";
import {
  IPXEASE_MUTATION_HEADER,
  IPXEASE_MUTATION_HEADER_VALUE,
  LICENCE_REVEAL_ROUTE,
} from "@/features/licensing/public/reveal-licence-key-http-contract";
import {
  isSafeRequestId,
  problemToActionState,
  SAFE_PROBLEM_CODES,
  SAFE_PROBLEM_DEFINITIONS,
  SAFE_PROBLEM_TYPE_BASE,
  SECURITY_ACTION_STATES,
  type SafeProblem,
  type SafeProblemCode,
  type SecurityActionState,
} from "@/lib/security/safe-problem";

import styles from "./account.module.css";
import { containsAsciiControlCharacter, getSafeRevealedSecret } from "./presentation";

type RevealFailureState = Exclude<SecurityActionState, "success">;
const REVEAL_BODY_LIMIT_BYTES = 4_096;
const REVEAL_REQUEST_TIMEOUT_MS = 15_000;

export type LicenceRevealState =
  | Readonly<{ status: "idle" }>
  | Readonly<{
      status: "revealed";
      value: string;
      displayUntil: string;
    }>
  | Readonly<{
      status: "failure";
      failureState: RevealFailureState;
      requestId: string;
      responseStatus: number;
    }>
  | Readonly<{ status: "error" }>;

export interface LicenceSecretControlsProps {
  readonly maskedKey: string;
}

export function LicenceSecretControls({ maskedKey }: LicenceSecretControlsProps) {
  const [state, setState] = useState<LicenceRevealState>({ status: "idle" });
  const [visibilityStatus, setVisibilityStatus] = useState("");
  const [isPending, startTransition] = useTransition();
  const feedbackId = useId();
  const secretId = useId();
  const activeRequest = useRef<AbortController | null>(null);
  const ceremonyVersion = useRef(0);
  const ceremonyActive = useRef(false);
  const controls = useRef<HTMLDivElement>(null);
  const revealButton = useRef<HTMLButtonElement>(null);
  const revealedControl = useRef<HTMLButtonElement>(null);
  const restoreFocusAfterBackground = useRef(false);

  const remask = useCallback((announcement: string, restoreFocus: boolean) => {
    ceremonyVersion.current += 1;
    ceremonyActive.current = false;
    activeRequest.current?.abort();
    activeRequest.current = null;
    setState({ status: "idle" });
    setVisibilityStatus(announcement);

    if (restoreFocus && document.visibilityState === "visible") {
      window.requestAnimationFrame(() => revealButton.current?.focus());
    }
  }, []);

  useEffect(() => {
    const hideCeremony = () => {
      if (ceremonyActive.current) {
        restoreFocusAfterBackground.current =
          controls.current?.contains(document.activeElement) === true;
        remask("Full licence key hidden.", false);
      }
    };
    const hideWhenBackgrounded = () => {
      if (document.visibilityState === "hidden") {
        hideCeremony();
      } else if (restoreFocusAfterBackground.current) {
        restoreFocusAfterBackground.current = false;
        window.requestAnimationFrame(() => revealButton.current?.focus());
      }
    };

    window.addEventListener("pagehide", hideCeremony);
    document.addEventListener("visibilitychange", hideWhenBackgrounded);

    return () => {
      ceremonyVersion.current += 1;
      ceremonyActive.current = false;
      restoreFocusAfterBackground.current = false;
      activeRequest.current?.abort();
      activeRequest.current = null;
      window.removeEventListener("pagehide", hideCeremony);
      document.removeEventListener("visibilitychange", hideWhenBackgrounded);
    };
  }, [remask]);

  useEffect(() => {
    if (state.status !== "revealed") {
      return undefined;
    }

    if (document.visibilityState !== "visible") {
      let cancelled = false;
      window.queueMicrotask(() => {
        if (cancelled || document.visibilityState === "visible") {
          return;
        }

        restoreFocusAfterBackground.current =
          controls.current?.contains(document.activeElement) === true;
        remask("Full licence key hidden.", false);
      });
      return () => {
        cancelled = true;
      };
    }

    const remaining = new Date(state.displayUntil).getTime() - Date.now();
    const timer = window.setTimeout(
      () => remask("Full licence key hidden.", true),
      Math.max(0, remaining),
    );

    return () => window.clearTimeout(timer);
  }, [remask, state]);

  function reveal(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setVisibilityStatus("");
    activeRequest.current?.abort();
    const request = new AbortController();
    const version = ceremonyVersion.current + 1;
    ceremonyVersion.current = version;
    ceremonyActive.current = true;
    activeRequest.current = request;

    startTransition(async () => {
      const nextState = await requestReveal(request.signal);
      if (
        request.signal.aborted ||
        ceremonyVersion.current !== version ||
        document.visibilityState !== "visible"
      ) {
        return;
      }

      activeRequest.current = null;
      ceremonyActive.current = nextState.status === "revealed";
      setState(nextState);
      if (nextState.status === "revealed") {
        window.requestAnimationFrame(() => revealedControl.current?.focus());
      }
    });
  }

  function hideSecret() {
    // Remove the revealed value from W14 client state and the DOM immediately.
    remask("Full licence key hidden.", true);
  }

  const revealedValue = state.status === "revealed" ? state.value : null;

  return (
    <div className={styles.secret} ref={controls}>
      <div>
        <p className={styles.fieldLabel}>Licence key</p>
        <code className={styles.secretValue} translate="no">
          {revealedValue ?? maskedKey}
        </code>
      </div>

      <p className={styles.muted} id={secretId}>
        A full licence key grants product access. Reveal or copy it only where it cannot be observed
        or recorded. It is hidden again after 60 seconds or when this page moves to the background.
      </p>

      {revealedValue === null ? (
        <form
          aria-describedby={`${secretId} ${feedbackId}`}
          className={styles.form}
          onSubmit={reveal}
        >
          <PrimaryButton
            isPending={isPending}
            pendingLabel="Confirming…"
            ref={revealButton}
            type="submit"
          >
            Reveal full key
          </PrimaryButton>
        </form>
      ) : (
        <div className={styles.actionRow}>
          <CopyButton
            copiedLabel="Full licence key copied. Keep it private."
            errorLabel="The key could not be copied. Select it and copy manually."
            label="Copy full key"
            ref={revealedControl}
            value={revealedValue}
          />
          <QuietButton onClick={hideSecret} type="button">
            Hide full key
          </QuietButton>
        </div>
      )}

      <LicenceRevealFeedback id={feedbackId} state={state} />
      <p aria-atomic="true" aria-live="polite" className={styles.visuallyHidden}>
        {visibilityStatus}
      </p>
    </div>
  );
}

export async function requestReveal(parentSignal?: AbortSignal): Promise<LicenceRevealState> {
  const request = new AbortController();
  const abort = () => request.abort();
  if (parentSignal?.aborted) {
    request.abort();
  } else {
    parentSignal?.addEventListener("abort", abort, { once: true });
  }
  const deadline = globalThis.setTimeout(abort, REVEAL_REQUEST_TIMEOUT_MS);

  try {
    const response = await fetch(LICENCE_REVEAL_ROUTE, {
      body: "{}",
      cache: "no-store",
      credentials: "same-origin",
      headers: {
        "Content-Type": "application/json",
        [IPXEASE_MUTATION_HEADER]: IPXEASE_MUTATION_HEADER_VALUE,
      },
      method: "POST",
      redirect: "manual",
      signal: request.signal,
    });

    if (
      response.redirected ||
      (response.status >= 300 && response.status < 400) ||
      !hasRequiredSecretResponseHeaders(response.headers)
    ) {
      request.abort();
      await cancelResponseBody(response);
      return { status: "error" };
    }

    if (!response.headers.get("content-type")?.toLowerCase().startsWith("application/json")) {
      request.abort();
      await cancelResponseBody(response);
      return { status: "error" };
    }

    const body = await readBoundedUtf8ResponseBody(response, REVEAL_BODY_LIMIT_BYTES);
    if (body === null || body.length === 0) {
      return { status: "error" };
    }

    const result = parseLicenceRevealResponse(JSON.parse(body));
    if (
      (result.status === "revealed" && response.status !== 200) ||
      (result.status === "failure" && (response.ok || result.responseStatus !== response.status))
    ) {
      return { status: "error" };
    }

    return result;
  } catch {
    // Never render an exception, response body, or vendor detail.
    return { status: "error" };
  } finally {
    globalThis.clearTimeout(deadline);
    parentSignal?.removeEventListener("abort", abort);
  }
}

export async function readBoundedUtf8ResponseBody(
  response: Response,
  maximumBytes: number,
): Promise<string | null> {
  const contentLength = response.headers.get("content-length");
  if (contentLength !== null) {
    if (!/^\d+$/u.test(contentLength)) {
      await cancelResponseBody(response);
      return null;
    }

    const declaredBytes = Number(contentLength);
    if (!Number.isSafeInteger(declaredBytes) || declaredBytes > maximumBytes) {
      await cancelResponseBody(response);
      return null;
    }
  }

  if (response.body === null) {
    return null;
  }

  const reader = response.body.getReader();
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let body = "";
  let receivedBytes = 0;

  try {
    for (;;) {
      // Stream chunks require ordered reads to preserve backpressure and the byte cap.
      // oxlint-disable-next-line no-await-in-loop
      const chunk = await reader.read();
      if (chunk.done) {
        body += decoder.decode();
        return body;
      }

      receivedBytes += chunk.value.byteLength;
      if (receivedBytes > maximumBytes) {
        // Cancellation must finish before the request deadline is released.
        // oxlint-disable-next-line no-await-in-loop
        await cancelResponseReader(reader);
        return null;
      }

      body += decoder.decode(chunk.value, { stream: true });
    }
  } catch {
    await cancelResponseReader(reader);
    return null;
  } finally {
    reader.releaseLock();
  }
}

async function cancelResponseBody(response: Response): Promise<void> {
  try {
    await response.body?.cancel();
  } catch {
    // The request signal may already have cancelled or locked the body.
  }
}

async function cancelResponseReader(
  reader: ReadableStreamDefaultReader<Uint8Array>,
): Promise<void> {
  try {
    await reader.cancel();
  } catch {
    // Cancellation is best effort after a malformed or oversized response.
  }
}

export function parseLicenceRevealResponse(value: unknown): LicenceRevealState {
  if (!isRecord(value) || !("state" in value)) {
    return { status: "error" };
  }

  const candidate = value;
  if (candidate.state === "revealed") {
    const displayUntilValue = candidate.displayUntil;
    const safeValue =
      typeof candidate.key === "string" ? getSafeRevealedSecret(candidate.key) : null;
    const displayUntil =
      typeof displayUntilValue === "string" ? new Date(displayUntilValue).getTime() : Number.NaN;
    const remaining = displayUntil - Date.now();
    const revealedAt =
      typeof candidate.revealedAt === "string"
        ? new Date(candidate.revealedAt).getTime()
        : Number.NaN;
    const licenceIdIsSafe =
      typeof candidate.licenceId === "string" &&
      candidate.licenceId.length > 0 &&
      candidate.licenceId.length <= 200 &&
      !containsAsciiControlCharacter(candidate.licenceId);

    if (
      safeValue === null ||
      typeof displayUntilValue !== "string" ||
      !isSafeRequestId(candidate.requestId) ||
      !licenceIdIsSafe ||
      !Number.isFinite(displayUntil) ||
      !Number.isFinite(revealedAt) ||
      revealedAt > Date.now() + 5_000 ||
      displayUntil <= revealedAt ||
      displayUntil - revealedAt > 60_000 ||
      remaining <= 0 ||
      remaining > 65_000
    ) {
      return { status: "error" };
    }

    return {
      displayUntil: displayUntilValue,
      status: "revealed",
      value: safeValue,
    };
  }

  const failureState = candidate.state;
  const problem = candidate.problem;
  if (
    isRevealFailureState(failureState) &&
    isSafeRequestId(candidate.requestId) &&
    isMatchingFailureProblem(problem, candidate.requestId, failureState)
  ) {
    return {
      failureState,
      requestId: candidate.requestId,
      responseStatus: problem.status,
      status: "failure",
    };
  }

  return { status: "error" };
}

export function hasRequiredSecretResponseHeaders(headers: Headers): boolean {
  const cacheControl = headers.get("cache-control")?.toLowerCase() ?? "";
  const vary = headers.get("vary")?.toLowerCase() ?? "";
  const robots = headers.get("x-robots-tag")?.toLowerCase() ?? "";

  return (
    cacheControl.includes("private") &&
    cacheControl.includes("no-store") &&
    cacheControl.includes("max-age=0") &&
    (headers.get("cdn-cache-control")?.toLowerCase().includes("no-store") ?? false) &&
    (headers.get("vercel-cdn-cache-control")?.toLowerCase().includes("no-store") ?? false) &&
    headers.get("pragma")?.toLowerCase() === "no-cache" &&
    headers.get("expires") === "0" &&
    vary.includes("cookie") &&
    vary.includes("authorization") &&
    robots.includes("noindex") &&
    robots.includes("noarchive")
  );
}

function isMatchingFailureProblem(
  problem: unknown,
  requestId: string,
  failureState: RevealFailureState,
): problem is SafeProblem {
  if (!isCanonicalSafeProblem(problem)) {
    return false;
  }

  return problem.requestId === requestId && problemToActionState(problem) === failureState;
}

function isCanonicalSafeProblem(problem: unknown): problem is SafeProblem {
  if (
    !isRecord(problem) ||
    !isSafeProblemCode(problem.code) ||
    !isSafeRequestId(problem.requestId)
  ) {
    return false;
  }

  const definition = SAFE_PROBLEM_DEFINITIONS[problem.code];
  return (
    problem.type === `${SAFE_PROBLEM_TYPE_BASE}/${problem.code}` &&
    problem.status === definition.status &&
    problem.title === definition.title &&
    problem.detail === definition.detail &&
    (problem.retryAfterSeconds === undefined ||
      (typeof problem.retryAfterSeconds === "number" &&
        Number.isInteger(problem.retryAfterSeconds) &&
        problem.retryAfterSeconds > 0))
  );
}

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === "object" && value !== null;
}

function isSafeProblemCode(value: unknown): value is SafeProblemCode {
  return typeof value === "string" && SAFE_PROBLEM_CODES.some((code) => code === value);
}

function isSecurityActionState(value: unknown): value is SecurityActionState {
  return typeof value === "string" && SECURITY_ACTION_STATES.some((state) => state === value);
}

function isRevealFailureState(value: unknown): value is RevealFailureState {
  return isSecurityActionState(value) && value !== "success";
}

function LicenceRevealFeedback({
  id,
  state,
}: {
  readonly id: string;
  readonly state: LicenceRevealState;
}) {
  switch (state.status) {
    case "idle":
      return <p className={styles.visuallyHidden} id={id} aria-live="polite" />;
    case "revealed":
      return (
        <p className={styles.visuallyHidden} id={id} aria-live="polite">
          Full licence key revealed. Treat it like a password.
        </p>
      );
    case "failure":
      return <RevealFailureFeedback id={id} state={state} />;
    case "error":
      return (
        <p className={styles.notice} id={id} role="alert">
          The secure reveal request did not complete safely. The key remains hidden; you can retry.
        </p>
      );
    default:
      return unreachable(state);
  }
}

function unreachable(value: never): never {
  throw new Error(`Unsupported licence reveal state: ${String(value)}`);
}

function RevealFailureFeedback({
  id,
  state,
}: {
  readonly id: string;
  readonly state: Extract<LicenceRevealState, { status: "failure" }>;
}) {
  if (state.failureState === "fresh_auth_required" || state.failureState === "mfa_required") {
    return (
      <div aria-atomic="true" aria-live="polite" className={styles.notice} id={id}>
        <p>
          {state.failureState === "mfa_required"
            ? "Complete multi-factor authentication before revealing the key."
            : "Authenticate again before revealing the key."}
        </p>
        <RequestReference requestId={state.requestId} />
        <Link
          className={styles.textLink}
          href={
            state.failureState === "mfa_required"
              ? "/two-factor?returnTo=%2Faccount%2Flicence"
              : "/login?returnTo=%2Faccount%2Flicence"
          }
          prefetch={false}
        >
          Confirm identity
        </Link>
      </div>
    );
  }

  if (
    state.failureState === "authentication_required" ||
    state.failureState === "session_expired"
  ) {
    return (
      <div className={styles.notice} id={id} role="alert" aria-atomic="true">
        <p>Your secure session ended. The key remains hidden.</p>
        <RequestReference requestId={state.requestId} />
        <Link
          className={styles.textLink}
          href="/login?returnTo=%2Faccount%2Flicence"
          prefetch={false}
        >
          Sign in again
        </Link>
      </div>
    );
  }

  const messages: Readonly<
    Record<
      Exclude<
        RevealFailureState,
        "authentication_required" | "fresh_auth_required" | "mfa_required" | "session_expired"
      >,
      string
    >
  > = {
    access_denied: "The licence key is unavailable to this account. No secret was returned.",
    conflict: "The licence changed before the reveal completed. Refresh and try again.",
    error: "The secure reveal service is temporarily unavailable. The key remains hidden.",
    rate_limited: "Too many reveal requests were made. Wait before trying again.",
    validation_error: "The reveal request was rejected safely. Refresh before trying again.",
  };

  return (
    <div className={styles.notice} id={id} role="alert" aria-atomic="true">
      <p>{messages[state.failureState]}</p>
      <RequestReference requestId={state.requestId} />
    </div>
  );
}

function RequestReference({ requestId }: { readonly requestId: string }) {
  return (
    <p>
      Request reference:{" "}
      <span className={styles.requestId} translate="no">
        {requestId}
      </span>
    </p>
  );
}

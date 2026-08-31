import { enforceLicensingServerOnly } from "../only";
enforceLicensingServerOnly();

import { Buffer } from "node:buffer";

import type { ZodType } from "zod";

import {
  KEYGEN_API_ORIGIN,
  KEYGEN_API_VERSION,
  KEYGEN_MEDIA_TYPE,
  type KeygenConfig,
} from "./config";
import { KeygenRequestError, mapKeygenFailure } from "./errors";
import { keygenErrorDocumentSchema } from "./schemas";
import { verifyKeygenMessageSignature } from "./signatures";
import { KeygenOutboundPolicyError, type KeygenOutboundGuard } from "./outbound-guard";
import { readBoundedUtf8Body } from "../read-bounded-body";

type RetryMode = "never" | "safe";

export interface KeygenHttpRequest<T = void> {
  readonly method: "GET" | "POST" | "PATCH" | "DELETE";
  readonly path: string;
  readonly query?: Readonly<Record<string, string | number | boolean | null | undefined>>;
  readonly body?: unknown;
  readonly schema?: ZodType<T>;
  readonly expectedStatuses?: readonly number[];
  readonly retry?: RetryMode;
  readonly requireSignature?: boolean;
  readonly idempotencyKey?: string;
  readonly signal?: AbortSignal;
}

export interface KeygenHttpClientDependencies {
  readonly fetch: typeof globalThis.fetch;
  readonly now: () => Date;
  readonly monotonicNow: () => number;
  readonly random: () => number;
  readonly wait: (milliseconds: number) => Promise<void>;
  readonly outboundGuard: KeygenOutboundGuard;
}

const DEFAULT_DEPENDENCIES: Omit<KeygenHttpClientDependencies, "outboundGuard"> = {
  fetch: globalThis.fetch,
  now: () => new Date(),
  monotonicNow: () => performance.now(),
  random: Math.random,
  wait: (milliseconds) => new Promise((resolve) => setTimeout(resolve, milliseconds)),
};

const RETRYABLE_STATUSES = new Set([408, 429, 500, 502, 503, 504]);
const MAX_ATTEMPTS = 3;

interface RequestDeadline {
  readonly signal: AbortSignal;
  readonly deadlineAt: number;
  readonly abortKind: () => "cancelled" | "timeout";
}

export class KeygenHttpClient {
  readonly #config: KeygenConfig;
  readonly #dependencies: KeygenHttpClientDependencies;

  constructor(
    config: KeygenConfig,
    dependencies: Pick<KeygenHttpClientDependencies, "outboundGuard"> &
      Partial<Omit<KeygenHttpClientDependencies, "outboundGuard">>,
  ) {
    this.#config = config;
    this.#dependencies = { ...DEFAULT_DEPENDENCIES, ...dependencies };
  }

  async request(request: KeygenHttpRequest & Readonly<{ schema?: undefined }>): Promise<void>;
  async request<T>(request: KeygenHttpRequest<T> & Readonly<{ schema: ZodType<T> }>): Promise<T>;
  async request<T>(request: KeygenHttpRequest<T>): Promise<T | undefined> {
    assertIdempotencyContract(request);
    if (request.signal?.aborted) throw requestAbortError("cancelled");
    const retryMode = request.retry ?? (request.method === "GET" ? "safe" : "never");
    const controller = new AbortController();
    let abortKind: "cancelled" | "timeout" = "timeout";
    let aborted = false;
    const abort = (kind: "cancelled" | "timeout") => {
      if (aborted) return;
      aborted = true;
      abortKind = kind;
      controller.abort();
    };
    const forwardAbort = () => abort("cancelled");
    request.signal?.addEventListener("abort", forwardAbort, { once: true });
    const deadlineAt = this.#dependencies.monotonicNow() + this.#config.timeoutMs;
    const timeout = setTimeout(() => abort("timeout"), this.#config.timeoutMs);
    const deadline: RequestDeadline = {
      signal: controller.signal,
      deadlineAt,
      abortKind: () => abortKind,
    };
    try {
      return await this.#requestAttempt(request, retryMode, 1, deadline);
    } finally {
      clearTimeout(timeout);
      request.signal?.removeEventListener("abort", forwardAbort);
    }
  }

  async #requestAttempt<T>(
    request: KeygenHttpRequest<T>,
    retryMode: RetryMode,
    attempt: number,
    deadline: RequestDeadline,
  ): Promise<T | undefined> {
    try {
      return await this.#requestOnce(request, deadline);
    } catch (error) {
      if (deadline.signal.aborted) {
        throw requestAbortError(deadline.abortKind());
      }
      if (
        retryMode !== "safe" ||
        attempt >= MAX_ATTEMPTS ||
        !(error instanceof KeygenRequestError) ||
        !error.retryable
      ) {
        throw error;
      }

      const baseDelay =
        error.retryAfterSeconds === null
          ? 150 * 2 ** (attempt - 1)
          : error.retryAfterSeconds * 1_000;
      const jitter = Math.floor(this.#dependencies.random() * Math.min(250, baseDelay));
      const delay = baseDelay + jitter;
      const remaining = deadline.deadlineAt - this.#dependencies.monotonicNow();
      if (delay >= remaining) throw error;
      await waitForDeadline(this.#dependencies.wait(delay), deadline.signal, deadline.abortKind);
      return this.#requestAttempt(request, retryMode, attempt + 1, deadline);
    }
  }

  async #requestOnce<T>(
    request: KeygenHttpRequest<T>,
    deadline: RequestDeadline,
  ): Promise<T | undefined> {
    const url = this.#buildUrl(request.path, request.query);
    try {
      await waitForDeadline(
        this.#dependencies.outboundGuard.assertAllowed(url, deadline.signal),
        deadline.signal,
        deadline.abortKind,
      );
    } catch (error) {
      if (error instanceof KeygenOutboundPolicyError) {
        throw new KeygenRequestError({
          kind: "invalid_configuration",
          status: null,
          vendorCodes: [error.code],
          requestId: null,
          retryable: false,
          retryAfterSeconds: null,
        });
      }
      throw error;
    }
    let response: Response;
    try {
      response = await waitForDeadline(
        this.#dependencies.fetch(url, {
          method: request.method,
          redirect: "manual",
          credentials: "omit",
          cache: "no-store",
          signal: deadline.signal,
          headers: {
            Accept: KEYGEN_MEDIA_TYPE,
            Authorization: `Bearer ${this.#config.environmentToken}`,
            "Keygen-Version": KEYGEN_API_VERSION,
            "Keygen-Environment": this.#config.environmentCode,
            "Keygen-Accept-Signature": `algorithm="${this.#config.signatureAlgorithm}"`,
            ...(request.idempotencyKey === undefined
              ? {}
              : { "Idempotency-Key": request.idempotencyKey }),
            ...(request.body === undefined ? {} : { "Content-Type": KEYGEN_MEDIA_TYPE }),
          },
          ...(request.body === undefined ? {} : { body: JSON.stringify(request.body) }),
        }),
        deadline.signal,
        deadline.abortKind,
      );
    } catch {
      if (deadline.signal.aborted) throw requestAbortError(deadline.abortKind());
      throw unavailableError();
    }

    if (response.redirected || (response.status >= 300 && response.status < 400)) {
      throw invalidResponseError(response);
    }

    const contentLength = Number(response.headers.get("content-length") ?? "0");
    if (Number.isFinite(contentLength) && contentLength > this.#config.maxResponseBytes) {
      throw invalidResponseError(response);
    }

    let rawBody: string;
    try {
      rawBody = await readBoundedUtf8Body(
        response.body,
        this.#config.maxResponseBytes,
        deadline.signal,
      );
    } catch {
      if (deadline.signal.aborted) throw requestAbortError(deadline.abortKind());
      throw invalidResponseError(response);
    }

    const expectedStatuses = request.expectedStatuses ?? [];
    const successful =
      expectedStatuses.length === 0
        ? response.status >= 200 && response.status < 300
        : expectedStatuses.includes(response.status);
    const signaturePresent = response.headers.has("keygen-signature");
    const signatureRequired = (request.requireSignature ?? true) && successful;
    if (signatureRequired || signaturePresent) {
      try {
        verifyKeygenMessageSignature({
          method: request.method,
          requestTarget: `${url.pathname}${url.search}`,
          host: url.host,
          rawBody: Buffer.from(rawBody, "utf8"),
          dateHeader: response.headers.get("date"),
          digestHeader: response.headers.get("digest"),
          signatureHeader: response.headers.get("keygen-signature"),
          expectedKeyId: this.#config.accountId,
          expectedAlgorithm: this.#config.signatureAlgorithm,
          publicKey: this.#config.signaturePublicKey,
          now: this.#dependencies.now(),
        });
      } catch {
        throw new KeygenRequestError({
          kind: "signature_invalid",
          status: response.status,
          vendorCodes: [],
          requestId: responseRequestId(response),
          retryable: false,
          retryAfterSeconds: null,
        });
      }
    }

    if (!successful) {
      throw this.#createResponseError(response, rawBody);
    }

    if (request.schema === undefined) {
      return undefined;
    }
    if (!isJsonApiContentType(response.headers.get("content-type"))) {
      throw invalidResponseError(response);
    }

    let parsedJson: unknown;
    try {
      parsedJson = JSON.parse(rawBody);
    } catch {
      throw invalidResponseError(response);
    }

    const parsed = request.schema.safeParse(parsedJson);
    if (!parsed.success) {
      throw invalidResponseError(response);
    }
    return parsed.data;
  }

  #createResponseError(response: Response, rawBody: string): KeygenRequestError {
    let vendorCodes: readonly string[] = [];
    try {
      const parsed = keygenErrorDocumentSchema.safeParse(JSON.parse(rawBody));
      if (parsed.success) {
        vendorCodes = parsed.data.errors.flatMap((error) =>
          error.code === undefined ? [] : [error.code],
        );
      }
    } catch {
      vendorCodes = [];
    }

    const mapped = mapKeygenFailure(response.status, vendorCodes);
    return new KeygenRequestError({
      ...mapped,
      status: response.status,
      vendorCodes,
      requestId: responseRequestId(response),
      retryable: mapped.retryable || RETRYABLE_STATUSES.has(response.status),
      retryAfterSeconds: parseRetryAfter(
        response.headers.get("retry-after"),
        this.#dependencies.now(),
      ),
    });
  }

  #buildUrl(
    path: string,
    query: Readonly<Record<string, string | number | boolean | null | undefined>> | undefined,
  ): URL {
    if (!/^\/[A-Za-z0-9/_-]*$/u.test(path) || path.includes("..") || path.startsWith("//")) {
      throw new TypeError("Invalid Keygen API path");
    }

    const url = new URL(
      `${KEYGEN_API_ORIGIN}/v1/accounts/${encodeURIComponent(this.#config.accountId)}${path}`,
    );
    for (const [name, value] of Object.entries(query ?? {}).toSorted(([left], [right]) =>
      left.localeCompare(right),
    )) {
      if (value !== null && value !== undefined) {
        url.searchParams.set(name, String(value));
      }
    }
    if (url.origin !== KEYGEN_API_ORIGIN) {
      throw new TypeError("Invalid Keygen API origin");
    }
    return url;
  }
}

function assertIdempotencyContract(request: KeygenHttpRequest<unknown>): void {
  if (request.method === "GET") {
    if (request.idempotencyKey !== undefined) {
      throw new TypeError("GET requests cannot carry an idempotency key");
    }
    return;
  }
  if (
    request.idempotencyKey === undefined ||
    !/^[A-Za-z0-9._:-]{16,255}$/u.test(request.idempotencyKey)
  ) {
    throw new TypeError("Keygen mutations require a valid idempotency key");
  }
}

function responseRequestId(response: Response): string | null {
  const value = response.headers.get("keygen-request-id") ?? response.headers.get("x-request-id");
  return value !== null && /^[A-Za-z0-9][A-Za-z0-9._:-]{0,199}$/u.test(value) ? value : null;
}

function invalidResponseError(response: Response): KeygenRequestError {
  return new KeygenRequestError({
    kind: "invalid_response",
    status: response.status,
    vendorCodes: [],
    requestId: responseRequestId(response),
    retryable: false,
    retryAfterSeconds: null,
  });
}

function unavailableError(): KeygenRequestError {
  return new KeygenRequestError({
    kind: "unavailable",
    status: null,
    vendorCodes: [],
    requestId: null,
    retryable: true,
    retryAfterSeconds: null,
  });
}

function requestAbortError(kind: "cancelled" | "timeout"): KeygenRequestError {
  return new KeygenRequestError({
    kind,
    status: null,
    vendorCodes: [],
    requestId: null,
    retryable: false,
    retryAfterSeconds: null,
  });
}

async function waitForDeadline<T>(
  operation: Promise<T>,
  signal: AbortSignal,
  abortKind: () => "cancelled" | "timeout",
): Promise<T> {
  if (signal.aborted) throw requestAbortError(abortKind());
  return new Promise<T>((resolve, reject) => {
    const onAbort = () => reject(requestAbortError(abortKind()));
    signal.addEventListener("abort", onAbort, { once: true });
    operation.then(
      (value) => {
        signal.removeEventListener("abort", onAbort);
        resolve(value);
      },
      (error: unknown) => {
        signal.removeEventListener("abort", onAbort);
        reject(error);
      },
    );
  });
}

function isJsonApiContentType(value: string | null): boolean {
  if (value === null) return false;
  const mediaType = value.split(";", 1)[0]?.trim().toLowerCase();
  return mediaType === KEYGEN_MEDIA_TYPE || mediaType === "application/json";
}

function parseRetryAfter(value: string | null, now: Date): number | null {
  if (value === null) return null;
  if (/^[0-9]+$/u.test(value)) {
    const seconds = Number(value);
    return Number.isSafeInteger(seconds) ? seconds : Number.MAX_SAFE_INTEGER;
  }
  const at = Date.parse(value);
  if (!Number.isFinite(at)) return null;
  const seconds = Math.ceil((at - now.getTime()) / 1_000);
  return Number.isSafeInteger(seconds) ? Math.max(0, seconds) : Number.MAX_SAFE_INTEGER;
}

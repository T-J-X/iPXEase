export type RetryOperationKind = "idempotent-write" | "read";

export interface RetryPolicy {
  readonly baseDelayMs: number;
  readonly maxAttempts: number;
  readonly maxDelayMs: number;
  readonly timeoutMs: number;
}

export interface RetryOptions {
  readonly kind: RetryOperationKind;
  readonly policy: RetryPolicy;
  readonly idempotencyKey?: string;
  readonly random?: () => number;
  readonly shouldRetry: (error: unknown) => boolean;
  readonly signal?: AbortSignal;
  readonly sleep?: (delayMs: number, signal?: AbortSignal) => Promise<void>;
}

const IDEMPOTENCY_KEY = /^[A-Za-z0-9_-]{16,128}$/;

function validatePolicy(policy: RetryPolicy): void {
  if (
    !Number.isSafeInteger(policy.maxAttempts) ||
    policy.maxAttempts < 1 ||
    policy.maxAttempts > 5 ||
    !Number.isFinite(policy.baseDelayMs) ||
    policy.baseDelayMs < 0 ||
    !Number.isFinite(policy.maxDelayMs) ||
    policy.maxDelayMs < policy.baseDelayMs ||
    policy.maxDelayMs > 30_000 ||
    !Number.isFinite(policy.timeoutMs) ||
    policy.timeoutMs < 1 ||
    policy.timeoutMs > 30_000
  ) {
    throw new Error("Invalid retry policy");
  }
}

function defaultSleep(delayMs: number, signal?: AbortSignal): Promise<void> {
  return new Promise((resolve, reject) => {
    let timer: ReturnType<typeof setTimeout> | undefined;
    const cleanup = () => signal?.removeEventListener("abort", onAbort);
    const onAbort = () => {
      if (timer) clearTimeout(timer);
      cleanup();
      reject(signal?.reason);
    };

    if (signal?.aborted) {
      reject(signal.reason);
      return;
    }

    timer = setTimeout(() => {
      cleanup();
      resolve();
    }, delayMs);
    signal?.addEventListener("abort", onAbort, { once: true });
  });
}

async function runWithTimeout<T>(
  operation: (signal: AbortSignal) => Promise<T>,
  timeoutMs: number,
  outerSignal?: AbortSignal,
): Promise<T> {
  const controller = new AbortController();
  const abort = () => controller.abort(outerSignal?.reason);
  outerSignal?.addEventListener("abort", abort, { once: true });
  if (outerSignal?.aborted) abort();
  const timer = setTimeout(() => controller.abort("operation-timeout"), timeoutMs);

  try {
    return await Promise.race([
      operation(controller.signal),
      new Promise<never>((_, reject) => {
        controller.signal.addEventListener("abort", () => reject(new Error("Operation aborted")), {
          once: true,
        });
      }),
    ]);
  } finally {
    clearTimeout(timer);
    outerSignal?.removeEventListener("abort", abort);
  }
}

export async function executeWithRetry<T>(
  operation: (input: { readonly attempt: number; readonly signal: AbortSignal }) => Promise<T>,
  options: RetryOptions,
): Promise<T> {
  validatePolicy(options.policy);
  if (options.kind === "idempotent-write" && !IDEMPOTENCY_KEY.test(options.idempotencyKey ?? "")) {
    throw new Error("Idempotent writes require an opaque idempotency key");
  }

  const random = options.random ?? Math.random;
  const sleep = options.sleep ?? defaultSleep;
  let lastError: unknown;

  for (let attempt = 1; attempt <= options.policy.maxAttempts; attempt += 1) {
    if (options.signal?.aborted) throw new Error("Operation aborted");

    try {
      // oxlint-disable-next-line no-await-in-loop -- Retry attempts must run sequentially.
      return await runWithTimeout(
        (signal) => operation({ attempt, signal }),
        options.policy.timeoutMs,
        options.signal,
      );
    } catch (error) {
      lastError = error;
      if (attempt === options.policy.maxAttempts || !options.shouldRetry(error)) throw error;

      const ceiling = Math.min(
        options.policy.maxDelayMs,
        options.policy.baseDelayMs * 2 ** (attempt - 1),
      );
      const sample = random();
      const boundedSample = Number.isFinite(sample) ? Math.max(0, Math.min(1, sample)) : 0;
      // oxlint-disable-next-line no-await-in-loop -- Backoff must complete before the next attempt.
      await sleep(Math.floor(boundedSample * ceiling), options.signal);
    }
  }

  throw lastError;
}

export type CircuitState = "closed" | "half-open" | "open";

export class CircuitOpenError extends Error {
  constructor() {
    super("Dependency temporarily unavailable");
    this.name = "CircuitOpenError";
  }
}

export interface CircuitBreakerOptions {
  readonly failureThreshold: number;
  readonly openForMs: number;
  readonly now?: () => number;
  readonly onStateChange?: (state: CircuitState) => void;
}

/**
 * Caller-owned, process-local protection only. It is never a correctness or
 * entitlement authority and intentionally has no module-level shared state.
 */
export class CircuitBreaker {
  readonly #options: CircuitBreakerOptions;
  #failures = 0;
  #openedAt = 0;
  #halfOpenInFlight = false;
  #state: CircuitState = "closed";

  constructor(options: CircuitBreakerOptions) {
    if (
      !Number.isSafeInteger(options.failureThreshold) ||
      options.failureThreshold < 1 ||
      options.failureThreshold > 20 ||
      !Number.isFinite(options.openForMs) ||
      options.openForMs < 100 ||
      options.openForMs > 300_000
    ) {
      throw new Error("Invalid circuit breaker options");
    }
    this.#options = options;
  }

  get state(): CircuitState {
    return this.#state;
  }

  #transition(state: CircuitState): void {
    if (this.#state === state) return;
    this.#state = state;
    try {
      this.#options.onStateChange?.(state);
    } catch {
      // An observability callback cannot replace the dependency outcome.
    }
  }

  async execute<T>(operation: () => Promise<T>): Promise<T> {
    const now = (this.#options.now ?? Date.now)();
    if (this.#state === "open") {
      if (now - this.#openedAt < this.#options.openForMs || this.#halfOpenInFlight) {
        throw new CircuitOpenError();
      }
      this.#halfOpenInFlight = true;
      this.#transition("half-open");
    } else if (this.#state === "half-open" && this.#halfOpenInFlight) {
      throw new CircuitOpenError();
    }

    try {
      const result = await operation();
      this.#failures = 0;
      this.#halfOpenInFlight = false;
      this.#transition("closed");
      return result;
    } catch (error) {
      this.#halfOpenInFlight = false;
      this.#failures += 1;
      if (this.#state === "half-open" || this.#failures >= this.#options.failureThreshold) {
        this.#openedAt = (this.#options.now ?? Date.now)();
        this.#transition("open");
      }
      throw error;
    }
  }
}

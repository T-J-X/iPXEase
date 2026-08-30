import { afterEach, describe, expect, it, vi } from "vitest";

// cspell:words noarchive unstub

import { createSafeProblem } from "@/lib/security/safe-problem";

import {
  hasRequiredSecretResponseHeaders,
  parseLicenceRevealResponse,
  readBoundedUtf8ResponseBody,
  requestReveal,
} from "../licence-secret-transport";

const now = new Date("2030-01-15T10:30:00.000Z");

afterEach(() => {
  vi.useRealTimers();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

describe("licence reveal transport validation", () => {
  it("accepts only a bounded 60-second revealed response", () => {
    vi.useFakeTimers();
    vi.setSystemTime(now);

    expect(
      parseLicenceRevealResponse({
        state: "revealed",
        requestId: "synthetic-reveal-reference",
        licenceId: "opaque-licence-reference",
        key: "bounded-printable-test-value",
        revealedAt: now.toISOString(),
        displayUntil: new Date(now.getTime() + 60_000).toISOString(),
      }),
    ).toEqual({
      status: "revealed",
      value: "bounded-printable-test-value",
      displayUntil: new Date(now.getTime() + 60_000).toISOString(),
    });

    expect(
      parseLicenceRevealResponse({
        state: "revealed",
        requestId: "synthetic-reveal-reference",
        licenceId: "opaque-licence-reference",
        key: "bounded-printable-test-value",
        revealedAt: now.toISOString(),
        displayUntil: new Date(now.getTime() + 60_001).toISOString(),
      }),
    ).toEqual({ status: "error" });
  });

  it("requires a matching safe problem for a typed failure", () => {
    const problem = createSafeProblem("mfa_required", "synthetic-reveal-reference");

    expect(
      parseLicenceRevealResponse({
        state: "mfa_required",
        requestId: "synthetic-reveal-reference",
        problem,
      }),
    ).toEqual({
      failureState: "mfa_required",
      requestId: "synthetic-reveal-reference",
      responseStatus: 401,
      status: "failure",
    });

    expect(
      parseLicenceRevealResponse({
        state: "mfa_required",
        requestId: "synthetic-reveal-reference",
        problem: { ...problem, requestId: "different-reference" },
      }),
    ).toEqual({ status: "error" });
  });

  it("requires the complete private no-store response policy", () => {
    const headers = new Headers({
      "Cache-Control": "private, no-store, max-age=0, must-revalidate",
      "CDN-Cache-Control": "no-store",
      Expires: "0",
      Pragma: "no-cache",
      Vary: "Cookie, Authorization",
      "Vercel-CDN-Cache-Control": "no-store",
      "X-Robots-Tag": "noindex, nofollow, noarchive, nosnippet",
    });

    expect(hasRequiredSecretResponseHeaders(headers)).toBe(true);
    headers.delete("Vercel-CDN-Cache-Control");
    expect(hasRequiredSecretResponseHeaders(headers)).toBe(false);
  });

  it("cancels an oversized streamed response before decoding it", async () => {
    const response = new Response(new Uint8Array(4_097));

    await expect(readBoundedUtf8ResponseBody(response, 4_096)).resolves.toBeNull();
  });

  it("rejects an invalid declared response length", async () => {
    const cancel = vi.fn<(reason?: unknown) => void>();
    const response = new Response(new ReadableStream({ cancel }), {
      headers: { "Content-Length": "not-a-number" },
    });

    await expect(readBoundedUtf8ResponseBody(response, 4_096)).resolves.toBeNull();
    expect(cancel).toHaveBeenCalledOnce();
  });

  it("cancels a never-ending body when response policy validation fails", async () => {
    const cancel = vi.fn<(reason?: unknown) => void>();
    const response = new Response(new ReadableStream({ cancel }), {
      headers: { "Content-Type": "application/json" },
      status: 200,
    });
    vi.stubGlobal(
      "fetch",
      vi.fn<typeof fetch>(async () => response),
    );

    await expect(requestReveal()).resolves.toEqual({ status: "error" });
    expect(cancel).toHaveBeenCalledOnce();
  });

  it("aborts a reveal request at the absolute deadline", async () => {
    vi.useFakeTimers();
    const requestState: { signal: AbortSignal | null } = { signal: null };
    vi.stubGlobal(
      "fetch",
      vi.fn<typeof fetch>((_input, init) => {
        const signal = init?.signal;
        if (signal === undefined || signal === null) {
          throw new Error("Expected the reveal request to carry an abort signal.");
        }
        requestState.signal = signal;
        return new Promise<Response>((_resolve, reject) => {
          requestState.signal?.addEventListener(
            "abort",
            () => reject(new DOMException("Request timed out", "AbortError")),
            { once: true },
          );
        });
      }),
    );

    const result = requestReveal();
    await vi.advanceTimersByTimeAsync(15_000);

    await expect(result).resolves.toEqual({ status: "error" });
    expect(requestState.signal?.aborted).toBe(true);
  });
});

import { isRequestId, toPublicErrorReference } from "../request-id";
import { redactText } from "../redaction";

interface SentryFrameLike {
  readonly filename?: string;
  readonly function?: string;
  readonly lineno?: number;
  readonly colno?: number;
  readonly in_app?: boolean;
}

interface SentryExceptionValueLike {
  readonly type?: string;
  readonly value?: string;
  readonly stacktrace?: { readonly frames?: readonly SentryFrameLike[] };
}

interface SentryDebugImageLike {
  readonly type?: string;
  readonly code_file?: string;
  readonly debug_id?: string;
}

export interface SentryEventLike {
  readonly event_id?: string;
  readonly level?: string;
  readonly platform?: string;
  readonly timestamp?: number;
  readonly exception?: {
    readonly values?: readonly SentryExceptionValueLike[];
  };
  readonly tags?: Record<string, unknown>;
  readonly contexts?: Record<string, unknown>;
  readonly debug_meta?: {
    readonly images?: readonly SentryDebugImageLike[];
  };
  readonly release?: string;
  readonly dist?: string;
  readonly environment?: string;
}

const SAFE_TAGS = new Set([
  "ipxease.component",
  "ipxease.error_code",
  "ipxease.route_class",
  "ipxease.runtime",
]);

function finitePositiveInteger(value: unknown): number | undefined {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0
    ? value
    : undefined;
}

function sanitizeBundleFile(value: unknown): string | undefined {
  if (typeof value !== "string") return undefined;
  const clean = redactText(value.split(/[?#]/, 1)[0] ?? "");

  try {
    const url = new URL(clean);
    if (
      (url.protocol === "https:" || url.protocol === "http:") &&
      url.pathname.includes("/_next/")
    ) {
      return `${url.origin}${url.pathname}`;
    }
  } catch {
    // Non-URL bundle identifiers are handled below.
  }

  const nextMarker = clean.includes("/_next/") ? "/_next/" : "/.next/";
  const nextIndex = clean.indexOf(nextMarker);
  if (nextIndex >= 0) return `app://${clean.slice(nextIndex)}`;

  if (
    (clean.startsWith("app:///") || clean.startsWith("webpack://")) &&
    /^[A-Za-z0-9_./:@$+~-]{1,256}$/.test(clean)
  ) {
    return clean;
  }

  return undefined;
}

function sanitizeFunctionName(value: unknown): string | undefined {
  if (typeof value !== "string") return undefined;
  const clean = redactText(value);
  return /^[A-Za-z0-9_$<>./ [\]-]{1,128}$/.test(clean) ? clean : undefined;
}

function scrubFrame(frame: SentryFrameLike): SentryFrameLike {
  const filename = sanitizeBundleFile(frame.filename);
  const functionName = sanitizeFunctionName(frame.function);
  const lineno = finitePositiveInteger(frame.lineno);
  const colno = finitePositiveInteger(frame.colno);

  return {
    ...(filename ? { filename } : {}),
    ...(functionName ? { function: functionName } : {}),
    ...(lineno !== undefined ? { lineno } : {}),
    ...(colno !== undefined ? { colno } : {}),
    ...(typeof frame.in_app === "boolean" ? { in_app: frame.in_app } : {}),
  };
}

function scrubDebugMeta(
  debugMeta: SentryEventLike["debug_meta"],
): SentryEventLike["debug_meta"] {
  const images = debugMeta?.images
    ?.slice(0, 100)
    .flatMap((image): SentryDebugImageLike[] => {
      const codeFile = sanitizeBundleFile(image.code_file);
      const debugId = image.debug_id;
      if (
        image.type !== "sourcemap" ||
        !codeFile ||
        typeof debugId !== "string" ||
        !/^[a-f0-9-]{32,36}$/i.test(debugId) ||
        !/^[a-f0-9]{32}$/i.test(debugId.replaceAll("-", ""))
      ) {
        return [];
      }

      return [{ type: "sourcemap", code_file: codeFile, debug_id: debugId }];
    });

  return images?.length ? { images } : undefined;
}

function scrubException(
  value: SentryExceptionValueLike,
): SentryExceptionValueLike {
  const frames = value.stacktrace?.frames?.slice(-100).map(scrubFrame);

  return {
    type: "IPXEaseSafeError",
    value: "The control path failed safely",
    ...(frames?.length ? { stacktrace: { frames } } : {}),
  };
}

function scrubTags(
  tags: Record<string, unknown> | undefined,
): Record<string, string> | undefined {
  if (!tags) return undefined;

  const output: Record<string, string> = {};

  for (const key of SAFE_TAGS) {
    const value = tags[key];
    if (typeof value === "string" && /^[a-z0-9_-]{1,64}$/i.test(value)) {
      output[key] = value;
    }
  }

  return Object.keys(output).length > 0 ? output : undefined;
}

function scrubIPXEaseContext(
  contexts: Record<string, unknown> | undefined,
): Record<string, unknown> | undefined {
  const source = contexts?.ipxease;
  if (!source || typeof source !== "object" || Array.isArray(source))
    return undefined;

  const value = source as Record<string, unknown>;
  const requestId = isRequestId(value.request_id)
    ? value.request_id
    : undefined;
  const reference = toPublicErrorReference(value.reference);

  if (!requestId && !reference) return undefined;

  return {
    ipxease: {
      ...(reference ? { reference } : {}),
      ...(requestId ? { request_id: requestId } : {}),
    },
  };
}

/**
 * Constructs an event from an allowlist. Request data, user data, breadcrumbs,
 * arbitrary extras, fingerprints, source context, and original messages never
 * cross the Sentry boundary.
 */
export function scrubSentryEvent<T extends object>(event: T): T {
  const source = event as unknown as SentryEventLike;
  const exceptions = source.exception?.values?.slice(0, 4).map(scrubException);
  const tags = scrubTags(source.tags);
  const contexts = scrubIPXEaseContext(source.contexts);
  const debugMeta = scrubDebugMeta(source.debug_meta);
  const release =
    typeof source.release === "string" &&
    /^[a-f0-9]{7,64}$/i.test(source.release)
      ? source.release
      : undefined;
  const dist =
    typeof source.dist === "string" && /^[a-z0-9_.-]{1,64}$/i.test(source.dist)
      ? source.dist
      : undefined;
  const environment = ["development", "preview", "production", "test"].includes(
    source.environment ?? "",
  )
    ? source.environment
    : undefined;
  const level = ["debug", "info", "warning", "error", "fatal"].includes(
    source.level ?? "",
  )
    ? source.level
    : "error";

  return {
    ...(typeof source.event_id === "string" &&
    /^[a-f0-9]{32}$/i.test(source.event_id)
      ? { event_id: source.event_id }
      : {}),
    ...(typeof source.timestamp === "number"
      ? { timestamp: source.timestamp }
      : {}),
    type: undefined,
    platform: "javascript",
    level,
    ...(exceptions?.length ? { exception: { values: exceptions } } : {}),
    ...(tags ? { tags } : {}),
    ...(contexts ? { contexts } : {}),
    ...(debugMeta ? { debug_meta: debugMeta } : {}),
    ...(release ? { release } : {}),
    ...(dist ? { dist } : {}),
    ...(environment ? { environment } : {}),
  } as unknown as T;
}

import type { BrowserOptions, EdgeOptions, NodeOptions } from "@sentry/nextjs";

import { scrubSentryEvent } from "./scrub-event";

export interface SentryActivation {
  /** Must represent an explicit owner privacy and data-residency approval. */
  readonly approved: boolean;
  readonly dsn?: string;
  readonly environment?: "development" | "preview" | "production" | "test";
}

const DATA_COLLECTION_OFF = {
  userInfo: false,
  cookies: false,
  httpHeaders: { request: false, response: false },
  httpBodies: [],
  urlQueryParams: false,
  graphQL: { document: false, variables: false },
  genAI: { inputs: false, outputs: false },
  databaseQueryData: false,
  stackFrameVariables: false,
  frameContextLines: 0,
} satisfies NonNullable<BrowserOptions["dataCollection"]>;

function validDsn(value: string | undefined): string | undefined {
  if (!value) return undefined;

  try {
    const url = new URL(value);
    return url.protocol === "https:" && url.username.length > 0
      ? value
      : undefined;
  } catch {
    return undefined;
  }
}

function commonOptions(activation: SentryActivation) {
  const dsn = validDsn(activation.dsn);

  return {
    ...(dsn ? { dsn } : {}),
    enabled: activation.approved && dsn !== undefined,
    ...(activation.environment ? { environment: activation.environment } : {}),
    debug: false,
    maxBreadcrumbs: 0,
    attachStacktrace: false,
    autoSessionTracking: false,
    enableLogs: false,
    enableMetrics: false,
    enhanceFetchErrorMessages: false as const,
    maxValueLength: 256,
    normalizeDepth: 2,
    normalizeMaxBreadth: 20,
    dataCollection: DATA_COLLECTION_OFF,
    beforeBreadcrumb: () => null,
    beforeSend: (
      event: Parameters<NonNullable<BrowserOptions["beforeSend"]>>[0],
    ) => scrubSentryEvent(event),
    beforeSendTransaction: () => null,
  };
}

export function createBrowserSentryOptions(
  activation: SentryActivation,
): BrowserOptions {
  return commonOptions(activation) satisfies BrowserOptions;
}

export function createServerSentryOptions(
  activation: SentryActivation,
): NodeOptions {
  return {
    ...commonOptions(activation),
    includeLocalVariables: false,
  } satisfies NodeOptions;
}

export function createEdgeSentryOptions(
  activation: SentryActivation,
): EdgeOptions {
  return commonOptions(activation) satisfies EdgeOptions;
}

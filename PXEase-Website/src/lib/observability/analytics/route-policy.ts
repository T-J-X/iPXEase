export const PUBLIC_TELEMETRY_ROUTES = [
  "/",
  "/business",
  "/download",
  "/legal/eula",
  "/legal/privacy",
  "/legal/refunds",
  "/legal/terms",
  "/pricing",
  "/product",
  "/release-notes",
  "/security",
  "/support",
  "/support/licensing",
  "/workflow",
] as const;

export type PublicTelemetryRoute =
  (typeof PUBLIC_TELEMETRY_ROUTES)[number] | "/release-notes/[slug]";

export interface PublicTelemetryRouteDecision {
  readonly allowed: boolean;
  readonly route?: PublicTelemetryRoute;
}

function normalizePathname(value: string): string | undefined {
  if (
    !value.startsWith("/") ||
    value.includes("\\") ||
    value.includes("%") ||
    value.includes("//")
  ) {
    return undefined;
  }

  if (value === "/") return value;
  return value.endsWith("/") ? value.slice(0, -1) : value;
}

export function classifyPublicTelemetryPath(pathname: string): PublicTelemetryRouteDecision {
  const normalized = normalizePathname(pathname);
  if (!normalized) return { allowed: false };

  const publicRoute = PUBLIC_TELEMETRY_ROUTES.find((candidate) => candidate === normalized);
  if (publicRoute) {
    return { allowed: true, route: publicRoute };
  }

  if (/^\/release-notes\/[a-z0-9][a-z0-9.-]{0,63}$/i.test(normalized)) {
    return { allowed: true, route: "/release-notes/[slug]" };
  }

  return { allowed: false };
}

export interface VercelTelemetryEventLike {
  readonly url: string;
  readonly route?: string | undefined;
}

export function filterPublicTelemetryEvent<T extends VercelTelemetryEventLike>(
  event: T,
  expectedOrigin: string,
): T | null {
  try {
    const url = new URL(event.url, expectedOrigin);
    if (url.origin !== expectedOrigin) return null;

    const decision = classifyPublicTelemetryPath(url.pathname);
    if (!decision.allowed || !decision.route) return null;

    return {
      ...event,
      url: `${expectedOrigin}${decision.route}`,
      ...(event.route !== undefined ? { route: decision.route } : {}),
    };
  } catch {
    return null;
  }
}

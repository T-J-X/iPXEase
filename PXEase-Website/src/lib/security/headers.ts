import type { BuiltContentSecurityPolicy, CspRouteClass, SecurityEnvironment } from "./csp";

/** Security, privacy, cross-origin and reporting header policy. */

export const HEADER_ROUTE_CLASSES = Object.freeze([
  "marketing",
  "authentication",
  "account",
  "secret",
  "download",
  "checkout",
] as const);
export type HeaderRouteClass = (typeof HEADER_ROUTE_CLASSES)[number];

export interface StrictTransportSecurityOptions {
  readonly confirmedHttpsOnly: boolean;
  readonly includeSubDomains?: boolean;
  readonly confirmedSubdomainsHttpsOnly?: boolean;
  readonly preload?: boolean;
}

export interface SecurityHeadersOptions {
  readonly environment: SecurityEnvironment;
  readonly routeClass: HeaderRouteClass;
  readonly csp: BuiltContentSecurityPolicy;
  readonly hsts?: StrictTransportSecurityOptions;
}

function buildHsts(options: StrictTransportSecurityOptions): string {
  if (!options.confirmedHttpsOnly) throw new Error("HSTS requires confirmed HTTPS-only delivery");
  if (options.includeSubDomains && !options.confirmedSubdomainsHttpsOnly) {
    throw new Error("HSTS includeSubDomains requires a confirmed HTTPS-only subdomain audit");
  }
  if (options.preload)
    throw new Error("HSTS preload requires a separately approved ADR and domain audit");
  const maxAge = 31_536_000;
  return [`max-age=${maxAge}`, ...(options.includeSubDomains ? ["includeSubDomains"] : [])].join(
    "; ",
  );
}

function expectedCspRouteClass(routeClass: HeaderRouteClass): CspRouteClass {
  if (routeClass === "marketing") return "static_marketing";
  if (routeClass === "authentication") return "dynamic_auth";
  if (routeClass === "checkout") return "checkout";
  return "dynamic_account";
}

export function buildSecurityHeaders(
  options: SecurityHeadersOptions,
): Readonly<Record<string, string>> {
  if (!HEADER_ROUTE_CLASSES.includes(options.routeClass)) {
    throw new Error("Security-header route class is invalid");
  }
  if (options.csp.environment !== options.environment) {
    throw new Error("CSP and security-header environments must match");
  }
  if (options.csp.routeClass !== expectedCspRouteClass(options.routeClass)) {
    throw new Error("CSP and security-header route classes must match");
  }
  const sensitive = options.routeClass !== "marketing";
  const permissions = [
    "accelerometer=()",
    "attribution-reporting=()",
    "autoplay=()",
    "browsing-topics=()",
    "camera=()",
    "display-capture=()",
    "geolocation=()",
    "gyroscope=()",
    "magnetometer=()",
    "microphone=()",
    ...(options.routeClass === "checkout" ? [] : ["payment=()"]),
    "publickey-credentials-create=(self)",
    "publickey-credentials-get=(self)",
    "usb=()",
  ];
  const output: Record<string, string> = {
    [options.csp.headerName]: options.csp.value,
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": sensitive ? "no-referrer" : "strict-origin-when-cross-origin",
    "Permissions-Policy": permissions.join(", "),
    "Cross-Origin-Opener-Policy": "same-origin",
    "Cross-Origin-Resource-Policy": "same-origin",
    "X-Frame-Options": "DENY",
    "X-Permitted-Cross-Domain-Policies": "none",
  };

  if (options.environment !== "production" && options.hsts !== undefined) {
    throw new Error("HSTS options are accepted only for production headers");
  }
  if (options.environment === "production" && options.hsts !== undefined) {
    output["Strict-Transport-Security"] = buildHsts(options.hsts);
  }
  if (options.csp.reportingEndpoint !== undefined) {
    if (options.csp.reportingGroup !== "csp-endpoint") {
      throw new Error("CSP reporting endpoint requires the canonical reporting group");
    }
    output["Reporting-Endpoints"] =
      `${options.csp.reportingGroup}="${options.csp.reportingEndpoint}"`;
  } else if (options.csp.reportingGroup !== undefined) {
    throw new Error("CSP reporting group requires an endpoint");
  }

  return Object.freeze(output);
}

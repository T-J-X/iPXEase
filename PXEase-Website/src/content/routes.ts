import { z } from "zod";

import {
  DOCUMENTED_ACCOUNT_ROUTE_IDS,
  DOCUMENTED_AUTH_ROUTE_IDS,
  DOCUMENTED_PUBLIC_ROUTE_IDS,
  ROUTE_IDS,
  routeIdSchema,
  type RouteId,
} from "./route-ids";
import { nonEmptyStringSchema, publicPathSchema } from "./schema";

export {
  DOCUMENTED_ACCOUNT_ROUTE_IDS,
  DOCUMENTED_AUTH_ROUTE_IDS,
  DOCUMENTED_PUBLIC_ROUTE_IDS,
  ROUTE_IDS,
  routeIdSchema,
  type RouteId,
};

export const routeFamilySchema = z.enum(["public", "auth", "account", "system"]);
export const routeAuthenticationSchema = z.enum([
  "public",
  "optional-session",
  "auth-flow",
  "required",
]);
export const routeIndexPolicySchema = z.enum(["index", "noindex", "approved-content-only"]);
export const sitemapPolicySchema = z.enum(["static", "approved-records", "excluded"]);

export const routeRecordSchema = z.strictObject({
  id: routeIdSchema,
  path: publicPathSchema,
  family: routeFamilySchema,
  label: nonEmptyStringSchema,
  purpose: nonEmptyStringSchema,
  primaryAction: nonEmptyStringSchema.nullable(),
  authentication: routeAuthenticationSchema,
  indexPolicy: routeIndexPolicySchema,
  sitemapPolicy: sitemapPolicySchema,
});

export type RouteRecord = z.infer<typeof routeRecordSchema>;

export const routeRecords = z.array(routeRecordSchema).parse([
  {
    id: "home",
    path: "/",
    family: "public",
    label: "Home",
    purpose: "Explain IPXEase and its evidence-first point of view.",
    primaryAction: "Use the current release-state action.",
    authentication: "optional-session",
    indexPolicy: "index",
    sitemapPolicy: "static",
  },
  {
    id: "product",
    path: "/product",
    family: "public",
    label: "Product",
    purpose: "Explain capabilities, control boundaries, evidence, and limitations.",
    primaryAction: "View the workflow or use the current release-state action.",
    authentication: "optional-session",
    indexPolicy: "index",
    sitemapPolicy: "static",
  },
  {
    id: "workflow",
    path: "/workflow",
    family: "public",
    label: "Workflow",
    purpose: "Explain Discover, Prepare, Publish, Observe, and Diagnose or Recover.",
    primaryAction: "Use the current release-state action.",
    authentication: "optional-session",
    indexPolicy: "index",
    sitemapPolicy: "static",
  },
  {
    id: "pricing",
    path: "/pricing",
    family: "public",
    label: "Pricing",
    purpose: "Compare the owner-approved launch offers and their exact rights.",
    primaryAction: "Choose a launch plan when commerce is enabled.",
    authentication: "optional-session",
    indexPolicy: "index",
    sitemapPolicy: "static",
  },
  {
    id: "business",
    path: "/business",
    family: "public",
    label: "Business",
    purpose: "Explain the planned team, procurement, activation, and offline boundaries.",
    primaryAction: "Contact sales or use the current release-state action.",
    authentication: "optional-session",
    indexPolicy: "index",
    sitemapPolicy: "static",
  },
  {
    id: "download",
    path: "/download",
    family: "public",
    label: "Download",
    purpose: "Show the verified release state and approved artifact evidence.",
    primaryAction: "Download only when an approved release is available.",
    authentication: "optional-session",
    indexPolicy: "index",
    sitemapPolicy: "static",
  },
  {
    id: "release-notes",
    path: "/release-notes",
    family: "public",
    label: "Release Notes",
    purpose: "List approved release notes and current known limitations.",
    primaryAction: "View an approved release.",
    authentication: "optional-session",
    indexPolicy: "index",
    sitemapPolicy: "static",
  },
  {
    id: "release-note",
    path: "/release-notes/[version]",
    family: "public",
    label: "Release Note",
    purpose: "Describe one approved version, its evidence, and its limitations.",
    primaryAction: "Use the release-aware download or support action.",
    authentication: "optional-session",
    indexPolicy: "approved-content-only",
    sitemapPolicy: "approved-records",
  },
  {
    id: "security",
    path: "/security",
    family: "public",
    label: "Security",
    purpose: "Explain current trust boundaries, evidence, privacy, and reporting routes.",
    primaryAction: "Use the approved security contact route.",
    authentication: "optional-session",
    indexPolicy: "index",
    sitemapPolicy: "static",
  },
  {
    id: "support",
    path: "/support",
    family: "public",
    label: "Support",
    purpose: "Route people to licensing, account, release, billing, and contact help.",
    primaryAction: "Choose the relevant support route.",
    authentication: "optional-session",
    indexPolicy: "index",
    sitemapPolicy: "static",
  },
  {
    id: "support-licensing",
    path: "/support/licensing",
    family: "public",
    label: "Licensing Help",
    purpose: "Explain activation, reveal, device, reset, and recovery boundaries.",
    primaryAction: "Open the authorised account route.",
    authentication: "optional-session",
    indexPolicy: "index",
    sitemapPolicy: "static",
  },
  {
    id: "support-contact",
    path: "/support/contact",
    family: "public",
    label: "Contact Support",
    purpose: "Collect a bounded support request without exposing account existence.",
    primaryAction: "Submit a support request when delivery is configured.",
    authentication: "optional-session",
    indexPolicy: "index",
    sitemapPolicy: "static",
  },
  {
    id: "legal-privacy",
    path: "/legal/privacy",
    family: "public",
    label: "Privacy",
    purpose: "Render the approved privacy notice and its review identity.",
    primaryAction: null,
    authentication: "public",
    indexPolicy: "approved-content-only",
    sitemapPolicy: "approved-records",
  },
  {
    id: "legal-terms",
    path: "/legal/terms",
    family: "public",
    label: "Terms",
    purpose: "Render approved website and product terms.",
    primaryAction: null,
    authentication: "public",
    indexPolicy: "approved-content-only",
    sitemapPolicy: "approved-records",
  },
  {
    id: "legal-eula",
    path: "/legal/eula",
    family: "public",
    label: "EULA",
    purpose: "Render the approved end-user licence agreement.",
    primaryAction: null,
    authentication: "public",
    indexPolicy: "approved-content-only",
    sitemapPolicy: "approved-records",
  },
  {
    id: "legal-refunds",
    path: "/legal/refunds",
    family: "public",
    label: "Refunds",
    purpose: "Render approved trial, cancellation, and refund terms.",
    primaryAction: "Open account billing when applicable.",
    authentication: "public",
    indexPolicy: "approved-content-only",
    sitemapPolicy: "approved-records",
  },
  {
    id: "legal-third-party-notices",
    path: "/legal/third-party-notices",
    family: "public",
    label: "Third-party Notices",
    purpose:
      "Render exact, version-bound website and native third-party notices only after the inventory and legal approval match a sealed release.",
    primaryAction: null,
    authentication: "public",
    indexPolicy: "approved-content-only",
    sitemapPolicy: "approved-records",
  },
  {
    id: "login",
    path: "/login",
    family: "auth",
    label: "Sign In",
    purpose: "Start a secure sign-in flow.",
    primaryAction: "Sign in.",
    authentication: "auth-flow",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "register",
    path: "/register",
    family: "auth",
    label: "Create Account",
    purpose: "Create and verify an account.",
    primaryAction: "Create account.",
    authentication: "auth-flow",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "verify-email",
    path: "/verify-email",
    family: "auth",
    label: "Verify Email",
    purpose: "Complete or recover email verification.",
    primaryAction: "Verify email.",
    authentication: "auth-flow",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "forgot-password",
    path: "/forgot-password",
    family: "auth",
    label: "Forgot Password",
    purpose: "Request an enumeration-safe password reset.",
    primaryAction: "Request reset.",
    authentication: "auth-flow",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "reset-password",
    path: "/reset-password",
    family: "auth",
    label: "Reset Password",
    purpose: "Set a new password after a valid reset challenge.",
    primaryAction: "Save new password.",
    authentication: "auth-flow",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "two-factor",
    path: "/two-factor",
    family: "auth",
    label: "Two-Factor Authentication",
    purpose: "Complete a time-based one-time password challenge.",
    primaryAction: "Verify code.",
    authentication: "auth-flow",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "recovery-code",
    path: "/recovery-code",
    family: "auth",
    label: "Recovery Code",
    purpose: "Use a recovery code when the primary second factor is unavailable.",
    primaryAction: "Use recovery code.",
    authentication: "auth-flow",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "passkey-setup",
    path: "/passkey/setup",
    family: "auth",
    label: "Set Up Passkey",
    purpose: "Register a passkey through a supported authenticator.",
    primaryAction: "Create passkey.",
    authentication: "auth-flow",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "oauth-consent",
    path: "/oauth/consent",
    family: "auth",
    label: "Authorise IPXEase",
    purpose: "Review a future native-client OAuth consent request.",
    primaryAction: "Approve or deny access.",
    authentication: "auth-flow",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "oauth-result",
    path: "/oauth/result",
    family: "auth",
    label: "Authorisation Result",
    purpose: "Show a safe OAuth consent or callback result without exposing credentials.",
    primaryAction: "Return to the requesting app or account.",
    authentication: "auth-flow",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "session-expired",
    path: "/session-expired",
    family: "auth",
    label: "Session Ended",
    purpose: "Recover from an expired secure session.",
    primaryAction: "Sign in again.",
    authentication: "auth-flow",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "access-denied",
    path: "/access-denied",
    family: "auth",
    label: "Access Denied",
    purpose: "Explain a denied action without revealing protected objects.",
    primaryAction: "Return to account.",
    authentication: "auth-flow",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "account",
    path: "/account",
    family: "account",
    label: "Account",
    purpose: "Summarise the account, plan, licence state, and current release.",
    primaryAction: "Open the relevant account record.",
    authentication: "required",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "account-licence",
    path: "/account/licence",
    family: "account",
    label: "Licence",
    purpose: "Manage an authorised masked licence projection and sensitive actions.",
    primaryAction: "Reveal or rotate after fresh authentication and MFA.",
    authentication: "required",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "account-devices",
    path: "/account/devices",
    family: "account",
    label: "Devices",
    purpose: "Review and deactivate authorised device labels.",
    primaryAction: "Deactivate after fresh authentication.",
    authentication: "required",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "account-downloads",
    path: "/account/downloads",
    family: "account",
    label: "Downloads",
    purpose: "Show releases allowed by the current entitlement projection.",
    primaryAction: "Request an authorised download.",
    authentication: "required",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "account-billing",
    path: "/account/billing",
    family: "account",
    label: "Billing",
    purpose: "Show plan, invoices, portal, and previewed billing actions.",
    primaryAction: "Open an authorised billing action after fresh authentication.",
    authentication: "required",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "account-security",
    path: "/account/security",
    family: "account",
    label: "Security",
    purpose: "Manage passkeys, passwords, TOTP, recovery codes, and sessions.",
    primaryAction: "Complete a fresh-auth security ceremony.",
    authentication: "required",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "account-profile",
    path: "/account/profile",
    family: "account",
    label: "Profile",
    purpose: "Manage name, email, and communication preferences.",
    primaryAction: "Save an authorised profile change.",
    authentication: "required",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "account-organisation",
    path: "/account/organisation",
    family: "account",
    label: "Organisation",
    purpose: "Manage the active organisation, members, roles, and invitations.",
    primaryAction: "Perform a role-authorised organisation action.",
    authentication: "required",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "account-organisation-billing",
    path: "/account/organisation/billing",
    family: "account",
    label: "Organisation Billing",
    purpose: "Manage authorised business-plan and invoice projections.",
    primaryAction: "Open a billing action with owner or billing role and fresh authentication.",
    authentication: "required",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "not-found",
    path: "/404",
    family: "system",
    label: "Not Found",
    purpose: "Return a real 404 with safe recovery routes.",
    primaryAction: "Return home or choose Product, Support, or Account.",
    authentication: "public",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
  {
    id: "global-error",
    path: "/error",
    family: "system",
    label: "Error",
    purpose: "Explain a safe failure and offer retry or support with a safe request ID.",
    primaryAction: "Retry or open support.",
    authentication: "public",
    indexPolicy: "noindex",
    sitemapPolicy: "excluded",
  },
]);

const routeById = new Map<RouteId, RouteRecord>(routeRecords.map((route) => [route.id, route]));

function routePattern(path: string): RegExp {
  const escaped = path.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return new RegExp(`^${escaped.replace(/\\\[[^\]]+\\\]/g, "[^/]+")}$`);
}

export function getRoute(routeId: RouteId): RouteRecord {
  const route = routeById.get(routeId);
  if (!route) {
    throw new Error(`Unknown content route: ${routeId}`);
  }
  return route;
}

export function getRouteByPath(path: string): RouteRecord {
  const route = routeRecords.find(
    (candidate) => candidate.path === path || routePattern(candidate.path).test(path),
  );
  if (!route) throw new Error(`Unknown content route path: ${path}`);
  return route;
}

export function resolveRoutePath(
  routeId: RouteId,
  parameters: Readonly<Record<string, string>> = {},
): string {
  const route = getRoute(routeId);
  return route.path.replace(/\[([^\]]+)\]/g, (_, key: string) => {
    const value = parameters[key];
    if (!value || !/^[a-zA-Z0-9._-]+$/.test(value)) {
      throw new Error(`Missing or unsafe route parameter ${key} for ${routeId}`);
    }
    return encodeURIComponent(value);
  });
}

export const headerNavigation = z
  .array(
    z.strictObject({
      routeId: routeIdSchema,
      label: nonEmptyStringSchema,
    }),
  )
  .parse([
    { routeId: "product", label: "Product" },
    { routeId: "workflow", label: "Workflow" },
    { routeId: "pricing", label: "Pricing" },
    { routeId: "business", label: "Business" },
  ]);

export const utilityNavigation = z
  .array(
    z.strictObject({
      routeId: routeIdSchema,
      label: nonEmptyStringSchema,
    }),
  )
  .parse([
    { routeId: "download", label: "Download" },
    { routeId: "support", label: "Support" },
    { routeId: "login", label: "Sign In" },
  ]);

export const footerNavigation = z
  .array(
    z.strictObject({
      label: nonEmptyStringSchema,
      links: z
        .array(
          z.strictObject({
            routeId: routeIdSchema,
            label: nonEmptyStringSchema,
          }),
        )
        .min(1),
    }),
  )
  .parse([
    {
      label: "Product",
      links: [
        { routeId: "product", label: "Product" },
        { routeId: "workflow", label: "Workflow" },
        { routeId: "pricing", label: "Pricing" },
        { routeId: "business", label: "Business" },
        { routeId: "download", label: "Download" },
        { routeId: "release-notes", label: "Release Notes" },
      ],
    },
    {
      label: "Help & Trust",
      links: [
        { routeId: "security", label: "Security" },
        { routeId: "support", label: "Support" },
        { routeId: "support-licensing", label: "Licensing Help" },
        { routeId: "support-contact", label: "Contact Support" },
      ],
    },
    {
      label: "Legal",
      links: [
        { routeId: "legal-privacy", label: "Privacy" },
        { routeId: "legal-terms", label: "Terms" },
        { routeId: "legal-eula", label: "EULA" },
        { routeId: "legal-refunds", label: "Refunds" },
        { routeId: "legal-third-party-notices", label: "Third-party Notices" },
      ],
    },
  ]);

export const accountNavigation = z
  .array(
    z.strictObject({
      routeId: routeIdSchema,
      label: nonEmptyStringSchema,
    }),
  )
  .parse([
    { routeId: "account", label: "Summary" },
    { routeId: "account-licence", label: "Licence" },
    { routeId: "account-devices", label: "Devices" },
    { routeId: "account-downloads", label: "Downloads" },
    { routeId: "account-billing", label: "Billing" },
    { routeId: "account-security", label: "Security" },
    { routeId: "account-profile", label: "Profile" },
    { routeId: "account-organisation", label: "Organisation" },
  ]);

const duplicateRouteIds = routeRecords
  .map((route) => route.id)
  .filter((routeId, index, ids) => ids.indexOf(routeId) !== index);

const duplicateRoutePaths = routeRecords
  .map((route) => route.path)
  .filter((routePath, index, paths) => paths.indexOf(routePath) !== index);

if (duplicateRouteIds.length > 0 || duplicateRoutePaths.length > 0) {
  throw new Error("Route records contain duplicate IDs or paths");
}

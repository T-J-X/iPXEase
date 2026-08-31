import { readAuthResultState, readAuthSuccessData } from "./auth-result-data";

export type OAuthScopeView = Readonly<{
  description: string;
  id: string;
  label: string;
  required: boolean;
  selectedByDefault: boolean;
}>;

export type OAuthConsentView =
  | Readonly<{
      state: "ready";
      accountLabel: string;
      applicationDescription: string;
      applicationName: string;
      grantDurationLabel: string;
      scopes: readonly OAuthScopeView[];
    }>
  | Readonly<{ state: "authentication-required" | "unavailable" }>;

export type OAuthResultView = "approved" | "cancelled" | "expired" | "unavailable";

function readBoundedText(value: unknown, maximumLength: number) {
  if (typeof value !== "string" || value.length === 0 || value.length > maximumLength) {
    return undefined;
  }

  for (const character of value) {
    const codePoint = character.codePointAt(0);
    if (codePoint !== undefined && (codePoint < 32 || codePoint === 127)) {
      return undefined;
    }
  }

  return value;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function readScope(value: unknown): OAuthScopeView | undefined {
  if (!isRecord(value)) {
    return undefined;
  }

  const scope = value;
  const id =
    typeof scope.id === "string" && /^[a-z][a-z0-9:._-]{0,63}$/u.test(scope.id)
      ? scope.id
      : undefined;
  const label = readBoundedText(scope.label, 100);
  const description = readBoundedText(scope.description, 240);

  if (
    !id ||
    !label ||
    !description ||
    typeof scope.required !== "boolean" ||
    typeof scope.selectedByDefault !== "boolean"
  ) {
    return undefined;
  }

  return {
    description,
    id,
    label,
    required: scope.required,
    selectedByDefault: scope.selectedByDefault,
  };
}

export function readOAuthConsentView(value: unknown): OAuthConsentView {
  const resultState = readAuthResultState(value);
  if (
    resultState === "authentication_required" ||
    resultState === "fresh_auth_required" ||
    resultState === "session_expired"
  ) {
    return { state: "authentication-required" };
  }

  const data = readAuthSuccessData(value);
  if (data?.state !== "ready" || !Array.isArray(data.scopes)) {
    return { state: "unavailable" };
  }

  if (data.scopes.length === 0 || data.scopes.length > 20) {
    return { state: "unavailable" };
  }

  const applicationName = readBoundedText(data.applicationName, 100);
  const applicationDescription = readBoundedText(data.applicationDescription, 240);
  const accountLabel = readBoundedText(data.accountLabel, 160);
  const grantDurationLabel = readBoundedText(data.grantDurationLabel, 80);
  const scopes: OAuthScopeView[] = [];

  for (const candidate of data.scopes) {
    const scope = readScope(candidate);
    if (!scope) {
      return { state: "unavailable" };
    }

    scopes.push(scope);
  }

  if (!applicationName || !applicationDescription || !accountLabel || !grantDurationLabel) {
    return { state: "unavailable" };
  }

  if (new Set(scopes.map((scope) => scope.id)).size !== scopes.length) {
    return { state: "unavailable" };
  }

  return {
    state: "ready",
    accountLabel,
    applicationDescription,
    applicationName,
    grantDurationLabel,
    scopes,
  };
}

export function readOAuthResultView(value: unknown): OAuthResultView {
  const state = readAuthSuccessData(value)?.state;

  switch (state) {
    case "approved":
    case "cancelled":
    case "expired":
      return state;
    default:
      return "unavailable";
  }
}

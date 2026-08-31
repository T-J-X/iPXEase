export type AuthSuccessData = Readonly<Record<string, unknown>>;

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isInternalNavigationPath(value: unknown): value is string {
  if (
    typeof value !== "string" ||
    value.length === 0 ||
    value.length > 2_048 ||
    !value.startsWith("/") ||
    value.startsWith("//") ||
    value.includes("\\") ||
    value.includes("#")
  ) {
    return false;
  }

  for (const character of value) {
    const codePoint = character.codePointAt(0);
    if (codePoint !== undefined && (codePoint < 32 || codePoint === 127)) {
      return false;
    }
  }

  return true;
}

export function readAuthResultState(value: unknown): string | undefined {
  return isRecord(value) && typeof value.state === "string" ? value.state : undefined;
}

export function readAuthSuccessData(value: unknown): AuthSuccessData | undefined {
  if (!isRecord(value) || value.state !== "success" || !isRecord(value.data)) {
    return undefined;
  }

  return value.data;
}

/**
 * W13 returns a W07-normalised internal path. W12 checks only the closed DTO
 * shape and basic relative-path safety, then uses the path byte-for-byte. It
 * does not decode, re-normalise, or duplicate W07's route-family allowlist.
 */
export function readAuthNavigationPath(value: unknown): string | undefined {
  if (!isRecord(value) || value.state !== "success") {
    return undefined;
  }

  const container = isRecord(value.data) ? value.data : value;
  const navigation = isRecord(container.navigation) ? container.navigation : undefined;

  if (navigation?.kind !== "internal" || !isInternalNavigationPath(navigation.path)) {
    return undefined;
  }

  return navigation.path;
}

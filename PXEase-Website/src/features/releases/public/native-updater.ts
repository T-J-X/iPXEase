import type { PublicReleaseDTO } from "./current-release";

export const NATIVE_UPDATER_CONTRACT_VERSION = 1 as const;

export type NativeUpdaterContract =
  | Readonly<{
      contractVersion: typeof NATIVE_UPDATER_CONTRACT_VERSION;
      state: "disabled";
      reason: "prelaunch" | "paused" | "recalled" | "degraded";
    }>
  | Readonly<{
      contractVersion: typeof NATIVE_UPDATER_CONTRACT_VERSION;
      state: "available";
      releaseVersion: string;
      appcastUrl: string;
      frameworkVersion: string;
      appcastSha256: string;
    }>;

function assertCredentialFreeAppcastUrl(value: string): void {
  const parsed = new URL(value);
  if (
    parsed.protocol !== "https:" ||
    parsed.username !== "" ||
    parsed.password !== "" ||
    parsed.search !== "" ||
    parsed.hash !== ""
  ) {
    throw new Error(
      "Native updater appcast must be public, credential-free HTTPS",
    );
  }
}

/**
 * This contract deliberately carries no browser session, licence token, query
 * credential or website grant. Native entitlement is a separate native API and
 * Keychain concern; Sparkle consumes a public signed appcast.
 */
export function getNativeUpdaterContract(
  release: PublicReleaseDTO,
): NativeUpdaterContract {
  if (release.state !== "available") {
    return Object.freeze({
      contractVersion: NATIVE_UPDATER_CONTRACT_VERSION,
      state: "disabled",
      reason: release.state,
    });
  }
  assertCredentialFreeAppcastUrl(release.release.evidence.sparkle.appcastUrl);
  return Object.freeze({
    contractVersion: NATIVE_UPDATER_CONTRACT_VERSION,
    state: "available",
    releaseVersion: release.release.version,
    appcastUrl: release.release.evidence.sparkle.appcastUrl,
    frameworkVersion: release.release.evidence.sparkle.frameworkVersion,
    appcastSha256: release.release.evidence.sparkle.appcastSha256,
  });
}

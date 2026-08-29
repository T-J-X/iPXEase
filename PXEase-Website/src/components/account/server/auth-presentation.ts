import "server-only";

import type {
  ProfileDto,
  SecuritySummaryDto,
  SessionSummaryDto,
} from "@/features/auth/public/models";

import type { AccountProfileViewModel, SecurityViewModel } from "../types";

/** Presentation-only mapping; W13 remains the identity and session authority. */
export function toAccountProfileViewModel(
  profile: ProfileDto,
): AccountProfileViewModel {
  return {
    availability: "ready",
    displayName: profile.displayName,
    emailVerified: profile.emailVerified,
    locale: profile.locale,
    maskedEmail: profile.maskedEmail,
    problem: null,
    productUpdatesEnabled: profile.productUpdatesEnabled,
    securityNoticesRequired: true,
  };
}

/**
 * W13 returns session records separately from the factor summary so either
 * query can degrade independently without W14 manufacturing session state.
 */
export function toSecurityViewModel(
  summary: SecuritySummaryDto,
  sessions: readonly SessionSummaryDto[],
): SecurityViewModel {
  return {
    availability: "ready",
    passkeys: summary.passkeys.map((passkey) => ({
      createdAt: passkey.createdAt,
      id: passkey.id,
      label: passkey.name,
      lastUsedAt: passkey.lastUsedAt,
    })),
    passwordConfigured: summary.passwordConfigured,
    problem: null,
    recoveryCodesRemaining: summary.recoveryCodes.remaining,
    sessions: sessions.map((session) => ({
      approximateLocation: session.approximateLocation,
      browser: session.browser,
      expiresAt: session.expiresAt,
      firstSeenAt: session.firstSeenAt,
      id: session.id,
      isCurrent: session.isCurrent,
      label: session.label,
      lastSeenAt: session.lastSeenAt,
      platform: session.platform,
    })),
    totpEnabled: summary.totp.enabled,
  };
}

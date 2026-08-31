// cspell:words Enrollment
import type { OrganisationRole } from "@/contracts/organisations";

import type { AuthActionResult, EmptyAuthSuccess, NavigatingAuthSuccess } from "./action-result";
import type {
  EmailChangeHandoffDto,
  EmailVerificationStateDto,
  OAuthConsentDecisionDto,
  OAuthConsentRequestDto,
  OAuthResultDto,
  PasskeySetupStateDto,
  PasskeySummaryDto,
  PasswordResetStateDto,
  ProfileDto,
  SecondFactorChallengeDto,
  SecuritySummaryDto,
  SessionSummaryDto,
  TotpEnrollmentStateDto,
  TotpEnrollmentSetupDto,
} from "./models";
import type { RecoveryCodesRevealHandoffDto } from "./recovery-code-reveal-contract";

export type RegisterField =
  "name" | "email" | "password" | "confirmPassword" | "acceptTerms" | "returnTo";

export type SignInField = "email" | "password" | "returnTo";
export type EmailField = "email";
export type PasswordResetField = "password" | "confirmPassword" | "returnTo";
export type TotpField = "code";
export type RecoveryCodeField = "recoveryCode";
export type ProfileField = "displayName" | "locale" | "productUpdatesEnabled";
export type EmailChangeField = "email";
export type ChangePasswordField = "currentPassword" | "password" | "confirmPassword";
export type PasskeyField = "passkeyId" | "name";
export type SessionField = "sessionId";

export type RegistrationResult = AuthActionResult<
  Readonly<{ verificationPending: true } & NavigatingAuthSuccess>,
  RegisterField
>;

export type PasswordSignInResult = AuthActionResult<
  | Readonly<{ secondFactorRequired: false } & NavigatingAuthSuccess>
  | Readonly<{ secondFactorRequired: true } & NavigatingAuthSuccess>,
  SignInField
>;

export type GenericEmailRequestResult = AuthActionResult<Readonly<{ accepted: true }>, EmailField>;

export type PasswordResetResult = AuthActionResult<NavigatingAuthSuccess, PasswordResetField>;
export type SignOutResult = AuthActionResult<NavigatingAuthSuccess>;

export type EmailVerificationStateResult = AuthActionResult<EmailVerificationStateDto>;
export type PasswordResetStateResult = AuthActionResult<PasswordResetStateDto>;

export type SecondFactorChallengeResult = AuthActionResult<SecondFactorChallengeDto>;
export type SecondFactorVerificationResult = AuthActionResult<NavigatingAuthSuccess, TotpField>;
export type RecoveryCodeVerificationResult = AuthActionResult<
  Readonly<{ replacementRequired: true } & NavigatingAuthSuccess>,
  RecoveryCodeField
>;
export type TotpEnrollmentStateResult = AuthActionResult<TotpEnrollmentStateDto>;
export type BeginTotpEnrollmentResult = AuthActionResult<TotpEnrollmentSetupDto>;
export type ConfirmTotpEnrollmentResult = AuthActionResult<
  RecoveryCodesRevealHandoffDto,
  TotpField
>;
export type ConfirmRecoveryCodesSavedResult = AuthActionResult<EmptyAuthSuccess>;

export type PasskeySetupStateResult = AuthActionResult<PasskeySetupStateDto>;

export type PasskeyClientOutcome =
  | Readonly<{
      state: "success";
      navigation: { kind: "internal"; path: string };
    }>
  | Readonly<{
      state:
        | "cancelled"
        | "unavailable"
        | "authentication_required"
        | "session_expired"
        | "fresh_auth_required"
        | "mfa_required"
        | "rate_limited"
        | "error";
    }>;

export type ProfileResult = AuthActionResult<ProfileDto>;
export type UpdateProfileResult = AuthActionResult<ProfileDto, ProfileField>;
export type EmailChangeResult = AuthActionResult<EmailChangeHandoffDto, EmailChangeField>;
export type ChangePasswordResult = AuthActionResult<NavigatingAuthSuccess, ChangePasswordField>;

export type SessionsResult = AuthActionResult<readonly SessionSummaryDto[]>;
export type RevokeSessionResult = AuthActionResult<
  Readonly<{ revokedSessionId: string; currentSessionEnded: boolean }>,
  SessionField
>;
export type RevokeOtherSessionsResult = AuthActionResult<Readonly<{ revokedCount: number }>>;

export type SecuritySummaryResult = AuthActionResult<SecuritySummaryDto>;
export type PasskeyListResult = AuthActionResult<readonly PasskeySummaryDto[]>;
export type RenamePasskeyResult = AuthActionResult<PasskeySummaryDto, PasskeyField>;
export type DeletePasskeyResult = AuthActionResult<
  Readonly<{ deletedPasskeyId: string }>,
  PasskeyField
>;
export type DisableTotpResult = AuthActionResult<EmptyAuthSuccess>;
export type PrepareRecoveryCodeRegenerationResult = AuthActionResult<RecoveryCodesRevealHandoffDto>;

export type OAuthConsentRequestResult = AuthActionResult<OAuthConsentRequestDto>;
export type OAuthConsentActionResult = AuthActionResult<
  OAuthConsentDecisionDto,
  "decision" | "optionalScopes"
>;
export type OAuthResult = AuthActionResult<OAuthResultDto>;

export type AssignableOrganisationRole = Exclude<OrganisationRole, "owner">;

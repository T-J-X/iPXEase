// cspell:words Enrollment
import type {
  BeginTotpEnrollmentResult,
  ChangePasswordResult,
  ConfirmRecoveryCodesSavedResult,
  ConfirmTotpEnrollmentResult,
  DeletePasskeyResult,
  DisableTotpResult,
  EmailChangeResult,
  EmailVerificationStateResult,
  GenericEmailRequestResult,
  OAuthConsentActionResult,
  OAuthConsentRequestResult,
  OAuthResult,
  PasskeyListResult,
  PasskeySetupStateResult,
  PasswordResetResult,
  PasswordResetStateResult,
  PasswordSignInResult,
  ProfileResult,
  RecoveryCodeVerificationResult,
  PrepareRecoveryCodeRegenerationResult,
  RegistrationResult,
  RenamePasskeyResult,
  RevokeOtherSessionsResult,
  RevokeSessionResult,
  SecondFactorChallengeResult,
  SecondFactorVerificationResult,
  SecuritySummaryResult,
  SessionsResult,
  SignOutResult,
  TotpEnrollmentStateResult,
  UpdateProfileResult,
} from "../public/contracts";
import type {
  CurrentAuthPrincipalResult,
  CurrentAuthenticatedPrincipalResult,
  CurrentOrganisationFreshAuthResult,
  CurrentTrustedRequestNetworkResult,
  OrganisationActorContext,
  OrganisationFreshAuthOperation,
} from "../public/models";
import type {
  RecoveryCodesRevealHttpResult,
  RecoveryCodesRevealStatusHttpResult,
} from "../public/recovery-code-reveal-contract";
import type { AuthActionLinkOutcome } from "../public/action-link-contract";
import type {
  BrowserMutationCsrfTokenResult,
  BrowserMutationCsrfVerification,
} from "../public/browser-mutation-csrf";
import type { AuthCsrfPurpose } from "./ports";

export interface AuthApplication {
  resolveCurrentPrincipal(): Promise<CurrentAuthPrincipalResult>;
  resolveCurrentAuthenticatedPrincipal(): Promise<CurrentAuthenticatedPrincipalResult>;
  resolveCurrentOrganisationFreshAuth(
    operation: OrganisationFreshAuthOperation,
  ): Promise<CurrentOrganisationFreshAuthResult>;
  resolveCurrentTrustedRequestNetwork(): Promise<CurrentTrustedRequestNetworkResult>;
  resolveOrganisationActorContext(): Promise<OrganisationActorContext | null>;
  readBrowserMutationCsrfToken(purpose: AuthCsrfPurpose): Promise<BrowserMutationCsrfTokenResult>;
  verifyBrowserMutationCsrf(
    request: Request,
    purpose: AuthCsrfPurpose,
  ): Promise<BrowserMutationCsrfVerification>;
  revealRecoveryCodes(request: Request): Promise<RecoveryCodesRevealHttpResult>;
  readRecoveryCodesRevealStatus(request: Request): Promise<RecoveryCodesRevealStatusHttpResult>;
  consumeEmailVerificationReference(
    request: Request,
    referenceId: string,
  ): Promise<AuthActionLinkOutcome>;
  exchangePasswordResetReference(
    request: Request,
    referenceId: string,
  ): Promise<AuthActionLinkOutcome>;
  registerWithPassword(formData: FormData): Promise<RegistrationResult>;
  signInWithPassword(formData: FormData): Promise<PasswordSignInResult>;
  requestPasswordReset(formData: FormData): Promise<GenericEmailRequestResult>;
  resetPassword(formData: FormData): Promise<PasswordResetResult>;
  resendVerificationEmail(formData: FormData): Promise<GenericEmailRequestResult>;
  readEmailVerificationState(): Promise<EmailVerificationStateResult>;
  readPasswordResetState(): Promise<PasswordResetStateResult>;
  signOut(): Promise<SignOutResult>;

  readSecondFactorChallenge(): Promise<SecondFactorChallengeResult>;
  verifyTotp(formData: FormData): Promise<SecondFactorVerificationResult>;
  verifyRecoveryCode(formData: FormData): Promise<RecoveryCodeVerificationResult>;
  readTotpEnrollmentState(): Promise<TotpEnrollmentStateResult>;
  beginTotpEnrollment(formData: FormData): Promise<BeginTotpEnrollmentResult>;
  confirmTotpEnrollment(formData: FormData): Promise<ConfirmTotpEnrollmentResult>;
  confirmRecoveryCodesSaved(): Promise<ConfirmRecoveryCodesSavedResult>;

  readPasskeySetupState(): Promise<PasskeySetupStateResult>;
  preparePasskeyEnrollment(name: string): Promise<PasskeySetupStateResult>;

  readProfile(): Promise<ProfileResult>;
  updateProfile(formData: FormData): Promise<UpdateProfileResult>;
  requestEmailChange(formData: FormData): Promise<EmailChangeResult>;
  changePassword(formData: FormData): Promise<ChangePasswordResult>;

  listSessions(): Promise<SessionsResult>;
  revokeSession(formData: FormData): Promise<RevokeSessionResult>;
  revokeOtherSessions(): Promise<RevokeOtherSessionsResult>;

  readSecuritySummary(): Promise<SecuritySummaryResult>;
  listPasskeys(): Promise<PasskeyListResult>;
  renamePasskey(formData: FormData): Promise<RenamePasskeyResult>;
  deletePasskey(formData: FormData): Promise<DeletePasskeyResult>;
  disableTotp(): Promise<DisableTotpResult>;
  prepareRecoveryCodeRegeneration(): Promise<PrepareRecoveryCodeRegenerationResult>;

  readOAuthConsentRequest(): Promise<OAuthConsentRequestResult>;
  submitOAuthConsent(formData: FormData): Promise<OAuthConsentActionResult>;
  readOAuthResult(): Promise<OAuthResult>;
}

export interface AuthApplicationFactory {
  create(): Promise<AuthApplication>;
}

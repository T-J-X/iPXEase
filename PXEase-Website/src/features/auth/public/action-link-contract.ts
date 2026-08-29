export const EMAIL_VERIFICATION_ACTION_PATH_PREFIX = "/api/auth/action/verify-email";
export const PASSWORD_RESET_ACTION_PATH_PREFIX = "/api/auth/action/reset-password";
export const AUTH_ACTION_REFERENCE_QUERY_NAME = "token";

export const EMAIL_VERIFICATION_DESTINATION = "/verify-email";
export const PASSWORD_RESET_DESTINATION = "/reset-password";

export interface AuthActionLinkOutcome {
  readonly state: "accepted" | "unavailable";
  readonly destination: typeof EMAIL_VERIFICATION_DESTINATION | typeof PASSWORD_RESET_DESTINATION;
}

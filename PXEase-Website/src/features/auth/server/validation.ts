// cspell:words otpauth
import type { SafeFieldErrorCode } from "@/lib/security/safe-problem";

export type FieldErrors<Field extends string> = Readonly<
  Partial<Record<Field, readonly SafeFieldErrorCode[]>>
>;

export type ValidationResult<Value, Field extends string> =
  | Readonly<{ valid: true; value: Value }>
  | Readonly<{ valid: false; fieldErrors: FieldErrors<Field> }>;

const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/u;
// oxlint-disable-next-line eslint/no-control-regex -- authentication text fields explicitly reject C0 controls and DEL
const CONTROL_CHARACTERS = /[\u0000-\u001f\u007f]/u;
const TOTP_PATTERN = /^\d{6}$/u;
const RECOVERY_CODE_PATTERN = /^[A-Za-z0-9-]{8,64}$/u;
const OPAQUE_ID_PATTERN = /^[A-Za-z0-9][A-Za-z0-9._:-]{0,199}$/u;
const ACTION_REFERENCE_PATTERN = /^[A-Za-z0-9_-]{20,200}$/u;
const RECOVERY_OPERATION_REFERENCE_PATTERN = /^[A-Za-z0-9_-]{32,256}$/u;

function rawString(formData: FormData, name: string, maximumLength: number): string | null {
  const value = formData.get(name);
  if (typeof value !== "string" || value.length > maximumLength || CONTROL_CHARACTERS.test(value)) {
    return null;
  }
  return value;
}

/** Passwords are opaque Unicode strings; spaces and control characters are not normalized. */
function rawPassword(formData: FormData, name: string, maximumLength: number): string | null {
  const value = formData.get(name);
  return typeof value === "string" && value.length <= maximumLength ? value : null;
}

function addIssue<Field extends string>(
  errors: Partial<Record<Field, readonly SafeFieldErrorCode[]>>,
  field: Field,
  issue: SafeFieldErrorCode,
): void {
  errors[field] = Object.freeze([issue]);
}

function finish<Value, Field extends string>(
  errors: Partial<Record<Field, readonly SafeFieldErrorCode[]>>,
  value: Value,
): ValidationResult<Value, Field> {
  return Object.keys(errors).length === 0
    ? Object.freeze({ valid: true, value })
    : Object.freeze({ valid: false, fieldErrors: Object.freeze(errors) });
}

export interface RegistrationValues {
  readonly name: string;
  readonly email: string;
  readonly password: string;
  readonly returnTo: string | null;
}

export function validateRegistration(
  formData: FormData,
): ValidationResult<
  RegistrationValues,
  "name" | "email" | "password" | "confirmPassword" | "acceptTerms" | "returnTo"
> {
  const errors: Partial<
    Record<
      "name" | "email" | "password" | "confirmPassword" | "acceptTerms" | "returnTo",
      readonly SafeFieldErrorCode[]
    >
  > = {};

  const rawName = rawString(formData, "name", 100);
  const name = rawName?.trim().normalize("NFC") ?? "";
  if (name === "") addIssue(errors, "name", "required");
  else if (name.length > 100) addIssue(errors, "name", "too_long");

  const email = normalizeEmail(rawString(formData, "email", 254));
  if (email === null) addIssue(errors, "email", "invalid");

  const password = rawPassword(formData, "password", 128);
  if (password === null || password === "") addIssue(errors, "password", "required");
  else if (password.length < 12) addIssue(errors, "password", "too_short");
  else if (password.length > 128) addIssue(errors, "password", "too_long");

  const confirmation = rawPassword(formData, "confirmPassword", 128);
  if (confirmation === null || confirmation === "") addIssue(errors, "confirmPassword", "required");
  else if (password !== confirmation) addIssue(errors, "confirmPassword", "mismatch");

  if (formData.get("acceptTerms") !== "accepted") addIssue(errors, "acceptTerms", "required");

  const returnTo = rawString(formData, "returnTo", 2_048);
  if (formData.has("returnTo") && returnTo === null) addIssue(errors, "returnTo", "invalid");

  return finish(errors, {
    name,
    email: email ?? "",
    password: password ?? "",
    returnTo,
  });
}

export interface PasswordSignInValues {
  readonly email: string;
  readonly password: string;
  readonly returnTo: string | null;
}

export function validatePasswordSignIn(
  formData: FormData,
): ValidationResult<PasswordSignInValues, "email" | "password" | "returnTo"> {
  const errors: Partial<Record<"email" | "password" | "returnTo", readonly SafeFieldErrorCode[]>> =
    {};
  const email = normalizeEmail(rawString(formData, "email", 254));
  if (email === null) addIssue(errors, "email", "invalid");

  const password = rawPassword(formData, "password", 128);
  if (password === null || password === "") addIssue(errors, "password", "required");

  const returnTo = rawString(formData, "returnTo", 2_048);
  if (formData.has("returnTo") && returnTo === null) addIssue(errors, "returnTo", "invalid");

  return finish(errors, {
    email: email ?? "",
    password: password ?? "",
    returnTo,
  });
}

export function normalizeEmail(value: string | null): string | null {
  if (value === null || value !== value.trim() || value.length < 3 || value.length > 254)
    return null;
  const normalized = value.normalize("NFC").toLowerCase();
  return EMAIL_PATTERN.test(normalized) ? normalized : null;
}

export function validateEmailForm(
  formData: FormData,
): ValidationResult<Readonly<{ email: string }>, "email"> {
  const email = normalizeEmail(rawString(formData, "email", 254));
  return email === null
    ? Object.freeze({
        valid: false,
        fieldErrors: Object.freeze({
          email: Object.freeze(["invalid"] as const),
        }),
      })
    : Object.freeze({ valid: true, value: Object.freeze({ email }) });
}

export function validateNewPassword(
  formData: FormData,
): ValidationResult<
  Readonly<{ password: string; returnTo: string | null }>,
  "password" | "confirmPassword" | "returnTo"
> {
  const errors: Partial<
    Record<"password" | "confirmPassword" | "returnTo", readonly SafeFieldErrorCode[]>
  > = {};
  const password = rawPassword(formData, "password", 128);
  const confirmation = rawPassword(formData, "confirmPassword", 128);
  if (password === null || password === "") addIssue(errors, "password", "required");
  else if (password.length < 12) addIssue(errors, "password", "too_short");
  else if (password.length > 128) addIssue(errors, "password", "too_long");
  if (confirmation === null || confirmation === "") addIssue(errors, "confirmPassword", "required");
  else if (confirmation !== password) addIssue(errors, "confirmPassword", "mismatch");
  const returnTo = rawString(formData, "returnTo", 2_048);
  if (formData.has("returnTo") && returnTo === null) addIssue(errors, "returnTo", "invalid");
  return finish(errors, { password: password ?? "", returnTo });
}

export function validatePasswordChange(
  formData: FormData,
): ValidationResult<
  Readonly<{ currentPassword: string; password: string }>,
  "currentPassword" | "password" | "confirmPassword"
> {
  const errors: Partial<
    Record<"currentPassword" | "password" | "confirmPassword", readonly SafeFieldErrorCode[]>
  > = {};
  const currentPassword = rawPassword(formData, "currentPassword", 128);
  const password = rawPassword(formData, "password", 128);
  const confirmation = rawPassword(formData, "confirmPassword", 128);
  if (currentPassword === null || currentPassword === "")
    addIssue(errors, "currentPassword", "required");
  if (password === null || password === "") addIssue(errors, "password", "required");
  else if (password.length < 12) addIssue(errors, "password", "too_short");
  if (confirmation === null || confirmation === "") addIssue(errors, "confirmPassword", "required");
  else if (confirmation !== password) addIssue(errors, "confirmPassword", "mismatch");
  return finish(errors, {
    currentPassword: currentPassword ?? "",
    password: password ?? "",
  });
}

export function validateTotpForm(
  formData: FormData,
): ValidationResult<Readonly<{ code: string }>, "code"> {
  const code = rawString(formData, "code", 8)?.replace(/[\s-]/gu, "") ?? "";
  return TOTP_PATTERN.test(code)
    ? Object.freeze({ valid: true, value: Object.freeze({ code }) })
    : Object.freeze({
        valid: false,
        fieldErrors: Object.freeze({
          code: Object.freeze(["invalid"] as const),
        }),
      });
}

export function validateRecoveryCodeForm(
  formData: FormData,
): ValidationResult<Readonly<{ recoveryCode: string }>, "recoveryCode"> {
  const code = rawString(formData, "recoveryCode", 64)?.trim() ?? "";
  return RECOVERY_CODE_PATTERN.test(code)
    ? Object.freeze({
        valid: true,
        value: Object.freeze({ recoveryCode: code }),
      })
    : Object.freeze({
        valid: false,
        fieldErrors: Object.freeze({
          recoveryCode: Object.freeze(["invalid"] as const),
        }),
      });
}

export function validateProfileForm(formData: FormData): ValidationResult<
  Readonly<{
    displayName: string;
    locale: string;
    productUpdatesEnabled: boolean;
  }>,
  "displayName" | "locale" | "productUpdatesEnabled"
> {
  const errors: Partial<
    Record<"displayName" | "locale" | "productUpdatesEnabled", readonly SafeFieldErrorCode[]>
  > = {};
  const displayName = rawString(formData, "displayName", 100)?.trim().normalize("NFC") ?? "";
  if (displayName === "") addIssue(errors, "displayName", "required");
  const locale = rawString(formData, "locale", 16) ?? "";
  if (locale !== "en-GB") addIssue(errors, "locale", "unsupported");
  const productUpdatesValue = formData.get("productUpdatesEnabled");
  if (
    productUpdatesValue !== null &&
    productUpdatesValue !== "enabled" &&
    productUpdatesValue !== "on"
  ) {
    addIssue(errors, "productUpdatesEnabled", "invalid");
  }
  return finish(errors, {
    displayName,
    locale,
    productUpdatesEnabled: productUpdatesValue === "enabled" || productUpdatesValue === "on",
  });
}

export function validateOpaqueFormId<Field extends string>(
  formData: FormData,
  field: Field,
): ValidationResult<Readonly<{ id: string }>, Field> {
  const id = rawString(formData, field, 200) ?? "";
  if (OPAQUE_ID_PATTERN.test(id)) {
    return Object.freeze({ valid: true, value: Object.freeze({ id }) });
  }
  const fieldErrors: Partial<Record<Field, readonly SafeFieldErrorCode[]>> = {};
  fieldErrors[field] = Object.freeze(["invalid"] as const);
  return Object.freeze({
    valid: false,
    fieldErrors: Object.freeze(fieldErrors),
  });
}

export function validatePasskeyName(
  value: unknown,
): ValidationResult<Readonly<{ name: string }>, "name"> {
  const name =
    typeof value === "string" && !CONTROL_CHARACTERS.test(value)
      ? value.trim().normalize("NFC")
      : "";
  if (name === "") {
    return Object.freeze({
      valid: false,
      fieldErrors: Object.freeze({
        name: Object.freeze(["required"] as const),
      }),
    });
  }
  if (name.length > 64) {
    return Object.freeze({
      valid: false,
      fieldErrors: Object.freeze({
        name: Object.freeze(["too_long"] as const),
      }),
    });
  }
  return Object.freeze({ valid: true, value: Object.freeze({ name }) });
}

export function manualKeyFromProvisioningUri(uri: string): string {
  let parsed: URL;
  try {
    parsed = new URL(uri);
  } catch {
    throw new Error("Invalid TOTP provisioning URI");
  }
  const secret = parsed.searchParams.get("secret");
  if (parsed.protocol !== "otpauth:" || secret === null || !/^[A-Z2-7]{16,128}$/u.test(secret)) {
    throw new Error("Invalid TOTP provisioning URI");
  }
  return secret;
}

export function isSafeRecoveryCodeSet(value: readonly string[]): boolean {
  return (
    value.length >= 6 &&
    value.length <= 20 &&
    new Set(value).size === value.length &&
    value.every((code) => RECOVERY_CODE_PATTERN.test(code))
  );
}

export function isOpaqueActionReference(value: unknown): value is string {
  return typeof value === "string" && ACTION_REFERENCE_PATTERN.test(value);
}

export function isOpaqueRecoveryOperationReference(value: unknown): value is string {
  return typeof value === "string" && RECOVERY_OPERATION_REFERENCE_PATTERN.test(value);
}

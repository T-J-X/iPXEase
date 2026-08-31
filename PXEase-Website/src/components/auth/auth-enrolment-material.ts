// cspell:words otpauth

export type TotpSetupMaterial = {
  manualKey: string;
  provisioningUri: string;
};

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function readSuccessData(value: unknown): Record<string, unknown> | undefined {
  if (!isRecord(value) || value.state !== "success" || !isRecord(value.data)) {
    return undefined;
  }

  return value.data;
}

function hasControlCharacters(value: string): boolean {
  for (const character of value) {
    const codePoint = character.codePointAt(0);
    if (codePoint !== undefined && (codePoint < 32 || codePoint === 127)) {
      return true;
    }
  }

  return false;
}

export function readTotpSetupMaterial(value: unknown): TotpSetupMaterial | undefined {
  const data = readSuccessData(value);
  if (
    !data ||
    typeof data.provisioningUri !== "string" ||
    !data.provisioningUri.startsWith("otpauth://totp/") ||
    data.provisioningUri.length > 2_048 ||
    hasControlCharacters(data.provisioningUri) ||
    typeof data.manualKey !== "string" ||
    !/^[A-Z2-7 -]{16,160}$/iu.test(data.manualKey)
  ) {
    return undefined;
  }

  return {
    manualKey: data.manualKey,
    provisioningUri: data.provisioningUri,
  };
}

export function readRecoveryCodes(value: unknown): readonly string[] | undefined {
  if (
    !isRecord(value) ||
    value.state !== "revealed" ||
    value.purpose !== "totp_enrolment" ||
    !Array.isArray(value.recoveryCodes) ||
    value.recoveryCodes.length < 6 ||
    value.recoveryCodes.length > 20
  ) {
    return undefined;
  }

  const codes = value.recoveryCodes.filter(
    (code): code is string => typeof code === "string" && /^[A-Z0-9-]{8,64}$/iu.test(code),
  );

  if (codes.length !== value.recoveryCodes.length || new Set(codes).size !== codes.length) {
    return undefined;
  }

  return codes;
}

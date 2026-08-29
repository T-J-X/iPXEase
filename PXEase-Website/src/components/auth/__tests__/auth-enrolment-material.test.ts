// cspell:words DPEHPK EHPK hotp JBSW JBSWY otpauth

import { describe, expect, it } from "vitest";

import {
  readRecoveryCodes,
  readTotpSetupMaterial,
} from "../auth-enrolment-material";

describe("readTotpSetupMaterial", () => {
  it("accepts only the synthetic TOTP setup result", () => {
    const material = readTotpSetupMaterial({
      state: "success",
      data: {
        manualKey: "JBSW Y3DP EHPK 3PXP",
        provisioningUri:
          "otpauth://totp/IPXEase:synthetic?secret=JBSWY3DPEHPK3PXP&issuer=IPXEase",
      },
    });

    expect(material?.manualKey).toBe("JBSW Y3DP EHPK 3PXP");
    expect(material?.provisioningUri.startsWith("otpauth://totp/")).toBe(true);
  });

  it.each([
    "https://example.invalid/totp",
    "otpauth://hotp/IPXEase:synthetic?secret=JBSWY3DPEHPK3PXP",
    "otpauth://totp/IPXEase:synthetic\n?secret=JBSWY3DPEHPK3PXP",
  ])("rejects an unsafe provisioning URI", (provisioningUri) => {
    expect(
      readTotpSetupMaterial({
        state: "success",
        data: {
          manualKey: "JBSW Y3DP EHPK 3PXP",
          provisioningUri,
        },
      }),
    ).toBeUndefined();
  });
});

describe("readRecoveryCodes", () => {
  const syntheticCodes = [
    "TEST-0001",
    "TEST-0002",
    "TEST-0003",
    "TEST-0004",
    "TEST-0005",
    "TEST-0006",
  ] as const;

  it("accepts a bounded unique synthetic code set", () => {
    expect(
      readRecoveryCodes({
        state: "revealed",
        purpose: "totp_enrolment",
        recoveryCodes: syntheticCodes,
      }),
    ).toEqual(syntheticCodes);
  });

  it("rejects duplicate or malformed codes", () => {
    expect(
      readRecoveryCodes({
        state: "revealed",
        purpose: "totp_enrolment",
        recoveryCodes: [
          "TEST-0001",
          "TEST-0001",
          "TEST-0003",
          "TEST-0004",
          "TEST-0005",
          "TEST-0006",
        ],
      }),
    ).toBeUndefined();

    expect(
      readRecoveryCodes({
        state: "revealed",
        purpose: "totp_enrolment",
        recoveryCodes: ["short", ...syntheticCodes],
      }),
    ).toBeUndefined();
  });

  it("rejects codes from another reveal purpose or a reusable action envelope", () => {
    expect(
      readRecoveryCodes({
        state: "revealed",
        purpose: "rotation",
        recoveryCodes: syntheticCodes,
      }),
    ).toBeUndefined();
    expect(
      readRecoveryCodes({
        state: "success",
        data: { recoveryCodes: syntheticCodes },
      }),
    ).toBeUndefined();
  });
});

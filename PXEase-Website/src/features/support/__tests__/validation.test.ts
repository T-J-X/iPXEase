import { describe, expect, it } from "vitest";

import {
  SUPPORT_FORM_MAX_BYTES,
  SUPPORT_MESSAGE_MAX_CHARACTERS,
  validateSupportFormData,
} from "../validation";

function validFormData(): FormData {
  const formData = new FormData();
  formData.set("name", "Mina Shah");
  formData.set("email", "amina@example.test");
  formData.set("topic", "licensing-activation");
  formData.set(
    "message",
    "Activation stopped after I replaced this Mac. What should I check next?",
  );
  formData.set("consent", "support-contact-v1");
  formData.set("company", "");
  formData.set("idempotencyKey", "synthetic_submission_0001");
  return formData;
}

describe("validateSupportFormData", () => {
  it("returns a minimal normalised input for a valid request", () => {
    const result = validateSupportFormData(validFormData());

    expect(result).toEqual({
      success: true,
      data: {
        idempotencyKey: "synthetic_submission_0001",
        name: "Mina Shah",
        email: "amina@example.test",
        topic: "licensing-activation",
        message: "Activation stopped after I replaced this Mac. What should I check next?",
        consentVersion: "support-contact-v1",
        honeypotTriggered: false,
      },
    });
  });

  it("keeps interpreter-looking text as inert user content", () => {
    const formData = validFormData();
    const message = "The screen showed <script>alert(1)</script> and ' OR 1=1; please help.";
    formData.set("message", message);

    const result = validateSupportFormData(formData);

    expect(result.success).toBe(true);
    if (!result.success) throw new Error("Expected valid support form data");
    expect(result.data.message).toBe(message);
  });

  it("rejects duplicate values instead of accepting parameter pollution", () => {
    const formData = validFormData();
    formData.append("topic", "billing-purchase");

    expect(validateSupportFormData(formData)).toEqual({
      success: false,
      fieldErrors: { topic: ["invalid"] },
    });
  });

  it("rejects unexpected fields but permits React action metadata", () => {
    const unexpected = validFormData();
    unexpected.set("accountId", "another-account");
    expect(validateSupportFormData(unexpected)).toEqual({
      success: false,
      fieldErrors: { form: ["unsupported"] },
    });

    const frameworkMetadata = validFormData();
    frameworkMetadata.set("$ACTION_ID_test", "synthetic-action-reference");
    expect(validateSupportFormData(frameworkMetadata).success).toBe(true);
  });

  it("rejects every attachment", () => {
    const formData = validFormData();
    formData.set("attachment", new Blob(["synthetic"]), "diagnostic.txt");

    expect(validateSupportFormData(formData)).toEqual({
      success: false,
      fieldErrors: {
        form: ["unsupported"],
      },
    });
  });

  it("rejects the application payload ceiling before schema work", () => {
    const formData = validFormData();
    formData.set("$ACTION_ID_padding", "x".repeat(SUPPORT_FORM_MAX_BYTES));

    expect(validateSupportFormData(formData)).toEqual({
      success: false,
      fieldErrors: {
        form: ["too_long"],
      },
    });
  });

  it("enforces consent and message limits", () => {
    const noConsent = validFormData();
    noConsent.delete("consent");
    const consentResult = validateSupportFormData(noConsent);
    expect(consentResult.success).toBe(false);
    if (consentResult.success) throw new Error("Expected the missing consent to fail");
    expect(consentResult.fieldErrors.consent).toBeDefined();

    const tooLong = validFormData();
    tooLong.set("message", "x".repeat(SUPPORT_MESSAGE_MAX_CHARACTERS + 1));
    const messageResult = validateSupportFormData(tooLong);
    expect(messageResult.success).toBe(false);
    if (messageResult.success) throw new Error("Expected the oversized message to fail");
    expect(messageResult.fieldErrors.message).toBeDefined();
  });

  it("marks a filled honeypot without storing a different request shape", () => {
    const formData = validFormData();
    formData.set("company", "Synthetic Bot Company");

    const result = validateSupportFormData(formData);

    expect(result.success).toBe(true);
    if (!result.success) throw new Error("Expected the honeypot request to parse");
    expect(result.data.honeypotTriggered).toBe(true);
  });

  it("rejects unsupported control characters", () => {
    const formData = validFormData();
    formData.set("message", "A valid-looking message with a null byte\u0000 inside it.");

    const result = validateSupportFormData(formData);

    expect(result.success).toBe(false);
    if (result.success) throw new Error("Expected the control character to fail");
    expect(result.fieldErrors.message).toContain("unsupported");
  });

  it("rejects likely secrets and unnecessary contact details in the message", () => {
    const licenceKey = validFormData();
    licenceKey.set("message", "My licence is TEST-KEYS-ONLY and it stopped activating yesterday.");
    const licenceResult = validateSupportFormData(licenceKey);
    expect(licenceResult.success).toBe(false);
    if (licenceResult.success) throw new Error("Expected the likely licence key to fail");
    expect(licenceResult.fieldErrors.message).toContain("unsupported");

    const extraEmail = validFormData();
    extraEmail.set(
      "message",
      "Please also contact a-second-person@example.test about this activation issue.",
    );
    expect(validateSupportFormData(extraEmail).success).toBe(false);
  });

  it("reports canonical required errors for a completely empty request", () => {
    const result = validateSupportFormData(new FormData());

    expect(result.success).toBe(false);
    if (result.success) throw new Error("Expected empty support form data to fail");
    expect(result.fieldErrors).toMatchObject({
      email: ["required", "invalid"],
      topic: ["required"],
      message: ["too_short"],
      consent: ["required"],
      form: ["invalid"],
    });
  });

  it("maps bounded schema failures to reviewed field codes", () => {
    const formData = validFormData();
    formData.set("name", "n".repeat(81));
    formData.set("email", `${"e".repeat(250)}@example.test`);
    formData.set("topic", "not-a-support-topic");
    formData.set("message", "Too short");
    formData.set("consent", "obsolete-consent");
    formData.set("idempotencyKey", "short");

    const result = validateSupportFormData(formData);

    expect(result.success).toBe(false);
    if (result.success) throw new Error("Expected bounded schema failures");
    expect(result.fieldErrors).toMatchObject({
      name: ["too_long"],
      email: ["too_long"],
      topic: ["required"],
      message: ["too_short"],
      consent: ["required"],
      form: ["invalid"],
    });
  });

  it("rejects duplicate honeypot and idempotency controls as form pollution", () => {
    const duplicateHoneypot = validFormData();
    duplicateHoneypot.append("company", "second-value");
    expect(validateSupportFormData(duplicateHoneypot)).toEqual({
      success: false,
      fieldErrors: { form: ["invalid"] },
    });

    const duplicateKey = validFormData();
    duplicateKey.append("idempotencyKey", "synthetic_submission_0002");
    expect(validateSupportFormData(duplicateKey)).toEqual({
      success: false,
      fieldErrors: { form: ["invalid"] },
    });
  });

  it("normalises safe plain text while omitting an empty display name", () => {
    const formData = validFormData();
    formData.set("name", "   ");
    formData.set("message", "  Activation failed after restart.\r\nI can reproduce it safely.  ");

    const result = validateSupportFormData(formData);

    expect(result.success).toBe(true);
    if (!result.success) throw new Error("Expected normalised support form data");
    expect(result.data).not.toHaveProperty("name");
    expect(result.data.message).toBe(
      "Activation failed after restart.\nI can reproduce it safely.",
    );
  });
});

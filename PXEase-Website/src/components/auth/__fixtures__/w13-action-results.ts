// integration-seam: synthetic test-only doubles for W13
// @/features/auth/public/*. Production code must never import this module.

export const w13ActionResults = Object.freeze({
  success: {
    state: "success",
    requestId: "test-request-success-0001",
    data: {},
  },
  validation: {
    state: "validation_error",
    requestId: "test-request-validation-0001",
    problem: {
      code: "validation_failed",
      detail: "This display string must be ignored.",
      requestId: "test-request-validation-0001",
      status: 400,
      title: "This title must be ignored.",
    },
    fieldErrors: {
      email: ["invalid"],
      password: ["too_short"],
      producerOnlyField: ["raw_producer_message"],
    },
  },
  authenticationFailure: {
    state: "authentication_required",
    requestId: "test-request-auth-0001",
    problem: {
      code: "authentication_required",
      detail: "A producer detail that must not reach the page.",
      requestId: "test-request-auth-0001",
      status: 401,
      title: "Producer title",
    },
    vendorMessage: "No user exists for synthetic@example.invalid",
    token: "synthetic-token-must-be-discarded",
  },
  rateLimited: {
    state: "rate_limited",
    requestId: "test-request-rate-0001",
    problem: {
      code: "rate_limited",
      detail: "Producer detail",
      requestId: "test-request-rate-0001",
      retryAfterSeconds: 31.2,
      status: 429,
      title: "Producer title",
    },
  },
});

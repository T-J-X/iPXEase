// @vitest-environment node
// cspell:words uidx

import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const baseline = readFileSync(
  new URL("../../../drizzle/0000_wave1_data_contracts.sql", import.meta.url),
  "utf8",
);
const hardening = readFileSync(
  new URL("../../../drizzle/0001_runtime_hardening.sql", import.meta.url),
  "utf8",
);
const reliabilityHardening = readFileSync(
  new URL("../../../drizzle/0002_contract_reliability_hardening.sql", import.meta.url),
  "utf8",
);
const recoveryRevealAndLicensingRetry = readFileSync(
  new URL("../../../drizzle/0003_recovery_reveal_and_licensing_retry.sql", import.meta.url),
  "utf8",
);

describe("database migration invariants", () => {
  it("freezes provider idempotency and exact ownership constraints", () => {
    expect(baseline).toContain("webhook_events_provider_event_uidx");
    expect(reliabilityHardening).toContain("webhook_events_keygen_idempotency_uidx");
    expect(baseline).toContain("licenses_exactly_one_owner_check");
    expect(baseline).toContain("entitlements_exactly_one_owner_check");
    expect(hardening).toContain("organization_exactly_one_owner");
    expect(hardening).toContain("member_exactly_one_owner");
  });

  it("persists replayable activation denial outcomes without fingerprints", () => {
    expect(baseline).toContain("licensing_operation_receipts_request_uidx");
    expect(reliabilityHardening).toContain('"request_payload_digest" varchar(64) NOT NULL');
    expect(reliabilityHardening).toContain("ipxease.activation-claim.v1+ordered-json");
    expect(reliabilityHardening).toContain("email_intents_source_operation_uidx");
    expect(reliabilityHardening).toContain("existing licensing operation receipts predate");
    expect(baseline).toContain("'limit_reached','fingerprint_conflict'");
    expect(baseline).not.toMatch(
      /"(?:raw_)?(?:license|licence)_key"|"card_number"|"payment_instrument"|"device_fingerprint"/iu,
    );
  });

  it("persists bounded activation retries and secret-free recovery reveal state", () => {
    expect(recoveryRevealAndLicensingRetry).toContain(
      'ADD COLUMN "available_at" timestamp with time zone',
    );
    expect(recoveryRevealAndLicensingRetry).toContain(
      "licensing_operation_receipts_schedule_check",
    );
    expect(recoveryRevealAndLicensingRetry).toContain(
      'CREATE TABLE "auth_recovery_reveal_operations"',
    );
    expect(recoveryRevealAndLicensingRetry).toContain(
      "auth_recovery_reveal_operations_state_time_check",
    );
    expect(recoveryRevealAndLicensingRetry).not.toMatch(
      /raw_operation_reference|recovery_code|totp_secret/iu,
    );
  });

  it("binds publication to canonical digest approvals and clean targets", () => {
    expect(hardening).toContain("ipxease.release-manifest.v1+jcs");
    expect(hardening).toContain("approved_manifest_digest");
    expect(hardening).toContain("approval_reviewer_count <> 2");
    expect(hardening).toContain("clean_machine_install_launch_passed");
    expect(hardening).toContain('candidate."minimum_macos"');
    expect(baseline).toContain("release_evidence_artifact_clean_target_uidx");
  });

  it("keeps audit and release histories append-only", () => {
    expect(baseline).toContain("audit_events_source_event_id_uidx");
    expect(hardening).toContain("audit_events_append_only");
    expect(hardening).toContain("release_state_transitions_append_only");
    expect(hardening).toContain("release_catalogue_revisions_append_only");
  });
});

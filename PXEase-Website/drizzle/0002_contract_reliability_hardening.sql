-- cspell:words keygen Keygen uidx licen

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM "licensing_operation_receipts") THEN
    RAISE EXCEPTION 'W05 repair required: existing licensing operation receipts predate payload-bound claims';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM "webhook_events"
    WHERE "provider" = 'keygen' AND "idempotency_key_digest" IS NOT NULL
    GROUP BY "provider", "environment", "idempotency_key_digest"
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'W05 repair required: duplicate Keygen idempotency digests require manual review';
  END IF;
END
$$;--> statement-breakpoint
ALTER TABLE "licensing_operation_receipts" DROP CONSTRAINT "licensing_operation_receipts_digest_check";--> statement-breakpoint
ALTER TABLE "licensing_operation_receipts" DROP CONSTRAINT "licensing_operation_receipts_version_check";--> statement-breakpoint
ALTER TABLE "entitlements" ADD COLUMN "current_major_version" integer;--> statement-breakpoint
ALTER TABLE "licensing_operation_receipts" ADD COLUMN "request_payload_digest" varchar(64) NOT NULL;--> statement-breakpoint
ALTER TABLE "licensing_operation_receipts" ADD COLUMN "request_payload" jsonb NOT NULL;--> statement-breakpoint
ALTER TABLE "email_intents" ADD COLUMN "source_operation_id" uuid;--> statement-breakpoint
ALTER TABLE "email_intents" ADD CONSTRAINT "email_intents_source_operation_id_outbox_jobs_id_fk" FOREIGN KEY ("source_operation_id") REFERENCES "public"."outbox_jobs"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
CREATE UNIQUE INDEX "email_intents_source_operation_uidx" ON "email_intents" USING btree ("source_operation_id") WHERE "email_intents"."source_operation_id" is not null;--> statement-breakpoint
CREATE UNIQUE INDEX "webhook_events_keygen_idempotency_uidx" ON "webhook_events" USING btree ("provider","environment","idempotency_key_digest") WHERE "webhook_events"."provider" = 'keygen' and "webhook_events"."idempotency_key_digest" is not null;--> statement-breakpoint
ALTER TABLE "entitlements" ADD CONSTRAINT "entitlements_current_major_check" CHECK ("entitlements"."current_major_version" is null or "entitlements"."current_major_version" > 0);--> statement-breakpoint
ALTER TABLE "licensing_operation_receipts" ADD CONSTRAINT "licensing_operation_receipts_activation_claim_check" CHECK ("licensing_operation_receipts"."kind" <> 'activate_device' or ("licensing_operation_receipts"."license_id" is not null and "licensing_operation_receipts"."binding_pseudonym_digest" is not null and "licensing_operation_receipts"."request_payload"->>'canonicalization' = 'ipxease.activation-claim.v1+ordered-json' and "licensing_operation_receipts"."request_payload"->>'action' = 'activate_device' and "licensing_operation_receipts"."request_payload"#>>'{resource,localLicenceId}' = "licensing_operation_receipts"."license_id"::text and "licensing_operation_receipts"."request_payload"#>>'{device,deviceBindingPseudonym}' ~ '^[A-Za-z0-9_-]{43}$' and not ("licensing_operation_receipts"."request_payload"::text ~* '"(raw_?)?(fingerprint|licen[cs]e_?key)"[[:space:]]*:')));--> statement-breakpoint
ALTER TABLE "licensing_operation_receipts" ADD CONSTRAINT "licensing_operation_receipts_digest_check" CHECK ("licensing_operation_receipts"."request_key_digest" ~ '^[0-9a-f]{64}$' and "licensing_operation_receipts"."request_payload_digest" ~ '^[0-9a-f]{64}$' and ("licensing_operation_receipts"."binding_pseudonym_digest" is null or "licensing_operation_receipts"."binding_pseudonym_digest" ~ '^[0-9a-f]{64}$'));--> statement-breakpoint
ALTER TABLE "licensing_operation_receipts" ADD CONSTRAINT "licensing_operation_receipts_version_check" CHECK ("licensing_operation_receipts"."version" >= 0 and jsonb_typeof("licensing_operation_receipts"."request_payload") = 'object' and jsonb_typeof("licensing_operation_receipts"."provider_projection") = 'object');

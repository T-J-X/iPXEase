-- cspell:words uidx uuidv

CREATE TYPE "public"."recovery_reveal_purpose" AS ENUM('totp_enrolment', 'rotation');--> statement-breakpoint
CREATE TYPE "public"."recovery_reveal_state" AS ENUM('not_started', 'pending', 'completed', 'failed');--> statement-breakpoint
ALTER TYPE "public"."auth_ceremony_purpose" ADD VALUE 'recovery_reveal';--> statement-breakpoint
CREATE TABLE "auth_recovery_reveal_operations" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"operation_reference_digest" varchar(64) NOT NULL,
	"user_id" text NOT NULL,
	"session_id" text NOT NULL,
	"purpose" "recovery_reveal_purpose" NOT NULL,
	"ceremony_id" uuid NOT NULL,
	"state" "recovery_reveal_state" DEFAULT 'not_started' NOT NULL,
	"started_at" timestamp with time zone,
	"lease_expires_at" timestamp with time zone,
	"started_request_id" uuid,
	"completed_at" timestamp with time zone,
	"completed_request_id" uuid,
	"failed_at" timestamp with time zone,
	"failed_request_id" uuid,
	"expires_at" timestamp with time zone NOT NULL,
	"version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "auth_recovery_reveal_operations_digest_check" CHECK ("auth_recovery_reveal_operations"."operation_reference_digest" ~ '^[0-9a-f]{64}$'),
	CONSTRAINT "auth_recovery_reveal_operations_expiry_check" CHECK ("auth_recovery_reveal_operations"."expires_at" > "auth_recovery_reveal_operations"."created_at"),
	CONSTRAINT "auth_recovery_reveal_operations_state_time_check" CHECK (("auth_recovery_reveal_operations"."state" = 'not_started' and "auth_recovery_reveal_operations"."started_at" is null and "auth_recovery_reveal_operations"."lease_expires_at" is null and "auth_recovery_reveal_operations"."completed_at" is null and "auth_recovery_reveal_operations"."failed_at" is null) or ("auth_recovery_reveal_operations"."state" = 'pending' and "auth_recovery_reveal_operations"."started_at" is not null and "auth_recovery_reveal_operations"."lease_expires_at" > "auth_recovery_reveal_operations"."started_at" and "auth_recovery_reveal_operations"."lease_expires_at" <= "auth_recovery_reveal_operations"."expires_at" and "auth_recovery_reveal_operations"."started_request_id" is not null and "auth_recovery_reveal_operations"."completed_at" is null and "auth_recovery_reveal_operations"."failed_at" is null) or ("auth_recovery_reveal_operations"."state" = 'completed' and "auth_recovery_reveal_operations"."started_at" is not null and "auth_recovery_reveal_operations"."lease_expires_at" is null and "auth_recovery_reveal_operations"."completed_at" >= "auth_recovery_reveal_operations"."started_at" and "auth_recovery_reveal_operations"."completed_request_id" is not null and "auth_recovery_reveal_operations"."failed_at" is null) or ("auth_recovery_reveal_operations"."state" = 'failed' and "auth_recovery_reveal_operations"."started_at" is not null and "auth_recovery_reveal_operations"."lease_expires_at" is null and "auth_recovery_reveal_operations"."completed_at" is null and "auth_recovery_reveal_operations"."failed_at" >= "auth_recovery_reveal_operations"."started_at" and "auth_recovery_reveal_operations"."failed_request_id" is not null)),
	CONSTRAINT "auth_recovery_reveal_operations_version_check" CHECK ("auth_recovery_reveal_operations"."version" >= 0)
);
--> statement-breakpoint
ALTER TABLE "licensing_operation_receipts" ADD COLUMN "available_at" timestamp with time zone DEFAULT now() NOT NULL;--> statement-breakpoint
ALTER TABLE "auth_recovery_reveal_operations" ADD CONSTRAINT "auth_recovery_reveal_operations_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "auth_recovery_reveal_operations" ADD CONSTRAINT "auth_recovery_reveal_operations_session_id_session_id_fk" FOREIGN KEY ("session_id") REFERENCES "public"."session"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "auth_recovery_reveal_operations" ADD CONSTRAINT "auth_recovery_reveal_operations_ceremony_id_auth_ceremonies_id_fk" FOREIGN KEY ("ceremony_id") REFERENCES "public"."auth_ceremonies"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
CREATE UNIQUE INDEX "auth_recovery_reveal_operations_reference_uidx" ON "auth_recovery_reveal_operations" USING btree ("operation_reference_digest");--> statement-breakpoint
CREATE UNIQUE INDEX "auth_recovery_reveal_operations_ceremony_uidx" ON "auth_recovery_reveal_operations" USING btree ("ceremony_id");--> statement-breakpoint
CREATE INDEX "auth_recovery_reveal_operations_binding_idx" ON "auth_recovery_reveal_operations" USING btree ("user_id","session_id","operation_reference_digest");--> statement-breakpoint
CREATE INDEX "auth_recovery_reveal_operations_pending_lease_idx" ON "auth_recovery_reveal_operations" USING btree ("state","lease_expires_at");--> statement-breakpoint
CREATE INDEX "auth_recovery_reveal_operations_expires_at_idx" ON "auth_recovery_reveal_operations" USING btree ("expires_at");--> statement-breakpoint
CREATE INDEX "licensing_operation_receipts_status_available_idx" ON "licensing_operation_receipts" USING btree ("status","available_at");--> statement-breakpoint
ALTER TABLE "licensing_operation_receipts" ADD CONSTRAINT "licensing_operation_receipts_schedule_check" CHECK ("licensing_operation_receipts"."status" <> 'queued' or "licensing_operation_receipts"."available_at" > "licensing_operation_receipts"."updated_at");

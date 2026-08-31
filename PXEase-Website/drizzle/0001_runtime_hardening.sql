-- cspell:words btrim ERRCODE plpgsql reparent reparented

ALTER TABLE "release_evidence"
ADD CONSTRAINT "release_evidence_detail_values_check"
CHECK (
  CASE "kind"
    WHEN 'artifact_digest_verified' THEN
      "details"->>'sha256' ~ '^[0-9a-f]{64}$'
    WHEN 'build_provenance_verified' THEN
      "details"->>'provenanceManifestDigest' ~ '^[0-9a-f]{64}$'
    WHEN 'architecture_binding_verified' THEN
      "details"->>'binarySlicesDigest' ~ '^[0-9a-f]{64}$'
    WHEN 'code_signature_verified' THEN
      length(btrim("details"->>'developerIdApplication')) > 0
      AND "details"->>'teamId' ~ '^[A-Z0-9]{10}$'
      AND length(btrim("details"->>'designatedRequirement')) > 0
      AND jsonb_typeof("details"->'hardenedRuntime') = 'boolean'
      AND jsonb_typeof("details"->'secureTimestamp') = 'boolean'
      AND jsonb_typeof("details"->'nestedCodeVerified') = 'boolean'
      AND ("details"->>'hardenedRuntime')::boolean
      AND ("details"->>'secureTimestamp')::boolean
      AND ("details"->>'nestedCodeVerified')::boolean
    WHEN 'notarization_verified' THEN
      length(btrim("details"->>'submissionId')) > 0
      AND "details"->>'logDigest' ~ '^[0-9a-f]{64}$'
      AND "details"->>'ticketDigest' ~ '^[0-9a-f]{64}$'
      AND jsonb_typeof("details"->'stapled') = 'boolean'
      AND ("details"->>'stapled')::boolean
    WHEN 'gatekeeper_verified' THEN
      "details"->>'assessmentType' IN ('execute', 'install')
      AND length(btrim("details"->>'authority')) > 0
    WHEN 'sparkle_update_verified' THEN
      length(btrim("details"->>'sparkleVersion')) > 0
      AND "details"->>'appcastDigest' ~ '^[0-9a-f]{64}$'
      AND length(btrim("details"->>'enclosureEd25519Signature')) > 0
    WHEN 'clean_machine_install_launch_passed' THEN
      length(btrim("details"->>'osVersion')) > 0
      AND "details"->>'architecture' IN ('arm64', 'x86_64')
      AND "details"->>'evidenceDigest' ~ '^[0-9a-f]{64}$'
    WHEN 'malware_scan_passed' THEN
      length(btrim("details"->>'engine')) > 0
      AND length(btrim("details"->>'engineVersion')) > 0
      AND length(btrim("details"->>'definitionsVersion')) > 0
      AND ("details"->>'scannedAt')::timestamptz IS NOT NULL
    ELSE false
  END
);
--> statement-breakpoint

CREATE FUNCTION "ipxease_deny_immutable_change"()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION USING
    ERRCODE = '55000',
    MESSAGE = format('%I is append-only', TG_TABLE_NAME);
END;
$$;
--> statement-breakpoint

CREATE TRIGGER "audit_events_append_only"
BEFORE UPDATE OR DELETE ON "audit_events"
FOR EACH ROW EXECUTE FUNCTION "ipxease_deny_immutable_change"();
--> statement-breakpoint

CREATE TRIGGER "release_state_transitions_append_only"
BEFORE UPDATE OR DELETE ON "release_state_transitions"
FOR EACH ROW EXECUTE FUNCTION "ipxease_deny_immutable_change"();
--> statement-breakpoint

CREATE TRIGGER "release_catalogue_revisions_append_only"
BEFORE UPDATE OR DELETE ON "release_catalogue_revisions"
FOR EACH ROW EXECUTE FUNCTION "ipxease_deny_immutable_change"();
--> statement-breakpoint

CREATE FUNCTION "ipxease_assert_release_publishable"(
  candidate_release_id uuid,
  candidate_manifest_digest text
)
RETURNS void
LANGUAGE plpgsql
AS $$
DECLARE
  candidate_artifact_count integer;
  approval_count integer;
  approval_role_count integer;
  approval_reviewer_count integer;
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM "releases" AS r
    WHERE r."id" = candidate_release_id
      AND r."status" IN ('candidate', 'available')
      AND r."manifest_canonicalization" = 'ipxease.release-manifest.v1+jcs'
      AND r."manifest_digest" = candidate_manifest_digest
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'release identity, state, or manifest digest is not publishable';
  END IF;

  SELECT count(*)
  INTO candidate_artifact_count
  FROM "release_artifacts" AS a
  WHERE a."release_id" = candidate_release_id;

  IF candidate_artifact_count = 0 THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'release has no artifacts';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM "release_artifacts" AS a
    WHERE a."release_id" = candidate_release_id
      AND (
        a."storage_state" <> 'available'
        OR NOT EXISTS (
          SELECT 1
          FROM "release_artifact_architectures" AS architecture
          WHERE architecture."artifact_id" = a."id"
        )
        OR 9 <> (
          SELECT count(DISTINCT evidence."kind")
          FROM "release_evidence" AS evidence
          WHERE evidence."artifact_id" = a."id"
            AND evidence."passed"
        )
        OR EXISTS (
          SELECT 1
          FROM "release_artifact_architectures" AS architecture
          JOIN "releases" AS candidate
            ON candidate."id" = a."release_id"
          WHERE architecture."artifact_id" = a."id"
            AND NOT EXISTS (
              SELECT 1
              FROM "release_evidence" AS clean_evidence
              WHERE clean_evidence."artifact_id" = a."id"
                AND clean_evidence."kind" =
                  'clean_machine_install_launch_passed'
                AND clean_evidence."passed"
                AND clean_evidence."target_architecture" =
                  architecture."architecture"
                AND clean_evidence."target_os_version" =
                  candidate."minimum_macos"
            )
        )
        OR NOT EXISTS (
          SELECT 1
          FROM "release_evidence" AS evidence
          WHERE evidence."artifact_id" = a."id"
            AND evidence."kind" = 'artifact_digest_verified'
            AND evidence."passed"
            AND evidence."details"->>'sha256' = a."sha256"
        )
        OR NOT EXISTS (
          SELECT 1
          FROM "release_evidence" AS evidence
          WHERE evidence."artifact_id" = a."id"
            AND evidence."kind" = 'build_provenance_verified'
            AND evidence."passed"
            AND evidence."details"->>'provenanceManifestDigest' =
              a."provenance_manifest_digest"
        )
      )
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'release artifact evidence is incomplete or inconsistent';
  END IF;

  SELECT
    count(*),
    count(DISTINCT approval."role"),
    count(DISTINCT approval."reviewer_reference")
  INTO approval_count, approval_role_count, approval_reviewer_count
  FROM "release_approvals" AS approval
  WHERE approval."release_id" = candidate_release_id
    AND approval."passed"
    AND approval."approved_manifest_digest" = candidate_manifest_digest;

  IF approval_count <> 2
    OR approval_role_count <> 2
    OR approval_reviewer_count <> 2
  THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'release and security approvals must be distinct and digest-bound';
  END IF;
END;
$$;
--> statement-breakpoint

CREATE FUNCTION "ipxease_validate_catalogue_revision"()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  current_revision bigint;
BEGIN
  SELECT head."revision"
  INTO current_revision
  FROM "release_catalogue_heads" AS head
  WHERE head."channel" = NEW."channel"
  FOR UPDATE;

  IF NEW."revision" <> coalesce(current_revision, 0) + 1 THEN
    RAISE EXCEPTION USING
      ERRCODE = '40001',
      MESSAGE = 'catalogue revision compare-and-set failed';
  END IF;

  IF NEW."reason" = 'publish' THEN
    PERFORM "ipxease_assert_release_publishable"(
      NEW."release_id",
      NEW."manifest_digest"
    );
  ELSIF NOT EXISTS (
    SELECT 1
    FROM "releases" AS target
    WHERE target."id" = NEW."release_id"
      AND target."manifest_digest" = NEW."manifest_digest"
      AND target."status" IN ('available', 'paused')
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'rollback or recall target is not an available release identity';
  END IF;

  RETURN NEW;
END;
$$;
--> statement-breakpoint

CREATE TRIGGER "release_catalogue_revisions_validate"
BEFORE INSERT ON "release_catalogue_revisions"
FOR EACH ROW EXECUTE FUNCTION "ipxease_validate_catalogue_revision"();
--> statement-breakpoint

CREATE FUNCTION "ipxease_guard_catalogue_head"()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF TG_OP = 'INSERT' AND NEW."revision" <> 1 THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'initial catalogue head revision must be one';
  ELSIF TG_OP = 'UPDATE' AND NEW."revision" <> OLD."revision" + 1 THEN
    RAISE EXCEPTION USING
      ERRCODE = '40001',
      MESSAGE = 'catalogue head compare-and-set failed';
  END IF;

  RETURN NEW;
END;
$$;
--> statement-breakpoint

CREATE TRIGGER "release_catalogue_heads_monotonic"
BEFORE INSERT OR UPDATE ON "release_catalogue_heads"
FOR EACH ROW EXECUTE FUNCTION "ipxease_guard_catalogue_head"();
--> statement-breakpoint

REVOKE CREATE ON SCHEMA "public" FROM PUBLIC;
--> statement-breakpoint
REVOKE ALL ON ALL TABLES IN SCHEMA "public" FROM PUBLIC;
--> statement-breakpoint
REVOKE ALL ON ALL SEQUENCES IN SCHEMA "public" FROM PUBLIC;
--> statement-breakpoint

CREATE FUNCTION "ipxease_prevent_membership_reparent"()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW."organization_id" <> OLD."organization_id" THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'organization membership cannot be reparented';
  END IF;
  RETURN NEW;
END;
$$;
--> statement-breakpoint

CREATE TRIGGER "member_prevent_reparent"
BEFORE UPDATE OF "organization_id" ON "member"
FOR EACH ROW EXECUTE FUNCTION "ipxease_prevent_membership_reparent"();
--> statement-breakpoint

CREATE FUNCTION "ipxease_assert_exactly_one_organisation_owner"()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  target_organization_id text;
BEGIN
  IF TG_TABLE_NAME = 'organization' THEN
    target_organization_id := NEW."id";
  ELSIF TG_OP = 'DELETE' THEN
    target_organization_id := OLD."organization_id";
  ELSE
    target_organization_id := NEW."organization_id";
  END IF;

  IF EXISTS (
    SELECT 1
    FROM "organization" AS candidate
    WHERE candidate."id" = target_organization_id
      AND candidate."deletion_state" <> 'deleted'
  ) AND 1 <> (
    SELECT count(*)
    FROM "member" AS candidate_owner
    WHERE candidate_owner."organization_id" = target_organization_id
      AND candidate_owner."role" = 'owner'
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'organization must have exactly one owner';
  END IF;

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$$;
--> statement-breakpoint

CREATE CONSTRAINT TRIGGER "organization_exactly_one_owner"
AFTER INSERT OR UPDATE ON "organization"
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION "ipxease_assert_exactly_one_organisation_owner"();
--> statement-breakpoint

CREATE CONSTRAINT TRIGGER "member_exactly_one_owner"
AFTER INSERT OR UPDATE OR DELETE ON "member"
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION "ipxease_assert_exactly_one_organisation_owner"();

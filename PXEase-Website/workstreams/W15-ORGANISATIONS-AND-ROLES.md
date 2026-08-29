# W15: Organisations and roles

## Copy-ready starter prompt

You own organisation membership, roles, invitations, organisation account subtree, and business authorisation workflows. Work mostly unattended and defend every cross-tenant boundary.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Implement owner/admin/billing/member organisation flows using Better Auth organisation foundations and W05/W07 contracts: active organisation, members, invitations, role changes, billing access, licence/device assignment, ownership transfer and safe organisation deletion boundaries.

### Unique context

Business starts at £749/year with five members/ten active Macs. Roles are server-side permissions, not client UI flags. Owners alone transfer/delete; billing role handles billing but not licence reveal by default; members see only entitled/assigned resources. Licence ownership is user XOR organisation.

### Required reading

Read docs 03, 05–07, 09, 11, 12; W05/W07/W13 outputs; complete Better Auth organisation/security/TOTP skills, OWASP API/web/authorization guidance, Vercel server-auth, accessibility, webapp testing and Postgres security practices.

### Skills/tools/agents/MCPs/internet

All installed skill families in doc 11 are available; read used skills fully. Use synthetic multi-org fixtures, direct API/action tamper tests, browser/a11y tests, DB transaction/race tests, official Better Auth docs, and read-only security reviewers. Neon MCP preview/read-only by default; Paddle sandbox read-only for business projection; no production writes. Additional skills require `project-skill-audit` and an official-first secure lock.

### Version policy and exclusive ownership

Consume frozen Better Auth 1.7.2/contracts/db/UI. Own `src/features/organisations/**` and organisation account subtree assigned by map. Do not edit W13 auth config/schema, W14 general account components, W16 billing adapter, W17 licensing, db migrations/contracts, package/shared config.

### Deliverables

- Organisation create/select/view/update within plan limits.
- Invite/resend/revoke/accept with expiry, generic safe errors and identity binding.
- Owner/admin/billing/member permission checks inside every action/query.
- Role-change safeguards: no admin creating owner; last owner cannot be removed; transfer requires fresh MFA, notification and audit.
- Member removal and licence/device assignment consequences explicit and transactional.
- Business billing/licence links through authorised contracts, no client vendor IDs.
- Responsive member/invitation records, long names, empty/degraded/forbidden states.
- Comprehensive audit events/security notifications.

### Required checks

Full role/action matrix; two unrelated orgs and malicious ID substitution; invitation replay/expiry/email mismatch; last-owner/concurrent role race; fresh-auth/MFA transfer; billing/licence boundary; session active-org switching; 320–desktop/zoom/axe/keyboard/VoiceOver; no cross-tenant RSC/cache/log leak; lint/type/integration/E2E/ASVS evidence.

### Stop conditions

Do not invent granular enterprise roles/SSO/SCIM or change business rights. Stop for unresolved Better Auth organisation schema/role limitation or destructive deletion policy; provide evidence/options. Never use client role as authority.

### Handoff

Report workflows/permissions, matrix/race/tenant evidence, UI states, skills/tools/MCPs, new skill audit, schema/integration requests for W13/W14/W16/W17/W28 and unresolved business-policy decisions.

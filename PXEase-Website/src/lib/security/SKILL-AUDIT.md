# W07 project-skill audit

The `project-skill-audit` skill was run before implementation. It inspected the available project-local skill surface and lock, searched session memory/rollout summaries for recurring IPXEase Website/W07 gaps, and compared the task with the official sources frozen on 29 August 2026.

## Result

No new project skill is justified for W07. This is a one-off foundation workstream and the existing OWASP, Better Auth and Vercel skills already cover the reusable domains. No skill, dependency, MCP, browser script, font, icon, licence source or package was installed or changed. The project-local lock remains untouched.

## Skills read and used in full

- `project-skill-audit`
- `prd-securability-enhancement`
- `security-guidance`
- `api-security-review`
- `web-security-review`
- `sca-audit`
- `secrets-scan`
- `better-auth-security-best-practices`
- `email-and-password-best-practices`
- `two-factor-authentication-best-practices`
- `organization-best-practices`
- `vercel-react-best-practices`, including the server-auth-actions, server-no-shared-module-state and server-serialization rules
- `review-swarm` for the required read-only review; no subagent primitive was available, so its four lenses were applied locally and the material findings were fixed only after the read-only review phase ended

The official OWASP secure-agent-playbook was read from commit `79fea6b9115b55687818f8c4073844ee9ba907a6`, including relevant ASVS v5 chapters. Current official Next.js 16.3.3 CSP/auth/cache documentation and Better Auth 1.7.2 security/session/rate-limit/options documentation were rechecked directly. npm stable tags for Better Auth packages were verified as 1.7.2.

## Recommended updates to existing skills

1. Update the Better Auth security skill to document the 1.7.2 atomic custom limiter shape `consume(key, rule)` and that server-side `auth.api` calls bypass the client limiter. The live rate-limit page states a 60-second default window while the options page states 10 seconds; projects should configure an explicit value rather than encode either implicit default.
2. Repair the installed OWASP security-guidance package so its referenced `data/asvs/**` resources are included locally. The upstream secure-agent source contains them, but the installed project skill surface did not expose that referenced data path.
3. Do not create a W07-specific skill unless later sessions show repeated integration mistakes across multiple website workstreams. Prefer updating the existing security/Better Auth skills to avoid overlap.

These are source-skill maintenance recommendations only. W07 did not edit skills or the lock because that is outside its exclusive ownership.

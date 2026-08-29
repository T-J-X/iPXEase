# Skills, tools, MCPs, and dependencies

## Date and version rule

This inventory was verified against live npm and official sources on **29 August 2026**.

“Latest” means the latest stable release that participates in a supported peer/runtime graph on that date. Foundation must re-run `npm view` before installation and record results. If npm has moved later on the same day, use the newer stable compatible release and update this document. Never solve peer conflicts with `--force` or `--legacy-peer-deps`; pin the newest supported version and document the upstream constraint.

## Runtime/toolchain lock

| Package/tool       |     Version | Note                                                                          |
| ------------------ | ----------: | ----------------------------------------------------------------------------- |
| Node.js            | 24.20.0 LTS | Krypton; production runtime                                                   |
| npm                |      12.0.2 | supported by Node 24.20.0                                                     |
| Next.js            |      16.3.3 | latest stable; App Router                                                     |
| React / React DOM  |      19.2.8 | latest stable                                                                 |
| TypeScript         |       6.0.3 | latest allowed by TypeScript-ESLint 8.68 (`<6.1.0`); TS 7.0.2 is incompatible |
| `@types/node`      |     24.13.3 | newest Node 24 type line; match runtime major                                 |
| `@types/react`     |     19.2.18 | latest stable                                                                 |
| `@types/react-dom` |      19.2.5 | latest stable                                                                 |

## Direct application dependencies

| Package                                |  Version | Purpose                                                                                      |
| -------------------------------------- | -------: | -------------------------------------------------------------------------------------------- |
| `next`                                 |   16.3.3 | web framework                                                                                |
| `react`, `react-dom`                   |   19.2.8 | UI/runtime                                                                                   |
| `tailwindcss`, `@tailwindcss/postcss`  |    4.3.3 | compiled utilities/tokens                                                                    |
| `clsx`                                 |    2.1.1 | small conditional-class helper                                                               |
| `gsap`                                 |   3.15.0 | one coordinated marketing narrative                                                          |
| `@gsap/react`                          |    2.1.2 | scoped lifecycle/cleanup                                                                     |
| `better-auth`                          |    1.7.2 | website identity/session/organisation foundation                                             |
| `@better-auth/passkey`                 |    1.7.2 | WebAuthn passkeys                                                                            |
| `@better-auth/oauth-provider`          |    1.7.2 | future OAuth/OIDC native-client boundary                                                     |
| `drizzle-orm`                          |   0.45.2 | typed PostgreSQL queries/schema                                                              |
| `postgres`                             |    3.4.9 | PostgreSQL driver                                                                            |
| `@neondatabase/serverless`             |    1.1.0 | only if selected adapter/runtime path requires it; do not keep both drivers without evidence |
| `@paddle/paddle-js`                    |    1.6.5 | Paddle Checkout client                                                                       |
| `@paddle/paddle-node-sdk`              |   3.10.0 | server-side Paddle API/signature helpers                                                     |
| `zod`                                  |    4.5.2 | boundary/env/content validation                                                              |
| `@t3-oss/env-nextjs`                   |  0.13.11 | typed environment validation                                                                 |
| `@phosphor-icons/react`                |   2.1.10 | utility icons only                                                                           |
| `@fontsource-variable/instrument-sans` |    5.3.0 | open-source type fallback                                                                    |
| `@fontsource-variable/geist-mono`      |    5.3.0 | telemetry type fallback only                                                                 |
| `resend`                               |   6.25.0 | transactional email API                                                                      |
| `@react-email/components`              |   1.0.12 | email components                                                                             |
| `@react-email/render`                  |    2.1.0 | email rendering/testing                                                                      |
| `qrcode.react`                         |    4.2.0 | TOTP enrolment QR, with accessible text secret                                               |
| `@aws-sdk/client-s3`                   | 3.1121.0 | S3-compatible artifact operations                                                            |
| `@aws-sdk/s3-request-presigner`        | 3.1121.0 | short-lived authorised download links                                                        |
| `@next/mdx`                            |   16.3.3 | reviewed release-note MDX                                                                    |
| `@mdx-js/react`, `@mdx-js/loader`      |    3.1.1 | MDX integration                                                                              |
| `@vercel/analytics`                    |    2.0.1 | optional privacy-reviewed public analytics                                                   |
| `@vercel/speed-insights`               |    2.0.0 | field performance data                                                                       |
| `@sentry/nextjs`                       |  10.72.0 | scrubbed error monitoring                                                                    |
| `sharp`                                |   0.35.4 | production image processing                                                                  |

Keygen has no approved official Node package in this plan. Use native `fetch`, Zod schemas, timeouts, idempotency, and signature verification behind `LicensingGateway`; do not install an unofficial SDK merely for convenience.

## Direct development dependencies

| Package                         |         Version | Purpose                                                                     |
| ------------------------------- | --------------: | --------------------------------------------------------------------------- |
| `eslint`, `eslint-config-next`  | 10.9.1 / 16.3.3 | code lint                                                                   |
| `typescript-eslint`             |          8.68.0 | TypeScript ESLint tooling                                                   |
| `prettier`                      |           3.9.6 | formatting                                                                  |
| `prettier-plugin-tailwindcss`   |           0.8.1 | deterministic utility ordering                                              |
| `drizzle-kit`                   |         0.31.10 | migrations/schema tooling                                                   |
| `@better-auth/cli`              |          1.4.21 | official auth schema/tooling; verify compatibility with BA 1.7.2 before use |
| `tsx`                           |         4.23.12 | typed local scripts                                                         |
| `vitest`, `@vitest/coverage-v8` |          4.1.11 | unit/integration tests/coverage                                             |
| `@testing-library/react`        |          16.3.3 | component interaction tests                                                 |
| `@testing-library/jest-dom`     |           7.0.1 | DOM assertions                                                              |
| `jsdom`                         |          30.0.1 | test DOM                                                                    |
| `@playwright/test`              |          1.62.1 | browser/E2E/visual tests                                                    |
| `@axe-core/playwright`          |          4.13.0 | automated accessibility signal                                              |
| `msw`                           |          2.15.0 | typed network/vendor test doubles                                           |
| `@faker-js/faker`               |          10.6.0 | synthetic fixtures                                                          |
| `@lhci/cli`                     |          0.15.1 | Lighthouse budgets                                                          |
| `@next/bundle-analyzer`         |          16.3.3 | route bundle inspection                                                     |
| `markdownlint-cli2`             |          0.23.2 | plan/content Markdown checks                                                |
| `cspell`                        |          10.1.1 | spelling/terminology                                                        |
| `knip`                          |          6.33.0 | unused dependency/export checks                                             |
| `@cyclonedx/cyclonedx-npm`      |           6.0.1 | SBOM                                                                        |
| `react-email`                   |           6.9.3 | email preview/build tooling                                                 |

Do not install both Phosphor and Lucide, both GSAP and Motion, a component kit, a form library, Redux/Zustand, a CMS, a queue vendor, or Docker unless a measured need and ADR justify the additional surface.

## Installation ownership

Only workstream W01 may create/edit `package.json`, `package-lock.json`, Node/npm version files, ESLint/Prettier/TypeScript/Next/Tailwind configuration, and baseline scripts in the first implementation wave. It installs one coherent graph and runs `npm ls` plus all smoke gates. Later workers record a requested dependency in their handoff; the integrator alone changes shared package files.

## Installed project skills

Forty-two web-specific external skills were installed project-locally from official/maintainer repositories and locked by content hash in `../../skills-lock.json`.

### Design, React, and writing

- `frontend-design`
- `web-design-guidelines`
- `vercel-react-best-practices`
- `vercel-composition-patterns`
- `vercel-react-view-transitions` (research only while React API is Canary)
- `react-component-performance`
- `writing-guidelines`

### Motion

- `gsap-core`
- `gsap-react`
- `gsap-scrolltrigger`
- `gsap-performance`

### Web quality

- `accessibility`
- `best-practices`
- `core-web-vitals`
- `performance`
- `seo`
- `web-quality-audit`
- `webapp-testing`

### Identity

- `better-auth-best-practices`
- `better-auth-security-best-practices`
- `email-and-password-best-practices`
- `two-factor-authentication-best-practices`
- `organization-best-practices`

### Data

- `neon`
- `neon-postgres`
- `neon-postgres-branches`
- `postgres-best-practices`

### Paddle

- `paddle-catalog-setup`
- `paddle-pricing-pages`
- `paddle-checkout-web`
- `paddle-webhooks`
- `paddle-subscription-sync`
- `paddle-subscription-update`
- `paddle-subscription-cancel`
- `paddle-billing-history`
- `paddle-customer-portal`
- `paddle-sandbox-testing`

### OWASP security

- `prd-securability-enhancement`
- `security-guidance`
- `api-security-review`
- `web-security-review`
- `sca-audit`
- `secrets-scan`

### Local collaboration/review skills available in this repository

- `project-skill-audit`
- `agent-collaboration`
- `orchestrate-batch-refactor`
- `review-swarm`
- `review-and-simplify-changes`

Each chat must read the complete `SKILL.md` for every skill it uses before taking task action. It should select the smallest relevant set, not invoke all skills performatively.

## Additional-skill policy for unattended chats

A worker may add a missing skill when it materially improves its owned task:

1. search official/maintainer sources first;
2. use `project-skill-audit` before installation;
3. inspect the complete skill, licence, scripts, dependencies, and risk;
4. install project-locally and update `skills-lock.json` only if accepted;
5. never run an opaque curl-to-shell installer, anonymous template skill, or unrelated SaaS boilerplate;
6. document source, reason, audit result, files changed, and version/hash in the handoff;
7. do not change a product/vendor decision solely because a skill prefers its author’s service.

## Official MCP plan

MCPs are development tools, never production runtime dependencies. Configure only with owner-provided authentication and least privilege.

| MCP            | Official endpoint/package                             | Default mode                                                                          |
| -------------- | ----------------------------------------------------- | ------------------------------------------------------------------------------------- |
| Vercel         | `https://mcp.vercel.com`                              | OAuth, project-scoped; preview/read first                                             |
| Neon           | `https://mcp.neon.tech/mcp?readonly=true&projectId=…` | hosted, read-only and project-scoped until a migration task is approved               |
| GitHub         | `https://api.githubcopilot.com/mcp/`                  | OAuth/PAT with repository-only permissions                                            |
| Sentry         | `https://mcp.sentry.dev/mcp/{org}/{project}`          | OAuth, exact project scope                                                            |
| Figma Dev Mode | official Figma Dev Mode MCP server                    | read design/assets; no publish without owner approval                                 |
| Paddle         | `npx -y @paddle/paddle-mcp@0.1.6`                     | sandbox + `PADDLE_MCP_TOOLS=non-destructive`; production writes prohibited unattended |

Neon’s old local stdio package is deprecated; use the hosted MCP. No official Keygen MCP was selected: use official docs/API and sandbox. Secrets stay in the MCP host’s secure configuration, never Markdown, shell history, screenshots, or repository files.

## Tools and internet authority for each starter prompt

Workers may use:

- filesystem search/read/edit within ownership (`rg`, `rg --files`, `apply_patch`);
- non-destructive Git inspection and a dedicated branch/worktree;
- terminal commands, package metadata queries, official CLIs, tests, and formatters;
- internet access for current official documentation, changelogs, standards, package peer/engine metadata, and compatibility research;
- Playwright/browser/device services for visual and interaction verification;
- image generation for moodboard exploration only, subject to the media policy;
- available MCPs under the least-privilege rules above;
- read-only subagents/reviewers for independent research or review when supported.

Workers may not create unrelated user-visible tasks, write to production vendors, buy services, publish deployments, change legal/pricing decisions, expose secrets, or edit outside owned paths without explicit authority. Missing credentials use fakes/sandbox and become a precise blocker, not a reason to stop all local work.

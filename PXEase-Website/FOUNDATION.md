# IPXEase website foundation

W01 owns the first shared runtime and package baseline. Feature workstreams must not edit the files listed under the freeze below; dependency or configuration changes are requests for the integrator.

## Exact toolchain

- Node.js 26.8.1
- npm 12.0.2
- Next.js 16.3.3
- React and React DOM 19.2.8
- Tailwind CSS 4.3.3
- TypeScript 7.0.2
- Oxlint 1.80.0 with oxlint-tsgolint 7.0.2001
- Better Auth and Auth CLI 1.7.2
- React Email 6.9.3

Node 26.8.1 is the owner-selected stable Current release rather than the earlier P0 LTS assumption. Use `.nvmrc` or `.node-version`, install npm 12.0.2, and verify both versions before installing:

```sh
node --version
npm --version
npm ci
npm ls --all
```

The install rejects any other Node/npm version. Do not use force, legacy peer resolution, prereleases, or floating dependency ranges.

The official Node 26.8.1 Darwin arm64 archive used for Phase A matched SHA-256 `6e577fd0d9db776db82306629e441a9dace416702622aebdd171c9dfaa41f4d2`. A disposable plain npm 12.0.2 install resolved TypeScript 7.0.2, oxlint 1.80.0, and oxlint-tsgolint 7.0.2001 without force, legacy peer resolution, prereleases, or overrides. Clean and deliberately failing fixtures proved type-aware promise rules plus React/hooks, JSX accessibility, import, Vitest, and Next.js plugin coverage before repository installation.

## Local fake mode

Copy `.env.example` to a local ignored environment file only when configuration is needed. Blank vendor configuration is valid because `IPXEASE_VENDOR_MODE` defaults to `fake`. The foundation smoke route is unavailable unless `IPXEASE_ENABLE_FOUNDATION_SMOKE=true`; it exists only for W01 verification and is marked `noindex`.

Authentication uses `IPXEASE_DEPLOYMENT_ENVIRONMENT` with exactly `test`, `sandbox`, or `production` when that feature is enabled. Account cookies use the `__Host-ipxease.*` namespace: they are Secure, host-only, use `Path=/`, and must not set a `Domain` attribute. The existing `https://pxease.com` origin remains frozen infrastructure only; it is not the product name and must not be replaced with an invented domain before a controlled domain decision. DNS resolution was unavailable during the 29 August 2026 planning freeze, so this baseline makes no live-origin or link-health claim.

## Stable command contract

| Gate                     | Command                    |
| ------------------------ | -------------------------- |
| Format                   | `npm run format:check`     |
| Markdown                 | `npm run lint:markdown`    |
| Spelling                 | `npm run lint:spelling`    |
| Code and type-aware lint | `npm run lint`             |
| Strict TypeScript        | `npm run typecheck`        |
| Unit                     | `npm run test:unit`        |
| Integration              | `npm run test:integration` |
| Contract                 | `npm run test:contract`    |
| Coverage                 | `npm run test:coverage`    |
| Production build         | `npm run build`            |
| Browser E2E              | `npm run test:e2e`         |
| Automated accessibility  | `npm run test:axe`         |
| Lighthouse               | `npm run test:lighthouse`  |
| Dependency audit         | `npm run security:sca`     |
| Secret scan              | `npm run security:secrets` |
| CycloneDX SBOM           | `npm run security:sbom`    |

W06 owns the referenced Playwright, Vitest expansion, Lighthouse, quality, and workflow files under `tests/foundation/config/**`, `scripts/quality/**`, and `.github/**`. Those integration suites remain pending until the W06 baseline is merged; W01's private checks are `test:foundation` and `test:browser:foundation`.

Markdownlint rule MD033 remains enabled for MDX. W03 may use an immediately adjacent `markdownlint-disable-next-line MD033` only for its reviewed `ReleaseCallout`, `EvidenceList`, and `KnownLimitations` component tags; the shared policy does not broadly disable the rule or allow arbitrary inline HTML.

React Email preview and static export are intentionally non-sending: `npm run email:dev` and `npm run email:export`. Exported HTML goes to ignored `.artifacts/emails`.

Normal production builds use Next.js 16's default Turbopack compiler. `npm run bundle:analyze` deliberately selects Next's documented `--webpack` build mode because the pinned `@next/bundle-analyzer` integration does not emit reports from Turbopack builds.

Project-owned Next.js launch wrappers set `NEXT_TELEMETRY_DISABLED=1` for development, production builds, serving, browser smoke, and bundle analysis. This avoids relying on mutable user-level CLI state.

W05 owns the canonical database command implementations. The shared `db:migrate` and `db:seed:synthetic` scripts point to its producer paths and remain pending until that baseline is integrated. Synthetic seeding requires `IPXEASE_DATA_CLASSIFICATION=synthetic-only` and must fail closed otherwise.

## Dependency corrections from P0

- `oxlint` and `oxlint-tsgolint` replace ESLint, eslint-config-next, typescript-eslint, and the direct TypeScript-ESLint parser/plugin path. Native React/hooks, JSX accessibility, import, Vitest, TypeScript, and Next.js rules are enabled. Oxlint has no native `import/no-unresolved`; strict `tsc --noEmit` and `next build` are mandatory compensating resolver checks.
- Next.js generates side-effect imports in `next-env.d.ts` to register route declarations. Only that exact generated file is exempt from `import/no-unassigned-import`; application source remains covered.
- `auth` 1.7.2 replaces the deprecated `@better-auth/cli` 1.4.21 package and exactly matches Better Auth 1.7.2.
- `react-email` 6.9.3 replaces the deprecated `@react-email/components` package and is a production dependency because it exports the component and render surface.
- `server-only` 0.0.1 is the canonical MIT React/Next boundary marker. Server environment configuration imports it directly so accidental client imports fail at build time.
- `postgres` is the sole PostgreSQL runtime driver. The conditional Neon serverless driver is omitted to prevent duplicate pools and adapter paths.
- Exact security overrides lift Lighthouse CI onto Lighthouse 13.4.1 and compatible current proxy-agent 8.0.2 plus patched `tmp`/`uuid` releases, and consolidate build tooling on safe esbuild 0.28.2. These paths are verified by audit plus CLI smoke checks.

npm 12 blocks dependency lifecycle scripts by default. The reviewed esbuild 0.28.2 verification script is pinned as allowed; Sentry CLI downloading, optional fsevents compilation, libxmljs2 compilation, and MSW's informational postinstall remain explicitly denied.

npm 12.0.2's native `npm sbom` command generates the reproducible CycloneDX artifact from `package-lock.json`. The foundation wrapper validates the format, component graph, and npm tool identity before removing only random serial/time fields and writing `.artifacts/sbom.cdx.json`. Full `npm ls --all` remains a separate required gate.

## Reserved integration seams

- W02's `src/components/brand/ART-DIRECTION-ADR.md` remains the canonical art-direction ADR; integration must not create a duplicate shared-doc copy.
- After W04 is integrated, `src/app/globals.css` imports `../styles/index.css` once immediately after Tailwind. The reserved non-production route is `/component-catalogue` at `src/app/component-catalogue/page.tsx`, with a direct `ComponentCatalogue` import from `@/components/ui/catalogue/ComponentCatalogue` and a production fail-closed guard. No Phase A fixture stands in for either producer.
- W05 owns the implementations behind `db:migrate` and `db:seed:synthetic`; the exact package names are reserved now and remain integration-pending.

## Shared-file freeze

Downstream workstreams must treat these paths as frozen until integration: `package.json`, `package-lock.json`, `.nvmrc`, `.node-version`, `.npmrc`, `.env.example`, `.cspell.json`, `next.config.mjs`, `tsconfig.json`, `.oxlintrc.json`, Prettier/PostCSS configuration, `FOUNDATION.md`, `src/app/layout.tsx`, `src/app/globals.css`, `src/env.ts`, and `scripts/foundation/**`.

## Phase A verification ledger

The 29 August 2026 baseline completed an exact npm 12.0.2 clean install and full dependency tree validation with no peer bypasses. Format, Markdown, spelling, type-aware Oxlint, strict TypeScript, the three-test foundation/unit smoke, production build, bundle assertion, source/build secret scans, npm high-severity audit, and lockfile-backed CycloneDX generation passed. The production manifest contains only Next's framework not-found route and the environment-gated `/foundation-smoke`; no W08-owned root page exists. The private browser smoke returned 200 without horizontal overflow at 320px and 1440px, and an unknown route returned the framework-default 404. The production JavaScript set contained no GSAP code.

W06-owned E2E, axe, Lighthouse, and expanded test configuration; W05-owned database command implementations; W04's stylesheet/catalogue wiring; and vendor-backed feature checks remain integration-pending rather than recorded as Phase A passes.

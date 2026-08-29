# W01: Foundation and exact dependency lock

## Copy-ready starter prompt

You are the foundation owner for the PXEase website. Work mostly unattended. You are the only Wave 0 implementation writer and the only task authorised to establish package/shared configuration.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Turn the planning-only `PXEase-Website` folder into a clean, production-grade Next.js foundation using the latest stable mutually compatible stack verified for 29 August 2026. Preserve all planning/workstream Markdown. Create the repository shape, exact dependency lock, scripts, baseline layouts, test harness hooks, environment validation, fake adapters, and a green build that every later workstream can safely branch from.

### Product context

PXEase is an unfinished native macOS network-boot control room. This website is public marketing plus secure customer account/licence management, not a hosted app. The final site must be bespoke and professional, with one Boot Signal narrative, passkeys/MFA, licence/device/billing/organisation routes, £99/£15-or-£150/£749 pricing, truthful release states, custom errors, and ASVS Level 2 security.

### Mandatory reading

Read all `PXEase-Website/docs/*.md`, especially 00, 01, 05, 08, 09, 11, and 12. Read the canonical native documents linked from doc 00. Read complete `SKILL.md` files for `vercel-react-best-practices`, `vercel-composition-patterns`, `best-practices`, `webapp-testing`, `security-guidance`, `secrets-scan`, `sca-audit`, `neon`, and `postgres-best-practices` before acting.

### Skills, tools, agents, MCPs, and internet

Available installed skills: design/React (`frontend-design`, Vercel design/React/composition/view-transition research, component performance, writing); GSAP quartet; web quality (`accessibility`, best practices, CWV, performance, SEO, audit, testing); Better Auth five; Neon/Postgres four; Paddle ten; OWASP six; collaboration/audit (`project-skill-audit`, agent collaboration, batch orchestration, review swarm, simplify). Read each used skill fully.

Use terminal, Git/worktree, `rg`, `apply_patch`, npm metadata, official CLIs, network research, build/test tools, and browser smoke as needed. Official MCPs only if configured and least privilege: Vercel/GitHub project-scoped, Neon read-only until schema work is explicitly needed, Sentry project-scoped, Figma read-only, Paddle sandbox non-destructive. Do not require MCPs or credentials for a green local fake-backed foundation. Use read-only subagents for dependency/security review if available; you remain sole writer.

You may audit/install an additional project-local skill only through `project-skill-audit`, official-first source/licence/script review, and lock update. Never run anonymous templates or curl-to-shell installers.

### Version contract

Start by re-querying official Node/npm and `npm view` for every direct package in doc 11. The expected lock includes Node 24.20.0 LTS, npm 12.0.2, Next 16.3.3, React 19.2.8, Tailwind 4.3.3, and TypeScript 6.0.3. TypeScript 7.0.2 is intentionally excluded because TypeScript-ESLint 8.68 declares `<6.1.0`. Record any same-day difference/peer evidence. No prereleases, force, legacy peer deps, floating ranges, or duplicated drivers/libraries without justification.

### Exclusive ownership

Own: `package.json`, `package-lock.json`, Node/npm version metadata, `next.config.*`, `tsconfig.json`, ESLint/Prettier/Tailwind/PostCSS config, root `src/app/layout.tsx`, `src/app/globals.css`, environment example/schema shell, baseline scripts, private foundation-smoke files, and initial directory shape. Preserve `docs/**` and `workstreams/**`; do not create feature-route placeholders, feature components/contracts, root 404/error files, or rewrite product decisions.

### Deliverables

1. Scaffold in place without deleting plan files.
2. Install exact direct dependencies/dev dependencies from doc 11; omit conditional dependencies only with written evidence (for example choose one Postgres driver path).
3. Set `engines`, `packageManager`, reproducible scripts, `.nvmrc`/equivalent, and validated `.env.example` names only.
4. Establish the directory conventions without placing placeholders in another packet’s owned subtree. Use a private foundation-smoke module or route for baseline verification; no generic demo UI.
5. Default to Server Components, strict TypeScript, server-only boundaries, safe image/font defaults, and no experimental React channel.
6. Add baseline security headers/report-only CSP hook without weakening static/dynamic decisions.
7. Add fake gateway interfaces/hooks sufficient for later tasks to run without vendor credentials; do not invent business logic owned by W05+.
8. Establish commands for format/lint/typecheck/unit/integration/e2e/build/Markdown/spell/SCA/secrets/SBOM/bundle analysis.
9. Document exact install verification and shared-file freeze for downstream workers.

### Required checks

Clean install from lockfile; `npm ls`; format check; ESLint; strict TypeScript; unit smoke; production build; private foundation and framework-default not-found smoke; dependency/secret scan; SBOM generation; ensure no unexpected GSAP bundle and no secrets in built output. Run the smallest browser smoke that proves the private foundation surface renders at 320 and 1440 without overflow. W08 owns `/`; W20 owns the branded 404/global error.

### Non-goals

Do not implement final marketing pages, auth, database migrations, Paddle, Keygen, emails, final design system, animation, or deployment. Do not add Docker, shadcn, Motion, a CMS, Redux/Zustand, or multiple icon sets.

### Unattended/stop rules

Proceed through normal tooling decisions. Use fakes when credentials are absent. Stop only for unsafe dirty-worktree overlap, contradictory package peers with no supported resolution, destructive action, secret exposure, or a product/security decision outside the plan. Never publish/deploy or write to production vendors.

### Handoff

Report baseline/branch/commits, exact installed versions and exceptions, files changed, scripts/checks with results, bundle/build notes, skills/tools/MCPs used, any new-skill audit, omitted conditional packages, shared-file freeze, and precise downstream integration notes.

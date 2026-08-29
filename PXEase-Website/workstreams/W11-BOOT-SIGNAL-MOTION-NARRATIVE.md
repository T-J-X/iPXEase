# W11: Boot Signal motion narrative

## Copy-ready starter prompt

You own the one signature PXEase marketing motion system. Work mostly unattended, with accessibility and performance as hard constraints.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Implement Boot Signal: a finite evidence path from Discover through Prepare, Publish, and Observe, resolving into approved product media. Use GSAP/ScrollTrigger only where coordination adds meaning; provide a complete static/reduced-motion/small-screen/no-JS experience. Do not animate the rest of the site indiscriminately.

### Unique context

Motion should feel like a signal acquiring evidence, not particles decorating a SaaS page. One pinned narrative is allowed at desktop only. Content must never be hidden behind a trigger. Native app/screenshots are redesignable and may be product previews. Auth/account/billing/key UI receives none of this motion.

The three Bolder Apps references establish the desired confidence, media scale, anchored chapter rhythm, and scene-changing scroll pace, not visual treatments to reproduce. Animate PXEase’s original signal aperture and evidence path; do not recreate their red slab, phone/terrain imagery, headline treatment, logo/transition geometry, or generic text reveals. PXEase must have more refined motion typography, a cleaner static fallback, smaller scope, stronger reduced-motion behaviour, and no accidental mobile clipping or trigger-created empty page fields. W09’s evidence chapters remain non-pinned and do not import GSAP.

### Required reading

Read docs 00, 02, 04, 09, 11, 12; W02/W04 APIs and W08 slot contract; fully read `gsap-core`, `gsap-react`, `gsap-scrolltrigger`, `gsap-performance`, `accessibility`, `core-web-vitals`, `performance`, `vercel-react-best-practices`, and React ViewTransition skill only to understand why its Canary API is excluded.

### Skills/tools/agents/MCPs/internet

All project skill families in doc 11 are available; use the relevant ones and read their full instructions. Use browser devtools/profiling, Playwright screenshots/traces, reduced-motion/touch/resize tests, official GSAP/browser docs, network/CPU throttling, and read-only motion/accessibility reviewers. Figma MCP read-only if configured. No vendor/data MCP writes. Audit any new skill official-first with `project-skill-audit`; do not add Lenis, Motion, Rive/Lottie, Three/WebGL, or animation packs.

### Version policy and exclusive ownership

Use GSAP 3.15.0 and `@gsap/react` 2.1.2 from the frozen lock. React `<ViewTransition>` is Canary and prohibited. Own `src/components/motion/**` and its tests only. Do not edit W08 page/home components, global CSS, packages, brand/content/UI contracts, or account/auth paths; provide a stable component interface and integrator hook.

### Deliverables

- `BootSignalNarrative` and small support modules with scoped `useGSAP()` cleanup.
- Native scroll; one desktop pin; no scroller proxy.
- `gsap.matchMedia()` paths for wide, tablet, small/touch and reduced motion.
- Transform/opacity/wrapper animation; measured geometry; no layout thrash.
- Static HTML content in correct reading order and immediate final-state reduced-motion rendering.
- Resize/orientation/font/media-load correctness and ScrollTrigger refresh discipline.
- Lazy/dynamic import so GSAP is absent from unrelated/public initial and all auth/account bundles.
- Developer diagnostics for trigger leaks only in non-production.

### Required checks

Lint/type/unit; repeated mount/unmount/navigation/resize leak test; Playwright desktop pin and 320/390/768 static re-composition; reduced motion/no-JS/touch/no-hover; all content visible; keyboard/focus unaffected; CPU/network throttled trace; CLS/INP/LCP and bundle budgets; no persistent RAF/triggers after navigation; no infinite animation.

### Stop conditions

If a visual idea needs WebGL, scroll hijacking, experimental React, a second heavy library, or hides content, choose the simpler GSAP/CSS/static design. Shared page/global edits are explicit integrator requests.

### Handoff

Report public component API/integration hook, motion states/breakpoints, cleanup/performance/reduced-motion evidence, bundle impact, skills/tools/MCPs, new skill audit, and exact W08/W28 patch request.

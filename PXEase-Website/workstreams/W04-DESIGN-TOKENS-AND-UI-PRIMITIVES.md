# W04: Design tokens and UI primitives

## Copy-ready starter prompt

You own the PXEase website’s first-party design tokens and accessible UI primitives. Work mostly unattended within the frozen brand/content contracts.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Build the durable visual/interaction substrate that lets downstream page workers create one coherent, unusual, responsive site without copying a component kit. Encode semantic colour/type/spacing/layout/motion and high-quality account/marketing primitives with complete states and accessibility.

### Unique context

PXEase should read as a calm technical “Boot Signal” editorial/control-room experience: graphite/navy, restrained cyan/indigo at signal edges, evidence labels, asymmetric composition, and no AI-template signs. It must surpass the Bolder Apps references with more modern typography, more refined section geometry, less repetitive card use, stronger compact line breaking, and a complete static fallback. Account/auth UI is calmer than marketing. Native screenshots will change; components must not hard-wire today’s app geometry.

### Required reading

Read docs 00, 02, 04, 05, 09, 11, 12; W02/W03 outputs; native design system; complete `frontend-design`, `web-design-guidelines` (fetch current rules), `accessibility`, `core-web-vitals`, `performance`, `vercel-composition-patterns`, `vercel-react-best-practices`, `react-component-performance`, and `writing-guidelines` skills.

### Skills/tools/agents/MCPs/internet

All installed skill families in doc 11 are available: design/React/writing, GSAP, web quality, Better Auth, data, Paddle, OWASP, collaboration. Read each used skill fully. Use browser/component tests, contrast/forced-colour/reduced-motion checks, Playwright screenshots, bundle inspection, official accessibility/browser research, and image inspection. Figma MCP may be read-only; GitHub project-scoped. No vendor/data MCP writes are needed. A read-only accessibility/design reviewer may assist; you remain sole writer.

If another skill is needed, run `project-skill-audit`, official-first licence/script review, install project-locally and lock it. Do not install shadcn, a styled UI kit, theme/template skill, Motion, another icon family, or a state library.

### Version policy

Use the W01 lock exactly: Tailwind 4.3.3, React 19.2.8, Phosphor 2.1.10, Instrument Sans/Geist Mono fallbacks 5.3.0. Do not edit package files or enable React Canary/ViewTransition. CSS/native browser features must progressively enhance.

### Exclusive ownership

Own `src/styles/**`, `src/components/ui/**`, and the non-production component-catalog route assigned by W01. Do not edit root `globals.css` except through an integrator patch request, marketing/auth/account feature components, content/contracts/db/package files, or W02 brand assets.

### Deliverables

- Primitive/semantic/component/mode token files for dark/light/increased contrast/reduced transparency/reduced motion.
- Layout primitives and responsive container/grid/stack/cluster.
- Semantic type roles and bounded fluid tokens for display/title/heading/deck/body/label/telemetry/data, with reviewed compact/tablet/desktop line-break hooks, optical weight/leading/tracking, font-failure metrics, and no arbitrary page-level type values.
- Layout contracts for signal aperture, short-answer slab, operational ledger, evidence chapter, control-boundary matrix, requirements transcript, and release CTA. These are composable structures rather than seven identical styled containers.
- Explicit button/link/icon-button variants without boolean-prop proliferation.
- Form primitives: field, password/code, checkbox/radio/select, hint/error/summary, pending state, autofill-friendly behaviour.
- Notice/status/evidence/progress/skeleton/divider/table-to-record responsive primitives.
- Accessible dialog/popover/menu/tooltip only where native controls are insufficient.
- Sensitive presentation primitives: `MaskedSecret`, `FreshAuthGate` shell, and destructive confirmation shell, without business logic.
- Component catalogue demonstrating every state, real long/technical text, typography rags/numerals/punctuation, font failure, 30% expansion, 320/768/wide, light/dark/high contrast/reduced motion.
- Typed API/docs/tests that discourage one-off page styling.

### Required checks

Lint/type/unit; Playwright component/catalogue screenshots at required widths/modes; axe; keyboard/focus/dialog restoration; VoiceOver spot evidence if available; contrast measurements; 200/400% zoom/reflow; forced colours; long/expanded text; no horizontal overflow; bundle/CSS/font budgets; no GSAP or vendor SDK in primitives.

### Stop conditions

Use open-source fonts unless an owner-approved licence already exists. Do not change the brand palette/wordmark or add dependencies yourself; request a precise integrator patch if a headless primitive is demonstrably necessary.

### Handoff

Report token/component APIs, states and responsive behaviour, test evidence, accessibility gaps, bundle impact, skills/tools/MCPs, new-skill/dependency request, and integration examples for all Wave 2 workers.

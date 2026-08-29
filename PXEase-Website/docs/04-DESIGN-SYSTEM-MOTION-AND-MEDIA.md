# Design system, motion, and media

## Implementation philosophy

Build a first-party PXEase system from semantic tokens and accessible primitives. Tailwind is a compilation tool, not the visual language. Do not import a pre-styled component kit or copy a public SaaS starter.

Use native HTML controls where they are sufficient. Add a headless primitive only when it solves a tested interaction/a11y problem. Components favour explicit variants and composition over boolean-prop combinations.

## Token layers

1. **Primitive:** colour ramps, spacing, font axes, radii, duration, easing, shadows.
2. **Semantic:** page, surface, text, border, focus, signal, success, warning, danger.
3. **Component:** button, navigation, field, notice, evidence row, pricing selector, licence card.
4. **Mode:** dark, light, increased contrast, reduced transparency, reduced motion.

Do not consume primitive colours directly in page components. Semantic tokens make later brand/native redesign work possible without rewriting every route.

## Layout system

- Fluid page gutter: `clamp(16px, 3vw, 40px)` with deliberate exceptions.
- Reading width: 58–72 characters.
- Main editorial grid: 12 columns above 1024 px, 6 at tablet, 1–4 at small widths.
- Maximum content canvas: approximately 1440 px; text/media have narrower local bounds.
- Spacing uses a restrained 4/8/12/16/24/32/48/64/96 scale.
- Radii communicate hierarchy: 6–8 px controls, 10–12 px groups, 16–20 px major media. Capsules are reserved for status and compact toggles.
- Borders and surface contrast carry structure; shadow is limited to true elevation.
- Display-scale hero type may crop only through an explicit art-directed wrapper with per-breakpoint acceptance snapshots. The complete phrase and CTA remain available in the same first viewport; 320 px, text expansion, and 200–400% reflow never inherit a desktop crop.
- The optional signal-aperture field is built from first-party PXEase geometry and semantic tokens. It has a static CSS/SVG form before any GSAP enhancement and cannot duplicate the Bolder Apps red slab treatment.

## Typography implementation

- Publish semantic roles for `display`, `title`, `heading`, `deck`, `body`, `label`, `telemetry`, and `data`; page code never chooses arbitrary font sizes or weights.
- Use fluid tokens with bounded `clamp()` values and tuned line-height/tracking at each role. Key display compositions also receive reviewed line-break variants for compact, tablet, desktop, and ultrawide layouts.
- Prefer optical hierarchy over brute weight. The system must demonstrate a refined regular/medium/semibold rhythm before allowing a heavy display cut.
- Marketing body copy is tested at 17–20 px equivalent, 1.45–1.65 line height, and 58–72 character measure. Muted copy still passes contrast and never resembles disabled text.
- Mono is reserved for evidence, protocol, version, route, interface, key-mask, and data labels. It does not become the default “technical” decoration.
- Font loading uses self-hosted licensed/subset WOFF2, metric-compatible fallbacks, `font-display` chosen from measured behaviour, and route-aware preloading. No runtime webfont loader.
- The component catalogue includes paragraph rags, heading wraps, numerals, punctuation, long URLs/hashes, 30% expansion, 200/400% reflow, and font-failure snapshots.

## Marketing section grammar

Named compositions prevent a refined site from collapsing into repeated cards:

- `SignalAperture`: first-viewport statement, release truth, route geometry, and product frame;
- `ShortAnswerSlab`: one concise technical answer with an evidence/source hook;
- `OperationalLedger`: numbered stages with input, authority, evidence, blocked state, and next action;
- `EvidenceChapter`: anchored copy plus useful-scale verified media/preview and topology field;
- `ControlBoundaryMatrix`: product/router/user ownership without a generic pricing-table look;
- `RequirementsTranscript`: support/qualification facts with status and evidence;
- `ReleaseCTA`: release-state-aware next step, never a generic sales banner.

These are layout contracts, not one pre-styled component forced onto every route. Consecutive sections should differ because the information mode changes. Borders, rhythm, typography, field colour, and evidence geometry establish hierarchy before cards, glows, gradients, or shadows.

## Core component inventory

### Foundation

- `Button` with explicit `PrimaryButton`, `SecondaryButton`, `QuietButton`, `DangerButton` compositions.
- `LinkButton`, `IconButton`, `CopyButton`.
- `Field`, `PasswordField`, `CodeField`, `Checkbox`, `RadioGroup`, `Select`.
- `Dialog`, `Popover`, `Menu`, `Tooltip` only where native primitives are insufficient.
- `Notice`, `InlineError`, `StatusLabel`, `ProgressState`, `Skeleton`.
- `Container`, `Section`, `Stack`, `Cluster`, `Grid`, `Divider`.

### Brand/product

- `PXEaseMark`, `Wordmark`, `TopologyTrace`, `PacketLabel`, `EvidenceStation`.
- `ProductFrame`, `ScreenshotFigure`, `ClaimBadge`, `ReleaseProof`.
- `BootSignalNarrative`, `WorkflowStep`, `RequirementsPanel`.
- Marketing composition contracts for `SignalAperture`, `ShortAnswerSlab`, `OperationalLedger`, `EvidenceChapter`, `ControlBoundaryMatrix`, `RequirementsTranscript`, and `ReleaseCTA`.

### Commerce/account

- `PlanSummary`, `PricePreview`, `PlanComparison`, `CheckoutAction`.
- `LicenceSummary`, `MaskedSecret`, `DeviceRecord`, `SessionRecord`.
- `OrganisationSwitcher`, `RoleLabel`, `MemberRecord`, `InvitationState`.
- `FreshAuthGate`, `SensitiveActionDialog`, `AuditEventSummary`.

No component accepts a vague set of flags such as `glass`, `glow`, `compact`, `hero`, `dark`, `animated`. Create named compositions whose intent is visible at the call site.

## Form contract

- Persistent visible labels; placeholders are examples only.
- Correct `autocomplete` tokens and input modes.
- Password managers, paste, passkeys, and one-time-code autofill are supported.
- Submit remains stable while pending; duplicate submits are prevented server-side as well as visually.
- Errors are adjacent, summarised, announced, and preserve non-sensitive user input.
- Validation occurs server-side; client validation accelerates feedback but is never authority.
- Do not clear passwords, recovery codes, or licence keys into analytics/error breadcrumbs.
- Authentication errors are generic where specificity would enable account enumeration.

## Motion stack

### CSS

Use CSS for hover, focus, pressed state, short reveals, accordions, tabs, and status transitions. Prefer transform and opacity. Use 120–240 ms as the default duration range and document exceptions.

The `/product` and `/workflow` evidence chapters may use restrained, non-pinned CSS/IntersectionObserver enhancement for media masks, cross-field colour changes, and chapter entry. Each chapter is visible in normal document flow before enhancement; observation adds presentation state but never injects essential content. No second scroll controller, scrubbed timeline, or long hidden pre-animation state is permitted.

### GSAP 3.15.0 + `@gsap/react` 2.1.2

Use only for Boot Signal and any demonstrably coordinated hero sequence. Requirements:

- dynamically import on the marketing route;
- register plugins once in a client-only module;
- scope animations with `useGSAP()` and clean up contexts/triggers;
- use native scrolling; no Lenis or `scrollerProxy`;
- one pinned narrative maximum;
- animate wrappers for complex SVGs;
- use `gsap.matchMedia()` for breakpoints and `prefers-reduced-motion`;
- batch measurements and avoid layout-triggering properties;
- refresh ScrollTrigger only after fonts/media/layout settle;
- content exists in the DOM and is understandable when animation fails.

### View transitions

React’s `<ViewTransition>` remains Canary on 29 August 2026. It is **not** a production dependency. Use the browser View Transition API only as progressive enhancement when current Next/React stable support and browser behaviour pass the implementation spike. The baseline must use ordinary navigation with no UX loss. Do not enable experimental React channels merely for animation.

### Prohibited by default

- Framer/Motion in addition to GSAP;
- smooth-scroll hijacking;
- WebGL/Three.js/Rive/Lottie without an approved, measured need;
- permanent ambient loops, mouse parallax, animated noise canvases;
- animation behind login, MFA, recovery, billing, key reveal, or destructive confirmation.

## Reduced-motion contract

At `prefers-reduced-motion: reduce`:

- Boot Signal renders its final evidence path immediately;
- pinning and scrubbed transforms are removed;
- shared-element/progressive transitions become instant or a short opacity change;
- no content or reading order depends on motion;
- focus is never moved merely to reproduce an animation sequence.

Provide a test that asserts all major sections are visible and navigable in reduced-motion mode.

## Media pipeline

### Source formats

- SVG for custom diagrams and icons after optimisation/review.
- AVIF with WebP/JPEG fallback for photographic or screenshot media where useful.
- PNG retained only where lossless UI edges/alpha require it.
- Video is optional and must have poster, captions/transcript where speech exists, no autoplay audio, and a still-image fallback.

### Screenshot manifest

```ts
interface ProductMedia {
  id: string;
  kind: "verified-screenshot" | "product-preview" | "diagram" | "historical";
  sourcePath: string;
  nativeCommit?: string;
  nativeVersion?: string;
  capturedAt: string;
  uiGeneration: string;
  appearance: "dark" | "light";
  claimIds: string[];
  alt: string;
  longDescription?: string;
  cropAnchors: Record<"mobile" | "tablet" | "desktop", string>;
  approvedBy: string;
  status: "draft" | "approved" | "expired";
}
```

The build fails if a public route references expired/unapproved media or a missing claim.

## Icon and image-generation policy

Image generation may help with moodboards or composition exploration when the tool is available. Generated work is never accepted directly as the logo, a factual screenshot, a security diagram, or evidence. Final brand diagrams are rebuilt as intentional vectors, checked for originality/licensing, simplified for performance, and reviewed at small sizes.

## Accessibility details

- WCAG 2.2 AA contrast: 4.5:1 normal text, 3:1 large text and meaningful UI graphics.
- Visible focus is not clipped or obscured by sticky navigation.
- Skip link, landmarks, one page-level `h1`, logical headings.
- Status never uses colour alone.
- Tooltips do not contain essential actions; all pointer content has keyboard/touch equivalents.
- Dialog focus is contained and restored; Escape behaviour is safe.
- Motion, transparency, contrast, forced colours, and 200–400% zoom are explicitly tested.
- Complex topology diagrams have a concise text summary and, when necessary, a structured details table.

## Performance budgets for design work

- Initial public-route JavaScript: target ≤ 150 KiB gzip; hard review at 180 KiB.
- Route CSS: target ≤ 60 KiB gzip.
- Critical font transfer: target ≤ 110 KiB total WOFF2.
- Above-fold image: target ≤ 250 KiB at representative mobile width.
- No GSAP code in auth/account route bundles.
- No third-party script is allowed without an owner, purpose, route scope, privacy review, and measurable budget.
- Animation-disabled and no-JS full-page captures contain every chapter with no observer/trigger-created blank fields.

## Component review gates

Every component must demonstrate:

- light/dark and high-contrast behaviour;
- 320 px, 768 px, and wide layouts where relevant;
- keyboard and screen-reader semantics;
- loading, empty, error, success, disabled, and long-content states;
- localisation resilience for at least 30% text expansion even if launch language is English;
- no dependence on a private vendor object or volatile native screenshot.
- no accidental text clipping, hidden navigation, or third-party overlay at any accepted breakpoint.
- refined type hierarchy and section rhythm without repeated generic cards, arbitrary accent words, or decorative utility icons.

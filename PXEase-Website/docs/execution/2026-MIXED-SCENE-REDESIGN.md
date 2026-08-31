# 2026 mixed-scene marketing redesign

**Decision date:** 31 August 2026

**Owner direction:** one authored composition that combines light and dark surfaces; no global light/dark mode.

## Research set

The redesign was calibrated against live desktop pages, accessibility-tree snapshots, and rendered first-view captures from:

- [Linear](https://linear.app/)
- [Tailscale](https://tailscale.com/)
- [Raycast](https://www.raycast.com/)
- [Warp](https://www.warp.dev/)
- [Vercel](https://vercel.com/)
- [Framer](https://www.framer.com/)
- [Railway](https://railway.com/)
- [Fly.io](https://fly.io/)
- [Sentry](https://sentry.io/welcome/)
- [Panic Nova](https://nova.app/)
- [Tower](https://www.git-tower.com/)

The transferable patterns are:

1. Lead with one plain-language product outcome, not a release ledger.
2. Show a useful-scale product surface in the first viewport.
3. Move from the product thesis through fit, operation, proof, pricing, and the next action.
4. Use a small number of large, rounded, elevated product surfaces rather than repeated flat registers.
5. Keep the primary action obvious and keep technical detail available after the first answer.
6. Collapse deliberately on compact screens instead of shrinking desktop compositions.

The premium Mac examples add one especially useful rule: version, platform requirement, trial/release state, and release notes belong close to the action. The infrastructure examples reinforce that operational proof and a readable product surface are more persuasive than decorative metrics. At 390px every reviewed site avoided page overflow, but several reduced their product evidence until it was technically present and practically unreadable; IPXEase treats that as a failed responsive composition.

IPXEase must not copy the prevalent AI/agent thesis, fabricated customer proof, generic bento grids, or decorative dashboard metrics. Its defensible distinction is the visible network-boot route and the authority boundary between the Mac, router, and x86 PC.

## Design system

### Palette

- **Glacier:** `#f3f7fc` — principal cool-light canvas.
- **Paper:** `#ffffff` — raised explanation and commercial surfaces.
- **Route ink:** `#07111f` — principal product scene.
- **Deep navy:** `#0b1628` — raised product controls.
- **Signal blue:** `#2f7cf6` — actions and the selected route.
- **Qualified mint:** `#57d9b7` — verified ready/qualified state only.

Amber remains restricted to a real publication or action-required boundary. Status colours keep their existing semantic meaning.

### Type

- Instrument Sans carries the product thesis, headings, prose, and controls.
- Geist Mono is limited to protocol, route, evidence, and compact state labels.
- Display copy remains large but no longer crowds the product explanation out of the first viewport.

### Shape and elevation

- Controls: pill or continuous `0.875rem–1rem` radius.
- Ordinary cards: `1.25rem–1.5rem` radius.
- Product/media features: `1.75rem–2rem` radius.
- Light cards use a restrained key shadow plus a broader cool ambient shadow.
- Dark cards use tonal lift, a subtle light edge, and a tighter deep shadow.
- Forced colours remove shadows while preserving visible boundaries.

## Signature composition

The memorable element is the **live route**: a large, deep-ink control-plane card that connects source media, the Mac host, router-owned DHCP authority, the admitted x86 target route, and session evidence. It is a truthful product preview, not a fabricated native screenshot.

The route line is the only major visual flourish. Other sections remain quiet and use cards only for real product objects, buyer decisions, plans, or evidence.

## Home story

1. What IPXEase is and what outcome it provides.
2. Who it fits—and the work it is not yet qualified for.
3. Which machine hosts, which machine boots, and why the router stays in charge of DHCP.
4. How to use it: inspect, prepare, publish, observe, then stop and reconcile.
5. What explicit gates improve over repeated removable-media or ad-hoc service handling.
6. What has been qualified and what remains open.
7. Which plan fits and the reviewed planning price.
8. Whether an approved release is available and the truthful next action.

Product answers what the software controls. Workflow explains the ordered operation and recovery path. Pricing compares rights and planning prices. Download remains the release authority rather than a sales page.

## Responsive contract

Desktop uses an asymmetric hero with copy beside the live-route product surface. Tablet stacks the product surface after the thesis while retaining its internal route. Mobile uses one deliberate column, keeps primary actions full-width when needed, preserves at least `1rem` safe gutters, and never hides the current release state or route boundaries.

The finished page must pass at 320, 390, 768, 1024, 1440, and 1920 CSS pixels, with no horizontal page overflow, clipped focus, hidden static content, or motion-dependent explanation.

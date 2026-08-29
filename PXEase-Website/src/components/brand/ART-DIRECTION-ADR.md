# ADR: Boot Signal brand and art direction

- Status: Phase A proposed, ready for integration review
- Date: 29 August 2026
- Decision owner: IPXEase owner
- Workstream: W02 brand and art direction
- Canonical location: this W02-owned path through C1/Phase B; do not relocate or duplicate it

## Context

IPXEase is a native Mac network-boot control room. Its identity must make the difference between desired, prepared, published, observed, and proven states understandable. It must also keep router DHCP authority explicit and fail closed when a claim cannot be verified.

The existing native icon is the only brand source. It contains a P-shaped body, a circular counter, and three cool-colour rails. The website direction must preserve that lineage without editing the legacy-named native master cited in the source record.

The owner’s three benchmark pages contribute confidence, editorial scale, asymmetric crops, anchored chapters, and long-form rhythm. They do not contribute visual ownership. IPXEase must not copy their palette, geometry, device frames, terrain, copy, code, or section order.

## Decision

The Wave 1 website identity is called **Boot Signal**.

The circular counter becomes a signal aperture. The three rails become bounded routes through preparation, publication, and observation. A route may be active, blocked, observed, or proven, but colour and geometry never replace the textual state. The result combines a near-black technical field with warm evidence chapters and a small amount of cool signal colour.

### Brand signature

The primary mark is a deliberate flat-vector redraw for the web. It is derived from the first-party icon’s recognisable P silhouette and rail relationship, not from tracing its raster texture. Under the canonical IPXEase name, the P form refers to the PXE protocol signal rather than acting as a literal first-letter monogram. This keeps the owner-directed rename compatible with the existing native evidence without modifying the master icon. It uses no gradient, glow, shadow, or faux depth. The native master remains untouched.

The wordmark remains live text in product code. This keeps it selectable, adaptable to the approved launch typeface, and tolerant of a later native redesign. Standalone SVG lockups retain live fallback text and are composition templates, not outlined master artwork.

The product name is always written `IPXEase`, including accessible names and social copy. Do not uppercase it to `IPXEASE`, shorten it, or retain the former product name as a runtime alias.

The small-size icon simplifies each rail to a signal point. At 16 px, recognition of the P has priority over reproducing every native detail.

### Palette

| Token        | Value     | Role                      | Rule                                      |
| ------------ | --------- | ------------------------- | ----------------------------------------- |
| Ink 950      | `#07090C` | Primary field             | Default page and social background        |
| Ink 900      | `#0C1118` | Secondary field           | Chapters and topology canvas              |
| Graphite 850 | `#111720` | Bounded surface           | Evidence and decision panels only         |
| Frost        | `#F1F8FC` | Primary dark-field text   | Main statements and mark body             |
| Steel        | `#9EABBA` | Secondary dark-field text | Supporting copy and telemetry             |
| Paper        | `#F7F6F2` | Editorial chapter         | Pricing, requirements, and decisions      |
| Paper text   | `#0C1118` | Primary paper text        | Copy on Paper                             |
| Signal       | `#35C7E6` | Active route              | Focus, active path, and primary CTA fill  |
| Packet       | `#315CFF` | Packet route              | Limited to packet/source distinction      |
| Observed     | `#7467E8` | Evidence seen             | Must be accompanied by “observed” text    |
| Warning      | `#F5AB3D` | Licence or decision gate  | Never used as decorative emphasis         |
| Danger       | `#F0645D` | Blocked or error          | Must name the failure in text             |
| Proven       | `#43C982` | Qualified proven result   | Use only when evidence supports the claim |

Frost on Ink 950 is approximately 18.6:1. Steel on Ink 900 is approximately 8.1:1. Paper text on Paper is approximately 17.5:1. Signal is not used as body text. Primary CTA text uses `#061014` on Signal, approximately 9.6:1. High-contrast and forced-colour modes replace authored colours with system colours.

### Typography

The launch recommendation is:

- Instrument Sans Variable 5.3.0 for statements, prose, navigation, prices, and the live wordmark.
- Geist Mono Variable 5.3.0 for serials, interfaces, hashes, evidence times, compact labels, and masked keys.

Both packages are OFL-1.1. A Latin, normal-style, weight-axis load uses the 30,092-byte Instrument Sans WOFF2 and the 23,128-byte Geist Mono WOFF2, for 53,220 bytes of font files before HTTP overhead. Use one variable file per family, self-hosted. Do not load unused italics or full language ranges in the critical path.

The premium direction is ABC Diatype with Berkeley Mono. It is an option, not an approved dependency. ABC Diatype requires a suitable commercial web licence. Berkeley Mono’s official licence could not be independently retrieved during the freeze review. No premium binary may enter the repository until both rights are documented, a licensed browser proof is reviewed, and their combined critical WOFF2 cost is no more than 110 KiB unless the owner explicitly accepts a larger budget.

Study 01 is the recommended launch hierarchy. Study 03 is a denser open variant for documentation and product-adjacent chapters. Study 02 records the premium metrics and fallback behaviour without pretending to render unlicensed fonts.

### Topology and evidence grammar

The reusable grammar contains six primitives:

1. Node: a bounded endpoint, not a success indicator.
2. Link: a scoped relationship between endpoints.
3. Interface: the network boundary on which an event occurred.
4. Packet label: text-led protocol or evidence annotation.
5. Gate: an explicit publication, authority, or qualification boundary.
6. Observed state: a dashed ring and central sample, deliberately not a checkmark.

Wide routes read left to right. Compact routes read top to bottom in the same Discover, Prepare, Publish, Observe order. A compact route is a separate composition, not a scaled-down desktop diagram.

### Utility icons

Phosphor 2.1.10 is the only approved utility icon family. It is MIT licensed. Use it for conventional controls only, such as external link, disclosure, account, or download. Import individual React icons, give interactive controls an accessible name, and prefer regular weight unless a filled state has a defined meaning.

Do not use Phosphor to recreate the IPXEase mark, topology grammar, evidence states, or decorative icon circles. Do not export SF Symbols to the web.

### Section language

The page uses six recurring section forms:

1. Field transition: switch from signal field to warm paper when the kind of claim changes.
2. Anchored media and copy: one claim beside one inspectable product or evidence object.
3. Numbered ledger: continuous ruled rows for ordered operational state.
4. Boundary statement: clearly name what IPXEase, the router, or the evidence does not own.
5. Requirements chapter: show compatibility before asking for commitment.
6. Release CTA: restate the value and offer one clear action after terms and requirements.

Motion may support these forms later, but the static document order must communicate the complete statement, qualification, route, and CTA. Edge crops may affect the aperture or product media only.

### Benchmark response

| Benchmark                    | Retain                                                      | Reject                                                          | Transform                                                 |
| ---------------------------- | ----------------------------------------------------------- | --------------------------------------------------------------- | --------------------------------------------------------- |
| Bolder Apps homepage         | High contrast, compact navigation, editorial scale          | Red/black ownership, slab-like branding, coloured-word emphasis | Signal field, first-party aperture, warm evidence chapter |
| Patriot Dreams project page  | Anchored chapters, long-form rhythm, commanding crops       | Terrain, cinematic project theatre, copied sequence             | Operational ledger with explicit state and boundaries     |
| React Native technology page | Technical confidence, scene changes, media that earns scale | Phone frames, generic code theatre, ecosystem icon clouds       | Inspectable topology and qualified evidence chapters      |

The complete response is preserved in `studies/benchmark-response.html` at desktop and compact widths.

### Screenshot and redesign tolerance

Brand geometry must never depend on a specific native screenshot. Product media is a replaceable content slot with its own aspect ratio, crop focal point, caption, and alt decision. The statement and qualification sit outside the image. Do not draw fake native UI when an approved screenshot is unavailable.

For a later native redesign:

- Preserve the aperture, ledger, and evidence grammar unless product semantics change.
- Replace screenshots without changing the surrounding reading order.
- Avoid masking critical UI, status, menu bars, or evidence text with atmospheric crops.
- Do not upload unreleased native screenshots to external generation or optimisation services.
- Treat screenshots as documentation of a build, never as brand-source artwork.

### Social compositions

Open Graph templates use the mark, statement, signal aperture, and route notation. They contain no fake dashboard, customer data, testimonials, or unverified success state. Final image renderers must receive public copy only and should preserve a 1200 × 630 output for Open Graph.

### Accessibility

Meaningful standalone marks need the name “IPXEase”. A mark adjacent to the visible wordmark is decorative. Meaningful route diagrams need a concise equivalent label and, when complex, a visible caption or evidence table. Decorative geometry is removed from the accessibility tree and cannot contain unique meaning.

State is always written. Observed is visually distinct from proven by wording, geometry, and colour. The component CSS includes forced-colour and increased-contrast handling. Focus indication is a consumer responsibility except in the static studies, where links have a three-pixel signal outline. See `ACCESSIBILITY.md` for the decision tree and examples.

### Explicit rejection list

Do not ship:

- Clouds, robots, sparkles, rockets, neural brains, or fake 3D dashboards.
- Gradient blobs, glass panels, ambient glows, or decorative particle fields.
- Generic card carpets, benefit icon circles, or alternating feature tiles without narrative purpose.
- Arbitrary colour-word headings or colour used as the only status cue.
- The benchmark sites’ red/black palette, slab/logo geometry, terrain, transition geometry, phone frames, copy, media, code, or section sequence.
- Fake product UI, fake code, invented packet logs, invented customers, or synthetic testimonials.
- Checkmarks for observed state or any unverified claim of boot success.
- Utility icons as brand geometry, exported SF Symbols, or unlicensed font files.
- Raster/base64 data, scripts, event handlers, external references, filters, or metadata in final SVGs.
- A desktop visual merely scaled into a mobile viewport.

## Integration contract

W01 owns package files, runtime metadata, global CSS, and shared tooling. W02 requests no dependency or shared-file change in Phase A.

The authoritative integration baseline is Node.js 26.8.1, npm 12.0.2, Next.js 16.3.3, React 19.2.8, React DOM 19.2.8, Tailwind CSS 4.3.3, TypeScript 7.0.2, `oxlint` 1.80.0, `oxlint-tsgolint` 7.0.2001, Better Auth 1.7.2, Auth 1.7.2, React Email 6.9.3, and `server-only` 0.0.1. ESLint, eslint-config-next, typescript-eslint, and direct `@typescript-eslint/*` parser or plugin packages are explicitly out of scope.

W04 and W08 through W11 may import components directly from `src/components/brand`. Public metadata may reference `/brand/icons` and `/brand/social`. Consumers must use their canonical content contracts for claims and prices; the static study copy is design evidence, not a duplicate runtime content source.

The components accept CSS custom properties for site token integration. The supported surface is documented in `README.md`. No component requires a client boundary, runtime image request, or generated identifier.

## Consequences

The open system can ship without a purchase decision and transfers to later native redesign work. The identity remains recognisable at browser-icon sizes and specific to network-boot evidence rather than generic infrastructure software.

The premium direction cannot be judged at full fidelity until the owner licenses both families. This does not block launch. A custom outlined wordmark is also deferred because it would create a new master asset and brand-ownership decision.

## Owner decisions still open

1. Keep the open type pairing for launch, or purchase and approve both premium web licences.
2. Keep the live typographic wordmark, or commission a separate outlined wordmark master in a later brand-ownership workstream.

Neither decision blocks Phase A or the open-source fallback. Creating an I-prefixed replacement icon would be a separate master-app-icon and brand-ownership decision and is not implied by the product rename.

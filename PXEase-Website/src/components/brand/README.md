# Boot Signal components

These server-compatible React components are the W02 integration surface. Import the component you need directly. There is no barrel file, so consumers do not accidentally pull social or diagram code into a navigation bundle.

## Identity

```tsx
import { DecorativeIPXEaseMark, IPXEaseMark } from "@/components/brand/IPXEaseMark";
import {
  IPXEaseLockup,
  IPXEaseWordmark,
  StackedIPXEaseLockup,
} from "@/components/brand/IPXEaseWordmark";
```

- `IPXEaseMark` is meaningful when there is no visible brand name. Its optional `label` defaults to “IPXEase”.
- `DecorativeIPXEaseMark` is hidden from assistive technology.
- `IPXEaseLockup` and `StackedIPXEaseLockup` use a decorative mark and one live, visible wordmark.
- Size lockups with `font-size`. The mark scales from the same measure.

## Evidence grammar

```tsx
import { PacketLabel } from "@/components/brand/PacketLabel";
import {
  CompactTopologyTrace,
  DecorativeCompactTopologyTrace,
  DecorativeTopologyTrace,
  TopologyTrace,
} from "@/components/brand/TopologyTrace";
import {
  GateGlyph,
  InterfaceGlyph,
  LinkGlyph,
  NodeGlyph,
  ObservedGlyph,
} from "@/components/brand/TopologyGlyphs";
```

`PacketLabel` has `kind` and `state` variants; `kind` defaults to `packet` for the zero-configuration seam. The caller must still include any meaningful state in visible text. Human-readable label text remains translatable; set `translate="no"` at the call site only for protocol-only values. `TopologyTrace` and `CompactTopologyTrace` are meaningful images and accept `stage`, `outcome`, and `label`. Their decorative counterparts exclude labels by type and are hidden from assistive technology.

The standalone glyph components are always decorative. Use adjacent text for their meaning.

## Authority-to-client map

```tsx
import { AuthorityToClientMap } from "@/components/brand/AuthorityToClientMap";

<section>
  <h2 id="boot-authority-title">The whole boot path, from one Mac</h2>
  <p id="boot-authority-description">
    The Mac hosts the control plane while the router keeps DHCP lease authority.
  </p>
  <AuthorityToClientMap
    describedBy="boot-authority-description"
    hostContext="laptop"
    labelledBy="boot-authority-title"
    selectedRoute="windows"
  />
</section>;
```

`AuthorityToClientMap` is the canonical interchangeable producer for the approved Gatehouse
systems figure. `hostContext` accepts `laptop` (default), `display`, `mini`, or `studio`.
`selectedRoute` accepts `windows` (default) or `linux`; it chooses one blue illustrative branch and
leaves the second branch visibly neutral. The original host drawing or selected route changes; the
source, Mac-host boundary, publication gate, router authority, non-concurrent route-alternative
boundary, evidence return, and Stop/reconcile copy do not. The component is one static semantic
DOM: desktop uses a useful-scale CAD composition and compact widths recompose the same content into
two normal-flow bands. Do not wrap it in another `figure`.

Every technical SVG inside the component is decorative. Route owners supply visible heading and
description IDs through the required `labelledBy` and `describedBy` props. Do not replace its HTML
labels with SVG text, hide the non-concurrent boundary, or use a host variant as a compatibility
claim.

## Social renderer

```tsx
import { SocialCard } from "@/components/brand/SocialCard";

<SocialCard
  title="Turn a Mac into a network-boot control room."
  summary="Swift-native Mac GUI and control plane. The router keeps DHCP leases."
  tone="dark"
/>;
```

`SocialCard` is a fixed 1200 × 630 composition intended for an Open Graph image renderer. It contains no fake product UI. Pass public, approved content only.

## CSS custom properties

The CSS module has safe defaults and accepts these integration tokens:

- `--font-display`
- `--font-telemetry`
- `--brand-field`
- `--brand-surface`
- `--brand-text`
- `--brand-text-muted`
- `--brand-topology-muted`
- `--brand-signal`
- `--brand-observed`
- `--brand-danger`
- `--brand-success`
- `--brand-mark-body`
- `--brand-mark-frost`
- `--brand-mark-signal`
- `--brand-mark-packet`
- `--ipx-font-sans`
- `--ipx-font-mono`
- `--ipx-color-scene-near-black`
- `--ipx-color-on-scene-near-black`
- `--ipx-color-on-scene-near-black-muted`
- `--ipx-color-scene-white`
- `--ipx-color-on-scene-light`
- `--ipx-color-rule-data`
- `--ipx-color-rule-boundary`
- `--ipx-color-media-active-path`
- `--ipx-color-publication-gate`
- `--ipx-radius-media`
- `--ipx-shadow-raised`

W02 does not own global token declarations. W04 owns the final values and maps the canonical
global system to these properties. Component fallbacks are resilience values, not a second public
palette.

## Consumer map

- W04 shell: `IPXEaseLockup`, public favicon assets, token mapping.
- W08 to W11 marketing routes: wordmark, packet labels, topology traces,
  `AuthorityToClientMap`, and approved section language.
- Metadata or social rendering owner: `SocialCard` or `/brand/social` templates.
- Native redesign work: use the ADR and grammar as a semantic reference, not as authority to overwrite native assets.

Runtime prices, requirements, claims, and evidence must come from their canonical content contracts. Text inside `studies` is design evidence only and must not be imported as production data.

## Tests

The component tests cover meaningful and decorative semantics, textual state, route ownership,
non-concurrent alternatives, all four host variants, and wide/compact reading order. Run them
through the integrated unit and coverage commands.

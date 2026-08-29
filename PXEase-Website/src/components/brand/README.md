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

## Social renderer

```tsx
import { SocialCard } from "@/components/brand/SocialCard";

<SocialCard
  title="Make network boot make sense."
  summary="Native macOS network-boot control room."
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

W02 does not own global token declarations. W04 can map the canonical global system to these properties at a containing layout boundary.

## Consumer map

- W04 shell: `IPXEaseLockup`, public favicon assets, token mapping.
- W08 to W11 marketing routes: wordmark, packet labels, topology traces, and approved section language.
- Metadata or social rendering owner: `SocialCard` or `/brand/social` templates.
- Native redesign work: use the ADR and grammar as a semantic reference, not as authority to overwrite native assets.

Runtime prices, requirements, claims, and evidence must come from their canonical content contracts. Text inside `studies` is design evidence only and must not be imported as production data.

## Tests

The component tests cover meaningful and decorative semantics, textual state, and wide/compact reading order. Run them through W01’s integrated test command after the Phase B baseline is available.

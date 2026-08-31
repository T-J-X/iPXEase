# IPXEase token reference

The stable public namespace is `--ipx-*`. Raw palette values are private construction inputs. Feature and route code consumes semantic, type, spacing, layout, motion, or component aliases.

## Semantic colour

- `--ipx-color-page`, `--ipx-color-page-raised`
- `--ipx-color-surface`, `--ipx-color-surface-raised`, `--ipx-color-surface-hover`
- `--ipx-color-text`, `--ipx-color-text-muted`, `--ipx-color-text-subtle`
- `--ipx-color-border`, `--ipx-color-border-strong`
- `--ipx-color-rule-data`, `--ipx-color-rule-boundary`
- `--ipx-color-focus`, `--ipx-color-action`, `--ipx-color-action-hover`, `--ipx-color-action-pressed`, `--ipx-color-on-action`, `--ipx-color-link`
- `--ipx-color-active-surface`, `--ipx-color-active-edge`, `--ipx-color-active-text`
- `--ipx-color-selection`, `--ipx-color-on-selection`
- `--ipx-color-publication-gate`, `--ipx-color-on-publication-gate`
- `--ipx-color-scene-near-black`, `--ipx-color-scene-white`, `--ipx-color-scene-light`, `--ipx-color-scene-atmosphere`
- `--ipx-color-on-scene-near-black`, `--ipx-color-on-scene-near-black-muted`
- `--ipx-color-on-scene-light`, `--ipx-color-on-scene-light-muted`
- `--ipx-color-media-surface`, `--ipx-color-media-active-path`
- `--ipx-color-earned-surface`, `--ipx-color-dossier-elevated`
- `--ipx-color-frosted-surface`, `--ipx-color-frosted-edge`, `--ipx-color-frosted-surface-opaque`
- `--ipx-color-evidence-plate`, `--ipx-color-evidence-plate-raised`, `--ipx-color-evidence-plate-text`, `--ipx-color-evidence-plate-muted`
- `--ipx-color-process-indigo`, `--ipx-color-current-signal`, `--ipx-color-qualified`, `--ipx-color-action-required`, `--ipx-color-failure`, `--ipx-color-on-failure`
- `--ipx-color-status-info`, `--ipx-color-status-observed`, `--ipx-color-status-success`, `--ipx-color-status-warning`, `--ipx-color-status-danger`
- `--ipx-color-success`, `--ipx-color-warning`, `--ipx-color-danger`, `--ipx-color-on-danger`
- `--ipx-color-backdrop`, `--ipx-surface-translucent`, `--ipx-field-autofill`

### Authored V2 values

| Public role                          | Light     | Dark      | Increased contrast    |
| ------------------------------------ | --------- | --------- | --------------------- |
| `--ipx-color-page`                   | `#FFFFFF` | `#080B12` | unchanged             |
| `--ipx-color-page-raised`            | `#F6F8FB` | `#0E1218` | unchanged             |
| `--ipx-color-surface`                | `#F6F8FB` | `#12171E` | unchanged             |
| `--ipx-color-surface-raised`         | `#FFFFFF` | `#181E26` | unchanged             |
| `--ipx-color-surface-hover`          | `#EAF6FF` | `#222A35` | unchanged             |
| `--ipx-color-action`                 | `#0C66E4` | `#3DB5FF` | unchanged             |
| `--ipx-color-action-hover`           | `#075BCB` | `#72C9FF` | unchanged             |
| `--ipx-color-action-pressed`         | `#064EAD` | `#1672F9` | unchanged             |
| `--ipx-color-on-action`              | `#FFFFFF` | `#040B18` | unchanged             |
| `--ipx-color-focus`                  | `#1672F9` | `#72C9FF` | unchanged             |
| `--ipx-color-active-surface`         | `#EAF6FF` | `#0D263A` | unchanged             |
| `--ipx-color-active-edge`            | `#0C66E4` | `#3DB5FF` | unchanged             |
| `--ipx-color-scene-white`            | `#FFFFFF` | `#FFFFFF` | unchanged             |
| `--ipx-color-scene-light`            | `#F6F8FB` | `#F6F8FB` | unchanged             |
| `--ipx-color-scene-near-black`       | `#040B18` | `#040B18` | unchanged             |
| `--ipx-color-scene-atmosphere`       | `#EAF6FF` | `#0D263A` | unchanged             |
| `--ipx-color-media-surface`          | `#0B0F16` | `#0B0F16` | unchanged             |
| `--ipx-color-status-info`            | `#46566A` | `#C4CDD8` | current text          |
| `--ipx-color-process-indigo`         | `#4A38B8` | `#948FFF` | `#3B299E` / `#B3ADFF` |
| `--ipx-color-current-signal`         | `#006380` | `#40D1F2` | `#004D66` / `#75E6FF` |
| `--ipx-color-qualified`              | `#006340` | `#4DE0B3` | `#004D2E` / `#75F2C7` |
| `--ipx-color-action-required`        | `#7A4A00` | `#FFB854` | `#613800` / `#FFD185` |
| `--ipx-color-failure`                | `#AD143D` | `#FF7899` | `#8F052B` / `#FF9EB3` |
| `--ipx-color-earned-surface`         | `#FFFFFF` | `#12171E` | unchanged             |
| `--ipx-color-dossier-elevated`       | `#FFFFFF` | `#12171E` | unchanged             |
| `--ipx-color-frosted-surface-opaque` | `#FFFFFF` | `#0E1218` | unchanged             |

The publication gate is a reviewed publication/commit decision or the current route through an ordered operation. On a light scene it is a 2–4 px edge or filled marker with near-black text; it is never ordinary text. It is not a warning, status, focus, selection, link, CTA, heading, divider, or decorative accent.

True white is the principal light canvas. Light support, near black, light-blue atmosphere, active blue, and solid earned surfaces are independently authored. Status mint/cyan/amber/rose/indigo remains secondary to written state. Native warning amber is `--ipx-color-action-required`; it never aliases publication-gate amber.

The dark web hierarchy is provisional pending the final native packet. It is original W04 web construction anchored by accepted brand ink `#040B18`; it does not use or reconstruct the volatile Pass 09 surface values. Routes consume the semantic names, never these literals.

The one-cycle compatibility aliases `--ipx-color-signal`, `--ipx-color-on-signal`, and `--ipx-color-atmosphere` remain public only while existing consumers migrate. There is no public bone scene or token: new work names white, light support, atmosphere, or near black directly.

## Type

- `--ipx-font-sans`, `--ipx-font-mono`
- `--ipx-type-display-size`, `--ipx-type-display-leading`, `--ipx-type-display-weight`, `--ipx-type-display-tracking`
- `--ipx-type-title-size`, `--ipx-type-title-leading`, `--ipx-type-title-weight`, `--ipx-type-title-tracking`
- `--ipx-type-heading-size`, `--ipx-type-heading-leading`, `--ipx-type-heading-weight`, `--ipx-type-heading-tracking`
- `--ipx-type-deck-size`, `--ipx-type-deck-leading`, `--ipx-type-deck-weight`, `--ipx-type-deck-tracking`
- `--ipx-type-body-size`, `--ipx-type-body-leading`, `--ipx-type-body-weight`, `--ipx-type-body-tracking`
- `--ipx-type-label-size`, `--ipx-type-label-leading`, `--ipx-type-label-weight`, `--ipx-type-label-tracking`
- `--ipx-type-telemetry-size`, `--ipx-type-telemetry-leading`, `--ipx-type-telemetry-weight`, `--ipx-type-telemetry-tracking`
- `--ipx-type-data-size`, `--ipx-type-data-leading`, `--ipx-type-data-weight`, `--ipx-type-data-tracking`

The matching class roles are `ipx-type-display`, `ipx-type-title`, `ipx-type-heading`, `ipx-type-deck`, `ipx-type-body`, `ipx-type-label`, `ipx-type-telemetry`, and `ipx-type-data`.

## Spacing and layout

- `--ipx-space-0`, `--ipx-space-1`, `--ipx-space-2`, `--ipx-space-3`, `--ipx-space-4`
- `--ipx-space-5`, `--ipx-space-6`, `--ipx-space-7`, `--ipx-space-8`, `--ipx-space-9`
- `--ipx-space-scene-major`, `--ipx-space-scene-compact`, `--ipx-space-band-row`
- `--ipx-gutter`, `--ipx-canvas`, `--ipx-reading`, `--ipx-measure-compact`
- `--ipx-evidence-plate-max`, `--ipx-control-min`

## Shape, border, and elevation

- `--ipx-radius-control`, `--ipx-radius-group`, `--ipx-radius-panel`, `--ipx-radius-media`, `--ipx-radius-earned-card`, `--ipx-radius-earned-feature`, `--ipx-radius-pill`
- `--ipx-border-hairline`, `--ipx-border-emphasis`, `--ipx-border-publication-gate`
- `--ipx-shadow-raised`, `--ipx-shadow-dialog`, `--ipx-shadow-earned-key`, `--ipx-shadow-earned-ambient`, `--ipx-shadow-earned-card`

Complete shadow grammars are bound to their authored surfaces: light cards use cool ambient depth,
while deep-ink cards use a tonal edge and tighter shadow. They do not change with OS colour preference.

Earned media surfaces use a 1.5rem standard radius and a 2rem wide/feature radius. Their low-contrast semantic edge remains visible even when shadows disappear; forced colours removes shadows and keeps a system-colour outline. The key and ambient layers are authored separately by surface and never imply that a static card is interactive.

## Motion

- `--ipx-duration-instant`, `--ipx-duration-quick`, `--ipx-duration-base`, `--ipx-duration-calm`
- `--ipx-ease-enter`, `--ipx-ease-exit`, `--ipx-ease-standard`

## Component aliases

- `--ipx-button-primary-bg`, `--ipx-button-primary-text`
- `--ipx-button-secondary-bg`, `--ipx-button-secondary-text`
- `--ipx-button-quiet-bg`, `--ipx-button-quiet-text`
- `--ipx-button-danger-bg`, `--ipx-button-danger-text`, `--ipx-button-border`
- `--ipx-field-bg`, `--ipx-field-text`, `--ipx-field-placeholder`, `--ipx-field-border`, `--ipx-field-error`
- `--ipx-notice-info`, `--ipx-notice-success`, `--ipx-notice-warning`, `--ipx-notice-danger`

## Private palette construction values

Do not consume these in feature or route code:

- `--ipx-ink-950`, `--ipx-ink-900`
- `--ipx-graphite-850`, `--ipx-graphite-750`, `--ipx-graphite-650`
- `--ipx-steel-500`, `--ipx-steel-400`, `--ipx-steel-250`
- `--ipx-frost-50`, `--ipx-white`, `--ipx-cool-50`, `--ipx-cool-100`
- `--ipx-gate-amber`

The raw gate pigment is exactly `#A48635`. Canonical mark and topology pigments remain W02-owned and are deliberately absent from W04 tokens.

## Modes and utilities

Deterministic test and user override attributes:

- `data-theme="dark|light"`
- `data-contrast="more"`
- `data-transparency="reduced"`
- `data-motion="reduced"`
- `data-font="fallback"`

Global utilities are `ipx-sr-only`, `ipx-focus-target`, `ipx-break-technical`, `ipx-tabular`, and `ipx-static-fallback`. `TypeBreak` emits `data-ipx-break="compact|tablet|desktop|wide"`.

`tailwind-theme.css` maps the semantic layer to framework namespaces such as `--color-page`, `--font-sans`, and `--radius-control`. Direct CSS integrations use the stable `--ipx-*` API above.

# IPXEase token reference

The stable public namespace is `--ipx-*`. Raw pigment names are private construction values; feature and route code must consume semantic, type, spacing, layout, motion, or component aliases.

## Semantic colour

- `--ipx-color-page`
- `--ipx-color-page-raised`
- `--ipx-color-surface`
- `--ipx-color-surface-raised`
- `--ipx-color-surface-hover`
- `--ipx-color-text`
- `--ipx-color-text-muted`
- `--ipx-color-text-subtle`
- `--ipx-color-border`
- `--ipx-color-border-strong`
- `--ipx-color-focus`
- `--ipx-color-signal`
- `--ipx-color-selection`
- `--ipx-color-atmosphere`
- `--ipx-color-success`
- `--ipx-color-warning`
- `--ipx-color-danger`
- `--ipx-color-on-signal`
- `--ipx-color-on-selection`
- `--ipx-color-on-danger`
- `--ipx-color-backdrop`
- `--ipx-surface-translucent`
- `--ipx-field-autofill`

## Type

- `--ipx-font-sans`
- `--ipx-font-mono`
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

- `--ipx-space-0`
- `--ipx-space-1`
- `--ipx-space-2`
- `--ipx-space-3`
- `--ipx-space-4`
- `--ipx-space-5`
- `--ipx-space-6`
- `--ipx-space-7`
- `--ipx-space-8`
- `--ipx-space-9`
- `--ipx-gutter`
- `--ipx-canvas`
- `--ipx-reading`
- `--ipx-measure-compact`
- `--ipx-control-min`

## Shape, border, and elevation

- `--ipx-radius-control`
- `--ipx-radius-group`
- `--ipx-radius-panel`
- `--ipx-radius-media`
- `--ipx-radius-pill`
- `--ipx-border-hairline`
- `--ipx-border-emphasis`
- `--ipx-shadow-raised`
- `--ipx-shadow-dialog`

## Motion

- `--ipx-duration-instant`
- `--ipx-duration-quick`
- `--ipx-duration-base`
- `--ipx-duration-calm`
- `--ipx-ease-enter`
- `--ipx-ease-exit`
- `--ipx-ease-standard`

## Component aliases

- `--ipx-button-primary-bg`, `--ipx-button-primary-text`
- `--ipx-button-secondary-bg`, `--ipx-button-secondary-text`
- `--ipx-button-quiet-bg`, `--ipx-button-quiet-text`
- `--ipx-button-danger-bg`, `--ipx-button-danger-text`
- `--ipx-button-border`
- `--ipx-field-bg`, `--ipx-field-text`, `--ipx-field-placeholder`, `--ipx-field-border`, `--ipx-field-error`
- `--ipx-notice-info`, `--ipx-notice-success`, `--ipx-notice-warning`, `--ipx-notice-danger`

## Private palette construction values

Do not consume these in feature or route code:

- `--ipx-ink-950`, `--ipx-ink-900`
- `--ipx-graphite-850`, `--ipx-graphite-750`, `--ipx-graphite-650`
- `--ipx-steel-500`, `--ipx-steel-400`, `--ipx-steel-250`
- `--ipx-frost-50`, `--ipx-paper-50`, `--ipx-paper-100`
- `--ipx-signal-cyan`, `--ipx-packet-blue`, `--ipx-violet-edge`
- `--ipx-success`, `--ipx-warning`, `--ipx-danger`

## Modes and utilities

Deterministic test and user override attributes:

- `data-theme="dark|light"`
- `data-contrast="more"`
- `data-transparency="reduced"`
- `data-motion="reduced"`
- `data-font="fallback"`

Global utilities are `ipx-sr-only`, `ipx-focus-target`, `ipx-break-technical`, `ipx-tabular`, and `ipx-static-fallback`. `TypeBreak` emits `data-ipx-break="compact|tablet|desktop|wide"`.

`tailwind-theme.css` maps the semantic layer to Tailwind-required theme namespaces such as `--color-page`, `--font-sans`, and `--radius-control`. Those names are a framework bridge. Direct CSS integrations use the stable `--ipx-*` API above.

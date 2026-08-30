# IPXEase style contract

`index.css` is the single integration entry point. The root stylesheet should import it once after Tailwind so every route receives the semantic variables, mode adaptations, type roles, and small global accessibility utilities.

Page and feature code must use semantic variables such as `--ipx-color-text`, `--ipx-color-action`, `--ipx-color-scene-near-black`, `--ipx-color-scene-white`, `--ipx-color-scene-light`, `--ipx-color-scene-atmosphere`, and `--ipx-color-rule-data`. Raw palette variables in `primitives.css` exist only to construct the semantic layer.

`--ipx-color-signal`, `--ipx-color-on-signal`, and `--ipx-color-atmosphere` are one-cycle compatibility aliases. Old material-named scene targets are removed; new work names white, light support, atmosphere, or near black directly. Canonical cyan/blue mark and topology pigments remain in W02-owned assets rather than W04 tokens.

Solid earned product/evidence surfaces use the named earned radius and key-plus-ambient shadow roles. Frosted roles are reserved for functional navigation or control/media chrome and become the authored opaque surface under reduced transparency. Static product/evidence cards never translate on hover; only genuine controls and action-card links receive 180–220 ms transform feedback.

`--ipx-color-publication-gate` is reserved for a real reviewed publication/commit gate or the current route through an ordered operation. It is not a generic accent, warning, status, action, focus, link, selection, heading, or divider colour.

`TOKENS.md` lists every public semantic, type, layout, motion, and component alias, plus the private palette boundary.

Typography uses the named `ipx-type-*` roles. Art-directed headings may insert the breakpoint-aware `TypeBreak` component, but page code must not choose one-off font sizes, line heights, weights, or tracking.

Mode attributes support deterministic catalogue and test rendering:

- `data-theme="dark|light"`
- `data-contrast="more"`
- `data-transparency="reduced"`
- `data-motion="reduced"`
- `data-font="fallback"`

The corresponding media queries remain authoritative for real user preferences. Forced-colour mode maps semantic colours to system colour keywords.

The fallback faces use metric overrides to bound layout movement while Instrument Sans Variable and Geist Mono Variable load or fail. Phase B screenshots must recheck these overrides against the exact W01 font files at compact, tablet, and desktop widths.

# IPXEase style contract

`index.css` is the single integration entry point. The root stylesheet should import it once after Tailwind so every route receives the semantic variables, mode adaptations, type roles, and small global accessibility utilities.

Page and feature code must use semantic variables such as `--ipx-color-text`, `--ipx-color-surface`, and `--ipx-color-signal`. Raw palette variables in `primitives.css` exist only to construct the semantic layer.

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

# IPXEase Boot Signal public assets

This directory is the canonical public asset root for the Wave 1 IPXEase website identity. Every file is listed in `manifest.json`. The legacy-named native source recorded in the manifest is provenance only and must not be changed or copied into this directory.

## Use

- Use `/brand/marks/ipxease-mark.svg` on the default dark signal field and `/brand/marks/ipxease-mark-on-light.svg` on light or warm-paper fields.
- Use a monochrome variant when only one ink is available. Use the high-contrast variant for authored high-contrast exports; the React component also responds to forced colours.
- Prefer the React lockup for the website so the wordmark stays live, selectable text. The standalone lockup SVGs are bounded export templates and depend on the documented fallback font stack.
- Use the wide and compact topology traces as separate compositions. Do not scale the wide route into a narrow viewport.
- Reference standalone SVGs with `<img>`. Use the React components for inline SVG so repeated instances do not copy document-scoped accessibility identifiers.
- Treat each standalone SVG embedded with `<img>` as meaningful and supply an accurate `alt`. Use `alt=""` only when adjacent text fully communicates the same content.
- Raster social outputs from the supplied SVG or React templates only after final copy is known. Do not add screenshots, invented customer data, or fake product UI.

## Constraints

The SVGs intentionally contain no scripts, event handlers, external references, embedded raster data, base64 payloads, filters, metadata, or generated-image material. Some composition templates retain live `<text>` elements to stay inspectable and editable. They do not embed font files.

The favicon source is simplified for small sizes. At 16 px the three rails resolve as three distinct signal points rather than miniature lines. Do not substitute the full native raster icon or modify the native master.

# IPXEase Boot Signal public assets

This directory is the canonical public asset root for the Wave 1 IPXEase website identity. Every file is listed in `manifest.json`. The legacy-named native source recorded in the manifest is provenance only and must not be changed or copied into this directory.

## Use

- Use `/brand/marks/ipxease-mark.svg` on the default dark signal field and `/brand/marks/ipxease-mark-on-light.svg` on true-white or cool-white fields.
- Use a monochrome variant when only one ink is available. Use the high-contrast variant for authored high-contrast exports; the React component also responds to forced colours.
- Prefer the React lockup for the website so the wordmark stays live, selectable text. The standalone lockup SVGs are bounded export templates and depend on the documented fallback font stack.
- Use the wide and compact topology traces as separate compositions. Do not scale the wide route into a narrow viewport.
- Use `/brand/grammar/authority/authority-map-laptop.svg` only when a static, meaningful export is
  required. It is the laptop-context projection of the authoritative React producer, not a
  compatibility diagram. The React component owns the interchangeable laptop, display, mini, and
  studio host contexts while preserving one exact claim model.
- Reference standalone SVGs with `<img>`. Use the React components for inline SVG so repeated instances do not copy document-scoped accessibility identifiers.
- Treat each standalone SVG embedded with `<img>` as meaningful and supply an accurate `alt`. Use `alt=""` only when adjacent text fully communicates the same content.
- Raster social outputs from the supplied SVG or React templates only after final copy is known. Do not add screenshots, invented customer data, or fake product UI.

## Constraints

The SVGs intentionally contain no scripts, event handlers, external references, embedded raster data, base64 payloads, filters, metadata, or generated-image material. Some composition templates retain live `<text>` elements to stay inspectable and editable. They do not embed font files.

The favicon source is simplified for small sizes. At 16 px the three rails resolve as three distinct signal points rather than miniature lines. Do not substitute the full native raster icon or modify the native master.

The authority map is one complete systems scene, never a source for an isolated hardware icon
catalogue. It contains one separate media/protected-SMB source, one generic Mac host, the existing
router retaining DHCP leases, one selected Windows or Linux x86 route illustration with the other
kept visibly neutral, evidence returning to the Mac, and Stop/reconcile. No concurrent-client
fan-out, phone, logo, product model, copied chassis detail, or host/client compatibility promise is
encoded.

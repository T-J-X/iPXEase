# Boot Signal accessibility strategy

## Decide whether an asset is meaningful

Use this order:

1. If the asset is the only occurrence of the IPXEase identity, give it the accessible name “IPXEase”.
2. If visible text already says IPXEase, hide the adjacent mark from assistive technology.
3. If a topology diagram communicates route or state, provide a concise equivalent label.
4. If the diagram contains several facts, also provide a visible caption, list, or evidence table.
5. If every fact is already present nearby, use the decorative variant.

For `<img>`, meaningful assets need useful `alt` text and decorative assets need `alt=""`. For inline React assets, use the meaningful or decorative component explicitly. Do not add a second `title` that repeats nearby text.

## Component choices

```tsx
import { IPXEaseMark } from "@/components/brand/IPXEaseMark";
import { IPXEaseLockup } from "@/components/brand/IPXEaseWordmark";
import { TopologyTrace } from "@/components/brand/TopologyTrace";

<IPXEaseMark label="IPXEase home" />

<IPXEaseLockup />

<figure>
  <TopologyTrace
    stage="observe"
    outcome="blocked"
    label="Boot route is blocked after Publish because client evidence is missing."
  />
  <figcaption>No client packet has been observed on en0.</figcaption>
</figure>
```

The lockup’s mark is hidden because its visible wordmark supplies the name. `TopologyTrace` has a concise equivalent, while the caption carries the actionable detail.

## State and evidence

- Write every state in text. Do not rely on cyan, violet, red, or green.
- Use “observed” only for evidence that was actually seen.
- Use “proven” only when the required evidence supports the completed claim.
- Never use a checkmark for observed state.
- Keep interface, packet type, time, hash, and qualification available as text when they matter.
- Error copy states what happened and what the system did, such as “Nothing was served.”

## Reading and focus order

Wide routes use Discover, Prepare, Publish, Observe from left to right. Compact routes preserve the same order from top to bottom. Section reflow keeps statement, qualification, action, then supporting media. CSS or future scroll motion must not create a different semantic order.

Brand artwork is not interactive. A linked logo receives its focus treatment from the link. Interactive controls that use a utility icon still need a visible or programmatic name and at least a 44 × 44 CSS-pixel target.

## Contrast and system modes

Represented text pairs meet WCAG AAA for normal text. Accent colour is reserved for routes, outlines, and large control fills. Component CSS maps meaningful geometry to system colours in `forced-colors: active` and strengthens key lines for `prefers-contrast: more`.

The static studies include a strong `:focus-visible` outline and no required motion. Any future animation must preserve the final state under `prefers-reduced-motion: reduce` and must not be required to reveal copy, status, or CTA content.

## Social and raster assets

Social-image alt text should describe the article or page, not list decorative geometry. Favicons do not need page-level alt text. Raster derivations must retain the same silhouette at 16, 24, 32, 48, 180, and 512 px; small-size rails intentionally simplify to signal points.

# Boot Signal accessibility strategy

## Decide whether an asset is meaningful

Use this order:

1. If the asset is the only occurrence of the IPXEase identity, give it the accessible name
   “IPXEase”.
2. If visible text already says IPXEase, hide the adjacent mark from assistive technology.
3. If a simple topology trace communicates one route state, expose a concise equivalent label.
4. If a systems figure communicates several facts, put every fact in visible HTML and hide its
   technical drawing.
5. If adjacent text already carries all meaning, use the decorative component or `alt=""`.

Do not add a second SVG title that repeats nearby text.

## Component choices

```tsx
import { AuthorityToClientMap } from "@/components/brand/AuthorityToClientMap";
import { IPXEaseMark } from "@/components/brand/IPXEaseMark";
import { IPXEaseLockup } from "@/components/brand/IPXEaseWordmark";
import { TopologyTrace } from "@/components/brand/TopologyTrace";

<IPXEaseMark label="IPXEase home" />;

<IPXEaseLockup />;

<TopologyTrace
  label="Boot route is blocked after Publish because client evidence is missing."
  outcome="blocked"
  stage="observe"
/>;

<section>
  <h2 id="authority-title">How network-boot authority is divided</h2>
  <p id="authority-description">
    The Mac hosts boot services while the router keeps DHCP lease authority.
  </p>
  <AuthorityToClientMap
    describedBy="authority-description"
    hostContext="laptop"
    labelledBy="authority-title"
  />
</section>;
```

`IPXEaseLockup` hides its mark because the live wordmark supplies the name. `TopologyTrace` is a
simple meaningful image. `AuthorityToClientMap` is already a `figure`: do not nest it in another
figure, and do not replace its visible HTML with SVG text.

## Authority map contract

The visible DOM carries, in order:

1. separate media or protected-SMB source;
2. one generic Mac host and control plane;
3. publication gate;
4. router-owned DHCP leases;
5. Mac-owned boot services;
6. one selected Windows or Linux x86 route illustration and one visibly neutral alternative;
7. the explicit non-concurrent-client boundary;
8. evidence returning to the Mac;
9. Stop/reconcile.

Every embedded technical SVG has `aria-hidden="true"` and `focusable="false"`. The required
`labelledBy` and `describedBy` props connect the outer figure to route-owned visible copy. Desktop
positioning does not alter source order. At compact widths the same DOM becomes two normal-flow
bands and the decorative wide wiring is removed.

Essential CAD labels remain at least 14 CSS px. Explanatory prose remains at least 16 CSS px. A
host-context variant changes decorative geometry only; it must never change the accessible claim or
imply hardware compatibility.

## State and evidence

- Write every state in text. Do not rely on cyan, blue, violet, amber, rose, or mint.
- Use “observed” only for evidence actually seen.
- Use “qualified” or “proven” only when the required evidence supports that scope.
- Never use a checkmark for an observed state.
- Keep interface, packet type, time, hash, and qualification available as text when they matter.
- State what failed and what the system did, such as “Nothing was served.”

## Focus, contrast, and motion

Brand artwork is not interactive. A linked logo receives focus from its link. Interactive controls
using utility icons still need a visible or programmatic name, visible focus, and at least a 44 × 44
CSS-pixel target.

Text pairs meet at least WCAG AA; normal editorial text targets AAA where practical. Signal and
publication colours are not body text. Component CSS maps meaningful geometry to system colours in
forced-colour mode and strengthens key lines for increased contrast.

No W02 brand component requires motion or JavaScript. Static media does not move on hover. Any later
motion must preserve complete server-rendered and no-JavaScript content, avoid layout shift, and
show the final state when reduced motion is requested.

## Social and raster assets

Social-image alt text describes the page statement, not decorative CAD geometry. A standalone
authority SVG is meaningful and needs an equivalent `alt`; use `alt=""` only when adjacent HTML
fully states the same route. Favicons do not need page-level alt text. Raster icon derivations retain
the same silhouette at 16, 24, 32, 48, 180, and 512 px.

# Gatehouse visual reset

<!-- cspell:words chainloading CleanShot Gatehouse Little Snitch pxehost Transmit Wireshark -->

## Decision

The current visual system is rejected as a launch design. Passing responsive,
accessibility, and build checks did not make its repeated cyan rails, giant hero
circle, small floating product cards, and long four-column ledgers distinctive or
pleasant to use.

The replacement direction is **Gatehouse**: an editorial network-operations
experience organised around explicit authority, publication gates, evidence, and
recovery. It should feel built for a native Mac network-boot product, not adapted
from a generic software-as-a-service template.

This decision governs the visual-reset implementation. Existing product truth,
security boundaries, release state, and accessibility requirements remain
authoritative.

## Experience promise

Every public route should answer four questions quickly:

1. What is IPXEase, in plain language?
2. What can it do here?
3. Which authority or evidence permits it?
4. What happens when the evidence is missing, stale, or blocked?

The first answer is not deferred to a technical ledger: IPXEase is a
Swift-native Mac GUI and control plane for preparing, publishing, observing,
stopping, and reconciling network-boot sessions. The Mac hosts the control
plane, the existing router retains DHCP lease authority, and separate x86 PCs
follow the admitted Windows or Linux boot route.

The page should then change scene to explain the answer. It must not repeat the
same bordered card or column pattern for every kind of information.

### Product logic before layout

The website derives its information architecture from the native product and
runner contracts, not from a generic software marketing sequence. The primary
operating story is:

1. add or reference installation media;
2. inspect and classify it without changing the original source;
3. prepare verified managed boot material when required;
4. create or enable a boot profile;
5. select a wired interface and pass preflight diagnostics;
6. start PXE explicitly while the router remains the DHCP address authority;
7. let a BIOS or UEFI PC discover the boot path and continue through iPXE;
8. observe the client, session, transfer, and bounded outcome in the Mac app;
9. stop the service and reconcile listeners, mounts, child processes, and
   temporary shares.

Pages do not need to repeat all nine steps. Each scene must nevertheless answer
one recognisable user question with one real product object, state, authority
boundary, or evidence record. A scene ends with the next useful action or the
truthful reason that action is unavailable. Decorative metrics, invented
telemetry, vague capability slogans, and repeated evidence IDs do not satisfy
this contract.

The most important distinctions remain visible in language and structure:

- source media is not managed boot material;
- recognised media is not automatically ready or qualified;
- prepared is not published, observed, or proven;
- proxyDHCP supplies boot information while the existing router keeps address
  authority;
- opening the app does not start the data plane;
- local validation is not a public compatibility claim;
- stopping is an owned cleanup and reconciliation operation, not merely a
  button state.

### Public product distinction

Do not publish “the first GUI network boot loader for macOS”, “the only Mac PXE
server”, or an equivalent novelty superlative. Historical DeployStudio and Apple
NetBoot tooling provided graphical Mac network-deployment workflows, while
current tools such as pxehost already distribute both Apple-silicon and Intel
macOS host binaries. That research does not establish identical scope, but it is
enough to make a blanket first/only claim unproved.

Lead with the narrower, product-specific distinction instead: IPXEase is a
native SwiftUI control plane that lets one Mac prepare and publish bounded
Windows and Linux network-boot routes for x86 PCs, observe their progress, and
own cleanup while the existing router remains DHCP lease authority. The exact
headline belongs to the content owner and must remain shorter than that full
contract.

Architecture language also separates build identity from public support. The
current private R0 app/helper package is universal for Apple silicon and Intel
Mac hosts. That fact does not approve a public download, qualify every Mac model
or macOS release, or make a Mac a supported PXE client. Public copy must label
those boundaries explicitly.

## Visual grammar

### Keep

- high-contrast black/near-black and true white or restrained cool-white as the
  primary fields; legacy `bone` API names may survive migration, but redesigned
  computed page surfaces must not look cream, beige, ivory, or parchment-like;
- native-app light blue and active blue used through shared interaction roles,
  with indigo, cyan, mint, amber, and rose reserved for exact semantic state;
- high-contrast editorial typography with an obvious reading order;
- one restrained amber edge for a publication gate or current decision;
- semantic status colours only where the state requires them;
- useful-scale, truth-labelled product evidence;
- premium media or workflow cards when a real product object, action, or
  evidence figure earns containment;
- Mac host forms embedded in a coherent systems diagram: desktop display/iMac,
  Mac mini, Mac Studio, and a thin notched laptop-scale form;
- ruled registers, boundary bands, evidence dockets, and technical annotations;
- deliberate scene changes between answer, evidence, operating model, and next
  action;
- Instrument Sans for editorial and interface text and Geist Mono only for
  compact technical values unless licensed type is approved separately;
- ordinary HTML reading order, complete server rendering, and progressive
  enhancement.

### Remove

- cyan or blue lines used as general-purpose structure;
- the giant aperture circle or any decoration that crosses the reading plane;
- card carpets, bento layouts, glass panels, gradient blobs, and floating tilted
  dashboards;
- repeated four-column ledgers where the content is not genuinely tabular;
- tiny product-media thumbnails presented as proof;
- raw evidence identifiers used as visual copy;
- decorative mono text that carries required instructions or status;
- generic icon circles, fake metrics, fabricated product states, partner marks,
  badges, testimonials, or customer data;
- phone mock-ups or mobile-device frames;
- display text clipped into fixed-height or fixed-aspect-ratio containers;
- animation that hides content or supplies the only explanation.
- long walls of undifferentiated marketing prose when a short statement,
  useful-scale visual, and two-to-four easy-to-scan facts communicate the same
  product truth;
- cream, beige, ivory, or warm-bone page backgrounds in the redesigned light
  theme.

### Earned cards, not a card carpet

The benchmark's strongest cards work because each card carries a real project,
image, product object, or decision. Gatehouse retains that confidence and media
scale. It does not ban cards merely to replace them with hairlines.

- A card may contain a real workflow such as protected SMB source access, a
  boot profile, a recipe pack, driver selection, or one qualified client path.
- Media leads. Use a useful-scale CAD diagram or approved product capture,
  generous proportion, a confident approximately 20-to-32-pixel radius, deep
  tonal separation, a cool hairline, a restrained key shadow plus softer ambient
  shadow, minimal chrome, and an intentional crop.
- Use fewer, larger cards. A route should normally establish one dominant
  media-led composition before adding another contained object.
- Card groups vary composition or span according to meaning. They do not force
  every item into the same four-column skeleton.
- Ordinary narrative, definitions, requirements, and evidence prose remain in
  open editorial flow.
- Do not nest cards, add ornamental top rails, fabricate imagery or metrics, or
  use a border as the only reason content appears contained.
- Elevation belongs to the card's surface or a dedicated shadow layer. Static
  product and evidence cards remain motionless on hover. Only a genuine
  single-action card or the explicit control inside it may gain press, hover, or
  focus motion; those effects never animate layout or repaint a large blurred
  backdrop.
- Compact layouts preserve the media and reading order in one deliberate
  column; they never reduce evidence to a tiny dashboard thumbnail.

### Editorial CAD systems diagrams

Hardware is not presented as an icon catalogue. The approved direction is one
coherent, premium systems diagram that explains a real source, authority,
service, client, and evidence flow.

- Use razor-thin weighted strokes, precise joins, measured nodes, controlled
  asymmetry, generous negative space, and selective cropping.
- The Mac form is the host/control plane. Router DHCP authority, publication,
  TFTP/iPXE, HTTP, protected SMB, and the BIOS or UEFI client are distinct
  boundaries, not generic connector decoration.
- Amber identifies only the real authority or publication boundary. Cyan may
  identify one active truth-bearing packet or transfer segment. Other life and
  colour come from authored scene surfaces and real semantic state, not neon
  rails or random accents.
- Windows and Linux endpoint scenes use distinct generic desktop geometry and
  exact state labels. A Mac may appear as a client or peer only when a reviewed
  native contract proves that relationship; a decorative Mac outline cannot
  manufacture Mac-to-Mac network-boot support.
- Diagrams for Secure Boot, Windows requirement overrides, driver sources,
  recipe packs, unattended profiles, and local-account creation state exactly
  what is configured, delivered, qualified, or still blocked. They do not turn
  a policy switch into an installation-success claim.
- The complete explanation and outcome remain in adjacent HTML. Decorative
  geometry is hidden from assistive technology; meaningful diagrams have a
  visible label, caption, and structured text equivalent.

## Colour and material

Gatehouse uses true white or restrained cool-white and black or near-black as its
principal scene contrast. Cream, beige, ivory, and parchment-like fields are not
part of the redesigned light theme. Graphite remains a supporting dark neutral;
`bone` may persist temporarily as a compatibility token name, but its redesigned
computed surface must read neutral white rather than warm paper. The native app
supplies product colour and material logic: selective frosted glass, light-blue
atmosphere, blue active state, and semantic colour for the exact status inside a
scene. Nested surfaces should be rare. Dividers are neutral ink or cool paper
tints, not branded neon rails.

### Native-app palette authority

The web palette derives from the native Swift design system in
`Sources/PXEStudioApp/StudioDesignSystem.swift`. Pass 09 is actively refactoring
that system. Its intended material direction is black-and-white frosted glass,
light blues, and blue for active state. Route owners must not invent a parallel
web-only colour language or freeze the appearance of a mid-refactor screenshot.
The shared token owner translates the final native roles into independently
tested light, dark, increased-contrast, and forced-colour web tokens.

The current source contains these exact dark-surface implementation values:

- window graphite `#090C14`;
- workspace charcoal `#11161F`;
- deep navy `#051222`;
- raised surface `#202936`;
- hover surface `#293647`.

Current interaction references are Tiffany cyan `#3DB5FF`, active blue
`#1672F9`, accessible active fill `#0C66E4`, brand ink `#040B18`, and running
action green `#137A4A`. These lists are provenance for the token review, not a
web palette freeze. The active native task may supersede them before the final
capture and machine-readable palette packet. They are never permission to
scatter raw values through route styles.

The five native semantic families retain their meaning across themes:

- indigo: selection, discovery, chainloading, or a bounded authority state;
- cyan: observed network activity, transfer, running diagnostics, or current
  evidence that is not yet success;
- mint: ready, healthy, admitted, reconciled, or successfully complete;
- amber: warning, stale evidence, preflight not run, or another genuine action
  requirement;
- rose: failed, disconnected, unsupported, or destructive/error state.

Standard light references use `rgb(29% 22% 72%)`, `rgb(0% 39% 50%)`,
`rgb(0% 39% 25%)`, `rgb(48% 29% 0%)`, and `rgb(68% 8% 24%)` respectively.
Standard dark references use `rgb(58% 56% 100%)`, `rgb(25% 82% 95%)`,
`rgb(30% 88% 70%)`, `rgb(100% 72% 33%)`, and `rgb(100% 47% 60%)`.
The native source also defines separate increased-contrast variants; the web
implementation must preserve that four-mode contract rather than deriving them
with opacity.

The current source also contains a primary-action violet family. The intended
Pass 09 direction instead identifies blue as the active-state colour, so the web
must not freeze violet as its primary control before the final native token
packet. Whichever final action role is approved remains separate from status and
does not turn status into a call to action.

Any current Pass 09 screenshot is volatile refactor evidence until its final
source identity and dirty-state manifest are frozen. Its dark/navy balance, card
surfaces, navigation, and state density are not approved visual direction or
public product evidence. Route studies may use only the intended material
direction and shared semantic roles while that packet remains pending.

Amber marks an active publication boundary, reviewed decision, or current route
through a real process. The private raw token is `--ipx-gate-amber: #A48635`; its
public role is `--ipx-color-publication-gate`, with `#0D100F` on-gate text. It is
not a blanket accent. Success, warning, danger, links, actions, focus, selection,
and status retain separate semantic roles. Status always includes text or shape,
not colour alone.

Measured pairings are 5.50:1 on graphite `#0D100F`, 4.85:1 on raised graphite
`#1A1E1B`, and 3.00:1 on the legacy warm-bone reference `#EEEFE8`. That legacy
measurement does not authorise a cream page field. On a redesigned neutral-white
surface, the final token pair is measured again; amber remains limited to a
meaningful two-to-four-pixel boundary or filled marker with graphite text and is
never normal text. Use at most one restrained publication-gate marker per scene.
It may not become a heading, card border, generic call to action, hover
decoration, gradient, glow, or topology decoration.

Cyan and packet blue remain inside the canonical IPXEase mark geometry or an
exact native semantic role. A truth-labelled evidence figure may additionally
use cyan for a current or reached signal, active packet marker, transfer, or
observed network value. Pending links, page rails, dividers, boundaries, and
decorative traces remain neutral.

### Card depth and media colour

The reviewed Bolder references contribute composition and confidence, not their
red-and-black brand identity. A small number of earned product cards may use:

- a large asymmetric span or intentional crop;
- a 20-to-32-pixel continuous radius at command scale;
- one restrained key shadow and one softer ambient shadow, authored separately
  for light and dark;
- a native-role media field, diagram edge, or state marker whose meaning is
  written beside it;
- a clear tonal edge between the page scene, card surface, and media surface.

Shadows never replace a visible control boundary, focus indicator, or
forced-colour outline. Dark mode uses controlled tonal lift and a tighter shadow,
not a black blur around a slightly lighter grey rectangle. Flat registers and
open evidence bands remain flat when elevation adds no meaning.

### Light, dark, and mixed scenes

The page deliberately alternates explanation and product/evidence scenes; it is
not one continuous pale page or one continuous black page.

- In light mode, true white and restrained cool-white carry editorial
  explanation; black and light-blue product scenes create deliberate chapter
  contrast. No principal field reads cream.
- In dark mode, the page canvas remains near-black with frost-white typography,
  selectively raised glass or deep-blue product surfaces, and bounded light
  dossier surfaces only where their contrast is intentional and not glare-heavy.
- Frosted material is progressive enhancement for an earned control, navigation,
  or product-media plane. Reduced transparency and unsupported browsers receive
  an opaque authored surface with the same boundary and hierarchy.
- Theme changes do not swap status meaning, evidence state, or hierarchy.
- Every scene has an authored light and dark pairing. Automatic browser/system
  fallbacks are not accepted as a dark-mode design.
- Ordinary light, ordinary dark, increased contrast, and forced colours are
  independently validated.

The final token values belong to the design-token owner and must pass ordinary
light, ordinary dark, increased contrast, and forced-colour modes. Every visual
component must consume the same semantic token API; unresolved system-colour
fallbacks are prohibited.

### Semantic token migration

The redesign introduces separate roles for action, links, scenes, evidence,
rules, status, and the publication gate:

- `--ipx-color-action`, `--ipx-color-on-action`, and `--ipx-color-link`;
- `--ipx-color-scene-graphite`, its text and muted pair;
- `--ipx-color-scene-bone`, its text and muted pair, retained as a migration
  name only while its redesigned light value reads true or cool white;
- `--ipx-color-evidence-plate` and `--ipx-color-evidence-plate-raised`;
- `--ipx-color-rule-boundary` and `--ipx-color-rule-data`;
- explicit info, observed, success, warning, and danger status roles;
- `--ipx-color-publication-gate`, backed by `--ipx-gate-amber`;
- scene, compact-scene, band-row, and evidence-plate sizing roles.

`--ipx-color-signal`, `--ipx-color-on-signal`, and
`--ipx-color-atmosphere` may remain for one migration cycle only. No redesigned
component may consume them. Only the semantic token implementation reads the raw
amber. The publication-gate role never aliases warning, action, focus, selection,
status, or a generic call to action.

## Typography

- Required prose, status, and instructional text is at least 16 CSS pixels.
- Persistent labels and data are at least 14 CSS pixels.
- Marketing prose targets approximately 45–75 characters per line.
- Display type may be large and asymmetrical but may not mask, crop, overlap, or
  reorder a meaningful word.
- Body text uses comfortable leading; display tracking is optically adjusted,
  not compressed to preserve a desktop screenshot.
- Uppercase mono is reserved for short technical labels and never carries the
  only instruction, price, evidence state, or control label.
- Prices, versions, dates, hashes, and bounded technical records use tabular
  figures where useful.

Typography must survive font failure, 30% copy expansion, required text-spacing
overrides, 200% text resize, and 400% browser zoom.

## Product-evidence contract

A command-scale evidence plate is a real `figure`, not a simulated dashboard.
It must have:

- a visible `current`, `concept`, or `historical` label;
- evidence state and date where applicable;
- a concise caption and adjacent HTML explanation;
- a structured text equivalent for any meaningful topology or boot trace;
- a crop that loses no essential state, text, or action.

Concept media must remain visibly labelled `Product preview`. No release state,
customer data, device identifier, credential, licence key, TOTP seed, or recovery
code may be invented or exposed. Decorative graphics are hidden from assistive
technology and contain no exclusive product claim.

### Mac-context outline family

Mac silhouettes are an art-direction frame, not compatibility evidence. They may
identify the desktop hardware context but cannot imply that every model, year,
architecture, firmware, or operating-system version is qualified.

The outline always represents the Mac host running the native PXEase control
plane. It is not the BIOS or UEFI PC being network-booted. Interchanging a
desktop display/iMac, Mac mini, Mac Studio, or laptop-scale outline communicates
host context only and never broadens the supported-client matrix.

- Use original, simplified line geometry rather than copied product renders,
  marketing photography, or Apple interface chrome.
- Alternate desktop display/iMac, Mac mini, Mac Studio, and laptop-scale forms
  only where the surrounding copy makes their role truthful.
- Keep a visible generic context label when a silhouette might otherwise read as
  a support claim.
- Decorative outlines are `aria-hidden`; any embedded approved product media is
  still a labelled `figure` with its own caption and text equivalent.
- Compact layouts use one appropriate outline in normal flow. They do not shrink
  a desktop composition into an unreadable device thumbnail.
- No phone silhouette or phone-shaped product mock-up belongs in the visual
  system.

## Route grammar

### Home

Home is a concise product introduction, not a second copy of Product or Workflow:

1. compact navigation and truthful release state;
2. one direct statement that this is a Swift-native Mac GUI/control plane for
   network boot, with a command-scale evidence plate;
3. one compact systems band showing Mac host, router authority, and separate
   Windows/Linux x86 clients;
4. one concise comparison between reusable network-boot preparation and repeated
   USB-write/carry/boot work, without an unproved speed multiplier;
5. one optional diagnostic publication/evidence trace;
6. a compact route to Product, Workflow, Pricing, Security, and the current
   release action.

The primary evidence scene may interchange the approved Mac-context outlines to
show preparation, publication, and observation in a desktop environment. The
outline change is decorative; the adjacent product statement and evidence remain
stable.

The boot trace is an optional enhancement. Static HTML contains the complete
explanation. Reduced motion, touch, short-height, no-JavaScript, observer failure,
and animation failure show the immediate final state without pinning.

### Product and Workflow

Product answers what IPXEase is, where its authority stops, and which claims are
verified. Workflow explains the ordered operating model. They must not share the
same long repeated cadence.

- Product uses a short answer, a small number of large media-led capability
  scenes, a bounded authority map, and an honest compact capability register.
- Workflow uses one continuous stage transcript from Discover through Recover,
  with input, authority, evidence, blocked state, and next action co-located.
- Neither route repeats the other's introduction, systems diagram, complete
  capability copy, or limitations prose. Deep evidence and exact qualification
  remain available through labelled native disclosures or dedicated detail
  routes rather than forcing every visitor through a long text wall.
- Marketing summaries may condense acquisition into Discover, Prepare, Publish,
  and Observe, but the complete operating path must still terminate in an
  explicit Stop and Reconcile boundary. A visual sequence must not imply that
  observation is the final operational state.
- Raw evidence IDs move behind human-readable labels or a compact disclosure.
- Repeated generic regions named `Evidence` are prohibited.

### Pricing and Business

Use one commercial register rather than plan cards followed by a duplicate
comparison table. Desktop may use a semantic row table; compact layouts use the
same data as readable ruled records. Price, period, owner, boundaries, tax/source
state, and action stay together. Disabled or prelaunch actions explain why.

Business uses a compact terms sheet, an organisation-ownership model, one
operating-boundary ledger, and a linear reviewed-procurement path. It does not use
conversion cards.

### Authentication and account

These routes are calmer workspaces, not marketing scenes. They use one task panel
and one compact context/evidence area where that area is genuinely useful.

- Conventional forms remain server-capable without JavaScript.
- Account pages render a stable safe server state, never an indefinite spinner.
- Secret ceremonies preserve all existing one-time, no-store, outcome-unknown,
  and route-persistent safety contracts.
- No marketing motion, product spectacle, or sticky obstruction enters a
  sensitive flow.

### Trust, support, legal, release, and system states

Long-form trust and legal pages use a readable publication dossier: stable
contents, restrained anchors, clear review/effective state, and print quality.
Release pages show availability and evidence without sales framing. Errors and
unavailable states have one useful recovery path and product-specific language.
Support and trust summaries remain easy to scan; native disclosure and stable
contents expose depth without hiding required legal text or turning each passage
into a card.

## Interaction and motion

- Native scroll only; no scroll hijacking or cursor-following effects.
- The diagnostic trace is finite, directional, and route-isolated.
- Reduced motion produces an immediate static final state.
- Touch and short-height layouts are unpinned.
- Content does not wait for JavaScript, an observer, animation, or a scroll
  trigger to become readable.
- Motion code must remain absent from unrelated, authentication, and account
  initial bundles.
- No new runtime or animation dependency is authorised by this reset.

### Motion feel and budgets

Motion should feel precise, interruptible, and expensive in the good sense: a
small number of carefully timed transitions, not continuous spectacle.

- control and genuine action-card response targets approximately 180–240
  milliseconds;
- scene or media settlement targets approximately 450–700 milliseconds;
- a finite CAD path or hardware-outline acquisition may use approximately
  900–1,400 milliseconds after the LCP-critical path;
- genuine action cards translate by no more than roughly four-to-six pixels for
  hover/focus or a deliberate reveal, while static product/evidence cards remain
  still and a separate shadow layer supplies their depth;
- transform and opacity are preferred; layout dimensions, large blur radii,
  content visibility, and reading order do not animate;
- every transition is interruptible, leaves a deterministic final state, and
  has no timer, observer, trigger, or animation-frame growth after navigation.

These ranges are review targets rather than permission to animate every object.
Reduced motion and no-JavaScript present the complete final composition
immediately.

### Interaction honesty for earned cards

Premium depth does not make a static surface interactive.

- A product or evidence figure that contains an ordinary caption link remains
  visually stable when the pointer enters the rest of the card. It does not lift,
  press, or acquire a pointer cursor as though the whole surface were one action.
- Hover, press, and focus translation is reserved for a genuine single-action
  card or the explicit link or button inside a static figure.
- `:focus-within` may strengthen the containing edge so that keyboard context is
  clear, but it must not move focused text or controls by several pixels.
- Card purpose is expressed in the component API so an evidence surface cannot
  silently inherit action-card behaviour.

### Motion review evidence

- Performance traces prove frame scheduling and lifecycle cleanup; they do not
  replace a visual-feel review.
- A final signature-motion packet includes a capture recorded at at least 60
  frames per second without frame interpolation, alongside frame-time,
  long-task, layout-shift, request
  ordering, reduced-motion, and cleanup evidence.
- A low-frame-rate review video may document state order but cannot by itself
  establish that the motion feels smooth.
- Essential stage and evidence values remain at least 14 CSS pixels; prose and
  instructions remain at least 16 CSS pixels on compact layouts.

### Icon and motion libraries

The locked foundation already contains the current registry releases used by
this design: `@phosphor-icons/react` 2.1.10, `gsap` 3.15.0, and
`@gsap/react` 2.1.2. The redesign uses those existing packages rather than
adding a second icon family, motion runtime, or smooth-scroll layer.

- Phosphor is the sole general interface-icon family. Icons support a written
  action, state, or object label; they do not replace one.
- Functional icons use a consistent optical size and weight. Decorative icons
  are hidden from assistive technology, while an icon-only control has an exact
  accessible name and visible tooltip or equivalent explanation.
- Route owners import only the icons they use and do not create local SVG icon
  sets that compete with Phosphor or the W02 brand/topology grammar.
- GSAP remains a route-isolated, lazy W11 enhancement for the finite publication
  trace. It does not become a global transition framework.
- Native browser scrolling remains authoritative. Lenis, Motion, scroll
  hijacking, and duplicated animation stacks are not introduced.
- Tap- or scroll-state transitions are critically damped and do not bounce.
  Momentum-like overshoot is reserved for a real direct-manipulation gesture;
  the Gatehouse trace does not require it.

### Hardware-outline motion

Outline changes should feel like equipment being routed through a controlled
bench, not a carousel of consumer devices.

- Use a finite cut, mask, line-acquisition, or short planar translation between
  silhouettes. Do not use 3D spins, floating phones, elastic morphs, or an
  infinite autoplay loop.
- The frame may change; product copy, status, evidence, and actions remain stable
  and readable.
- Server HTML presents a complete default silhouette and all required content.
- Reduced motion presents the final static form immediately.
- Off-screen or hidden silhouettes are removed from the accessibility tree and do
  not duplicate text, IDs, controls, or product media.
- Animation runs only after the initial content and LCP-critical path; it must not
  introduce a new dependency or initial chunk.

### Navigation behaviour

The public navigation begins as a generous, integrated top rail and contracts
into a refined pill after meaningful scroll progress.

- The contraction changes containment and spacing, not the available routes or
  reading order.
- Primary targets remain at least 44 CSS pixels high on touch layouts.
- The pill never obscures focused content, the skip target, headings, or browser
  zoom/reflow content.
- Keyboard focus is never clipped during or after the transition.
- Without JavaScript or scroll-animation support, the full navigation remains
  usable and visually complete.
- Reduced motion uses an immediate state change or a stable compact state with no
  animated interpolation.
- The transition creates no layout shift; the sticky reserve is fixed before
  scroll.
- Compact navigation is a real navigation pattern, not a logo plus inaccessible
  hover-only links.
- Open and closed compact-navigation captures must be independently generated and
  byte-distinct. A duplicated or stale screenshot does not establish that the
  no-JavaScript disclosure opens, fits, or exposes every route.

### Conceptual systems media

Generated or exploratory imagery is composition research only until an owner
rebuilds it as reviewed first-party media.

- The exact conceptual topology contains a separate media or protected-SMB
  source, one Mac control-plane host, one existing router retaining DHCP lease
  authority, distinct Windows and Linux x86 clients, and a Stop and Reconcile
  terminal.
- Router-to-client paths represent DHCP leases. Mac-to-client paths represent
  ProxyDHCP metadata, iPXE, managed TFTP or HTTP delivery, and the admitted
  protected-SMB route. Evidence returns to the Mac.
- The Mac is not drawn as a PXE client, and the composition does not imply
  Mac-to-Mac network boot.
- Hardware silhouettes are original simplified context geometry, not copied
  manufacturer renders. The image contains no unsupported compatibility claim.
- Light blue marks only a truth-bearing active path or node. Accessible HTML
  supplies every label, direction, boundary, and text equivalent.

## Shared component migration

- `Section` becomes neutral structural plumbing. Dark and neutral-white scenes
  are explicit children-based compositions, not boolean visual flags; any
  `bone` export is a temporary compatibility name rather than permission for a
  cream surface.
- `Grid` becomes one-column and unopinionated by default. Equal peer or record
  grids are explicit and narrative sections do not use automatic card layout.
- `EvidencePlate` supplies semantic media, caption, label, and explanation
  composition. The outer plate is open by default; only media needing containment
  receives a frame.
- `BoundaryBand` supplies continuous grouped records without vertical cell cages
  or compact card conversion.
- Informational and successful notices are open rows. Only genuinely blocking
  warning or danger messages request bounded containment.
- Status treatment colours only a compact symbol and state word while detail
  remains neutral. `Observed` is distinct from success and never uses a
  checkmark.
- Responsive tabular data retains its real table, caption, and header semantics;
  compact rows become open grouped bands rather than rounded cards.
- Functional controls, dialog shells, masked secrets, fresh-auth gates, and destructive
  confirmation retain purposeful boundaries and radii.

## Accessibility floor

Every redesigned route/state must retain:

- exactly one active `main` and one `h1`;
- a first-focus skip link that targets the focusable main;
- unique, purpose-specific landmark names and logical heading/DOM order;
- visible `:focus-visible` treatment at least two CSS pixels in perimeter
  equivalent and 3:1 against adjacent colours;
- 4.5:1 normal-text, 3:1 large-text, and 3:1 meaningful graphic/control
  contrast;
- a persistent non-colour cue for links in prose;
- targets at least 24 by 24 CSS pixels, with 44 by 44 the primary mobile target;
- no content or function loss at 320 pixels, 200% text resize, 400% zoom, required
  text spacing, font failure, or 30% copy expansion;
- no two-axis page scroll or root minimum-width trap;
- complete no-JavaScript and reduced-motion paths;
- no secret in an accessible name, live region, URL, history, log, or retained DOM.

Passing screenshots or Axe alone is insufficient. Keyboard order, accessibility
tree, computed contrast, text spacing, overflow, no-JavaScript behaviour, and the
named manual assistive-technology/device gates remain required.

## Performance floor

The frozen mobile Lighthouse target remains less than 1,800 milliseconds LCP.
The existing Next runtime/profile floor is a known blocker, not permission to
weaken the target. The visual reset must therefore:

- keep above-the-fold content server-rendered;
- add no new client dependency or route-global runtime;
- prefer semantic HTML and CSS over component state;
- reduce repeated DOM and excessive route CSS;
- keep lazy motion outside the initial route graph;
- begin release evidence from an empty build output directory.

Actual F005 acceptance follows implementation and must use the frozen profile.

## Research translation

The reset retains hierarchy and product ownership—not surface styling—from Apple
macOS guidance, Wireshark, iPXE documentation, Little Snitch, Panic Nova and
Transmit, Final Cut Pro, Ableton Live, Teenage Engineering, and the reviewed
Bolder references. It rejects their proprietary imagery, device frames,
gradients, maps, galleries, neon treatments, red ownership, and section geometry.

CleanShot and generic centred headline-plus-card software sites are negative
references for this project.

## Coordination and acceptance

- One owner writes each path. Route owners do not invent local palettes or type
  systems.
- The W28 C10 compact Home/media regression is retained or superseded only by an
  equivalent tested contract.
- Previously fixed account semantic tokens, no-JavaScript authentication,
  recovery response policy, and robots behaviour are preserved.
- Visual-path React Doctor diagnostics remain frozen until their owning redesign
  packet is named. Non-visual diagnostics proceed in producer-before-consumer
  order.
- Reviewed visual baselines are created only after the design freezes and the
  integrated routes pass semantic, accessibility, and performance gates.
- RC1 is not implied by a visual pass; unresolved database, vendor, origin,
  legal, device, and assistive-technology gates remain independent.

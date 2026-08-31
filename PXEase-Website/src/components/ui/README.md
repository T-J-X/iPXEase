# IPXEase UI primitive contract

Import the exact module that owns an export. There is no production barrel. Components accept native element props unless the contract narrows them, and every presentation primitive renders complete server-side content without motion or JavaScript.

## Layout

- `Container.tsx` exports `Container`, `PageContainer`, `WideContainer`, and `ReadingContainer`. `size` accepts `page`, `wide`, or `reading`; native `div` props include `className`.
- `Section.tsx` exports `Section`, `EditorialSection`, and `AccountSection`. `surface` accepts `plain`, `contrast`, or `account`. Section and EditorialSection are visually neutral; AccountSection changes spacing only.
- `Stack.tsx` exports `Stack`, `CompactStack`, `ControlStack`, `ContentStack`, and `SectionStack`. `gap` accepts `compact`, `control`, `content`, or `section`.
- `Cluster.tsx` exports `Cluster`. `gap` accepts `compact`, `control`, or `content`; `align` accepts `start`, `center`, or `end`; `justify` accepts `start`, `between`, or `end`.
- `Grid.tsx` exports `Grid`, `AutoGrid`, `SplitGrid`, `EditorialGrid`, and `RecordGrid`. `layout` accepts `plain`, `auto`, `split`, `editorial`, or `records`. The default is the neutral one-column plain layout; expansion is always explicit.
- `Divider.tsx` exports `Divider`, a decorative or labelled native `hr`.
- `TypeBreak.tsx` exports `TypeBreak`, `CompactBreak`, `TabletBreak`, `DesktopBreak`, and `WideBreak` as reviewed editorial line-break hooks.

`Container` uses `--ipx-gutter`, `--ipx-canvas`, and `--ipx-reading`. Split and record layouts expand at 48rem; editorial expands to twelve tracks at 64rem. Those explicit grids are compatibility tools, not page templates.

## Gatehouse editorial structures

- `editorial/Scene.tsx` exports `Scene`, `NearBlackScene`, `WhiteScene`, `LightScene`, and `AtmosphereScene`. These children-based sections require a purpose of `answer`, `authority`, `decision`, `evidence`, or `operation`, plus an `aria-labelledby` heading reference. Tone is explicitly `near-black`, `white`, `light`, or `atmosphere`; there is no public bone target or adapter.
- `editorial/EvidencePlate.tsx` exports `EvidencePlate`, `EvidencePlateHeader`, `EvidencePlateLabel`, `EvidencePlateMedia`, `EvidencePlateFrame`, `EvidencePlateCaption`, and `EvidencePlateExplanation`. EvidencePlate is a real `figure` requiring an `aria-labelledby` reference and a purpose of `history`, `product`, `qualification`, or `topology`. EvidencePlateLabel requires a `concept`, `current`, or `historical` state and supplies visible default wording. EvidencePlateFrame is opt-in around media that needs a bounded frame.
- `editorial/BoundaryBand.tsx` exports `BoundaryBand`, `BoundaryBandRow`, `BoundaryBandTerm`, and `BoundaryBandDetail`. BoundaryBand is a native `dl` requiring an `aria-label` and a purpose of `authority`, `decision`, or `operation`.
- `editorial/MediaObjectCard.tsx` exports `MediaObjectLayout`, `MediaObjectCard`, `MediaObjectPurpose`, `MediaObjectPresentation`, `MediaObjectScale`, `MediaObjectCrop`, and `MediaObjectMediaLayout`. The layout requires an `aria-label`. Each native `article` requires `aria-labelledby`, a `media` slot, a semantic `caption` rendered through `figure`/`figcaption`, media layout `crop` or `intrinsic`, presentation `media` or `dossier`, purpose `action`, `evidence`, `product`, or `workflow`, and scale `standard`, `wide`, or `feature`; crop accepts `start`, `center`, or `end`. Cards inherit the authored parent scene instead of carrying a colour-tone prop.

Use a scene for a real user question or product operation, an evidence plate for truth-labelled product/evidence media with an adjacent text equivalent, and a boundary band for ownership or ordered state. Use a media object card only when a real product object, workflow, evidence figure, or action earns containment. Its media leads at useful scale; explicit `wide` + `standard` or `standard` + `wide` source order produces deliberate 7/5 or 5/7 rows, and all cards reflow to one reading-order column below 64rem. Use `crop` for replaced image/video media with known dimensions; it alone receives aspect and overflow geometry. Use `intrinsic` for content-aware CAD/workflow/HTML figures: neither the slot nor its child receives a shared minimum height, so content grows without clipping at every width. The media must provide accessible text or an adjacent structured equivalent.

`purpose` is an interaction discriminant. Evidence, product, and workflow cards reject `href` and remain motionless on hover. An action card requires one `href`; only its link surface receives bounded 200 ms transform feedback. Static focus-within may strengthen the edge without moving content. `presentation="dossier"` selects the same card system’s bounded light/dark dossier surface; it is not a second universal card primitive. Reserved-media placeholders are catalogue fixtures, not a production API.

Ordinary narrative stays in open flow. Do not use media object cards as empty text boxes, identical four-column tiles, nested cards, ornamental rails, fabricated interfaces, or border-only containment. The primitive supplies no gradient, glass, cyan structure, or publication-gate colour. Approved captures and W02 CAD systems diagrams enter through the `media` slot without a duplicate frame.

## Buttons and links

- `Button.tsx` exports `PrimaryButton`, `SecondaryButton`, `QuietButton`, `DangerButton`, and `ButtonProps`. Native button props add optional `isPending` and `pendingLabel`; the default type is `button`.
- `LinkButton.tsx` exports `LinkButton`, `PrimaryLinkButton`, `SecondaryLinkButton`, and `QuietLinkButton`. LinkButton appearance accepts `primary`, `secondary`, or `quiet`. Enabled links require `href`; disabled links render no `href` and leave the tab order.
- `IconButton.tsx` exports `IconButton` and `IconButtonProps`. A string `label` and visual children are required; a symbol never replaces written state/action context.
- `CopyButton.tsx` exports `CopyButton` and `CopyButtonProps`. The client control requires `value`, supports labels and success/error callbacks, and does not persist or log the value.
- `Tooltip.tsx` exports `Tooltip` and `TooltipProps`. It wraps one focusable trigger, requires stable `id` and `content`, and merges `aria-describedby`.

## Forms

- `Field.tsx` exports `Field`, `TextField`, and `InlineError`. Field requires `id`, `label`, and one direct control. `controlAfter` adds a sibling action without assigning the wrapper the control ID. TextField requires explicit `id`, `name`, and `autoComplete`.
- `PasswordField.tsx` exports `PasswordField`. Its purpose is `current` or `new`; the nested input is the only element with the field ID.
- `CodeField.tsx` exports `CodeField`. Its purpose is `one-time-code`, `recovery-code`, or `licence-key`, which configures autocomplete and input mode.
- `Checkbox.tsx` exports `Checkbox` with required `id`, `name`, and `label`.
- `RadioGroup.tsx` exports `RadioGroup`, a native fieldset/radio composition with stable option IDs and values.
- `Select.tsx` exports `Select` with required `id`, `name`, `label`, `autoComplete`, and typed options.
- `ErrorSummary.tsx` exports `ErrorSummary`, which links each `fieldId` and message and is focusable for post-submit recovery.

Errors set `aria-invalid`, `aria-errormessage`, and a merged `aria-describedby`. Labels remain visible and native autofill semantics are preserved.

## Feedback, evidence, and responsive records

- `Notice.tsx` exports `Notice`, `InfoNotice`, `SuccessNotice`, `WarningNotice`, and `DangerNotice`. Tone is `info`, `success`, `warning`, or `danger`; live urgency is `off`, `polite`, or `assertive`. Info/success use open bands; warning/danger are bounded escalation states.
- `StatusLabel.tsx` exports `StatusLabel` and `StatusState`. Canonical state is `neutral`, `info`, `authority`, `current`, `qualified`, `action-required`, or `failure`. `observed`, `success`, `warning`, `danger`, and `signal` remain one-cycle adapters. Info stays neutral and never borrows active blue or process indigo.
- `ProgressState.tsx` exports `ProgressState`, `DeterminateProgress`, and `IndeterminateProgress` as discriminated native progress states.
- `Skeleton.tsx` exports `Skeleton`, `SkeletonText`, `SkeletonBlock`, and `SkeletonCircle`. They are decorative and `aria-hidden`; the caller supplies `aria-busy`. Motion becomes static when reduced.
- `EvidenceList.tsx` exports `EvidenceList` for stable keyed evidence rows with distinct value, status, and detail.
- `ResponsiveRecords.tsx` exports `ResponsiveRecords`, `ResponsiveRecordColumn`, `ResponsiveRecordColumns`, and `ResponsiveRecordsProps`. It requires a non-empty column tuple, stable `getRowKey`, string headers, renderers, and accessible caption. Below 48rem the same native table becomes continuous labelled records without card wrappers.

Status colour is secondary to the written label and symbol. Publication gate amber is not a status tone.

## Sensitive presentation

- `Dialog.tsx` exports `Dialog` and `DialogProps`, a controlled native modal with Escape/backdrop policy, initial focus, and return focus.
- `MaskedSecret.tsx` exports `MaskedSecret` and `MaskedSecretProps`. Only the revealed state accepts the full value and requires `onMask`.
- `FreshAuthGate.tsx` exports `FreshAuthGate` and `FreshAuthGateProps`. Protected children mount only in the fresh state.
- `SensitiveActionDialog.tsx` exports `SensitiveActionDialog`, `DestructiveActionDialog`, and `SensitiveActionDialogProps`. This presentation-only shell requires keyed consequences, controlled open state, a caller confirmation callback, and safe-action initial focus.

These shells make no freshness, authorisation, licence, or mutation decision.

## Marketing compatibility adapters

The direct `marketing/` modules retain their established props and SSR output:

- `marketing/SignalAperture.tsx`: `SignalAperture`
- `marketing/ShortAnswerSlab.tsx`: `ShortAnswerSlab`
- `marketing/OperationalLedger.tsx`: `OperationalLedger`, `OperationalLedgerStep`
- `marketing/EvidenceChapter.tsx`: `CopyLeadingEvidenceChapter`, `MediaLeadingEvidenceChapter`, `EvidenceChapter`
- `marketing/ControlBoundaryMatrix.tsx`: `ControlBoundaryMatrix`
- `marketing/RequirementsTranscript.tsx`: `RequirementsTranscript`
- `marketing/ReleaseCTA.tsx`: `ReleaseCTA`

They render Gatehouse scene changes and continuous bands without cyan structure, aperture circles, five-column facts, compact record cards, or gradients. SignalAperture and its `signal` slot are naming compatibility only; new work composes Scene, EvidencePlate, and BoundaryBand. ReleaseCTA is the sole adapter that renders the publication-gate edge, so use it only for a real reviewed publication/commit gate.

## Commerce presentation

`PricePreview.tsx` exports `PricePreview`, `PlanSummary.tsx` exports `PlanSummary`, `PlanComparison.tsx` exports `PlanComparison`, and `CheckoutAction.tsx` exports `CheckoutAction`. These are generic loading/ready/unavailable/error presentation shells; W10 owns price, entitlement, checkout, and vendor truth.

## Catalogue integration

`catalogue/ComponentCatalogue.tsx` exports `ComponentCatalogue`. W00 owns the non-production `/component-catalogue` route and root stylesheet wiring. The root import is Tailwind first, then `@import "../styles/index.css";` exactly once. The route calls `notFound()` in production and uses `generateMetadata()` so production metadata contains robots only; development metadata adds title `Component catalogue`. A raw production response must be HTTP 404 and contain neither the catalogue marker/body nor serialized catalogue title.

Browser evidence runs with `IPXEASE_COMPONENT_CATALOGUE_URL` and `playwright test --config src/components/ui/catalogue/playwright.config.ts`.

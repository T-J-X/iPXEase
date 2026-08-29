# IPXEase UI primitive contract

Import components from their direct modules. There is intentionally no broad barrel export, so client-only controls do not pull unrelated code across a server boundary.

Import `src/styles/index.css` once from the shared root stylesheet. Feature code consumes semantic variables and named type roles, never raw palette values or page-local type scales.

## Layout

| Module          | Exports                                                                 | Contract                                                                                                                            |
| --------------- | ----------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| `Container.tsx` | `Container`, `PageContainer`, `WideContainer`, `ReadingContainer`       | `Container` accepts native `div` props and `size?: "page" \| "wide" \| "reading"`.                                                  |
| `Section.tsx`   | `Section`, `EditorialSection`, `AccountSection`                         | `Section` accepts native `section` props and `surface?: "plain" \| "contrast" \| "signal-edge" \| "account"`.                       |
| `Stack.tsx`     | `Stack`, `CompactStack`, `ControlStack`, `ContentStack`, `SectionStack` | `gap?: "compact" \| "control" \| "content" \| "section"`.                                                                           |
| `Cluster.tsx`   | `Cluster`                                                               | `gap?: "compact" \| "control" \| "content"`, `align?: "start" \| "center" \| "end"`, and `justify?: "start" \| "between" \| "end"`. |
| `Grid.tsx`      | `Grid`, `AutoGrid`, `SplitGrid`, `EditorialGrid`, `RecordGrid`          | `layout?: "auto" \| "split" \| "editorial" \| "records"`.                                                                           |
| `Divider.tsx`   | `Divider`                                                               | A decorative or labelled native `hr`, depending on the supplied native props.                                                       |
| `TypeBreak.tsx` | `TypeBreak`, `CompactBreak`, `TabletBreak`, `DesktopBreak`, `WideBreak` | Reviewed editorial break hooks. They are hidden outside their named range.                                                          |

`Container` uses `--ipx-gutter`, `--ipx-canvas`, and `--ipx-reading`. Grid layouts start as one column, `split` and `records` expand at 48rem, and `editorial` expands to twelve tracks at 64rem.

## Buttons and links

| Module           | Exports                                                                          | Contract                                                                                                                                                                                                  |
| ---------------- | -------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Button.tsx`     | `PrimaryButton`, `SecondaryButton`, `QuietButton`, `DangerButton`, `ButtonProps` | Native button props plus `isPending?: boolean` and `pendingLabel?: string`. The default type is `button`; pending disables the control and announces status.                                              |
| `LinkButton.tsx` | `LinkButton`, `PrimaryLinkButton`, `SecondaryLinkButton`, `QuietLinkButton`      | Native anchor props. Enabled links require `href`; disabled links reject click handlers, render no `href`, and leave the tab order. `LinkButton` adds `appearance?: "primary" \| "secondary" \| "quiet"`. |
| `IconButton.tsx` | `IconButton`, `IconButtonProps`                                                  | Native button props with required `label: string` and visual `children`.                                                                                                                                  |
| `CopyButton.tsx` | `CopyButton`, `CopyButtonProps`                                                  | Client component with required `value: string`, optional labels, and success/error callbacks. It does not log or persist the value.                                                                       |
| `Tooltip.tsx`    | `Tooltip`, `TooltipProps`                                                        | Wrap one focusable trigger. Requires a stable `id` and `content`; merges `aria-describedby` and appears on hover or focus.                                                                                |

## Forms

| Module              | Exports                             | Contract                                                                                                                                                                                                                                  |
| ------------------- | ----------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Field.tsx`         | `Field`, `TextField`, `InlineError` | `Field` requires `id`, `label`, and one direct control element. `controlAfter` places a sibling action around that direct control without cloning an ID onto the wrapper. `TextField` requires explicit `id`, `name`, and `autoComplete`. |
| `PasswordField.tsx` | `PasswordField`                     | Client component with `purpose: "current" \| "new"`; the native input remains the only element with the field ID.                                                                                                                         |
| `CodeField.tsx`     | `CodeField`                         | Requires `purpose: "one-time-code" \| "recovery-code" \| "licence-key"`; configures autocomplete and input mode by purpose.                                                                                                               |
| `Checkbox.tsx`      | `Checkbox`                          | Requires explicit `id`, `name`, and `label`; accepts hint, error, and native checkbox props.                                                                                                                                              |
| `RadioGroup.tsx`    | `RadioGroup`                        | Native fieldset and radio controls with required stable option IDs and values, descriptions, disabled states, and controlled or default value.                                                                                            |
| `Select.tsx`        | `Select`                            | Requires `id`, `name`, `label`, `autoComplete`, and typed options.                                                                                                                                                                        |
| `ErrorSummary.tsx`  | `ErrorSummary`                      | Receives `{ fieldId, message }[]`; links each error to its field and is focusable for post-submit recovery. `headingLevel?: "h2" \| "h3" \| "h4"` preserves the consumer outline.                                                         |

All field errors set `aria-invalid`, `aria-errormessage`, and a merged `aria-describedby`. Labels remain visible. Password and code fields disable capitalization and spelling correction where appropriate.

## Feedback and records

| Module                  | Exports                                                                                            | Contract                                                                                                                                                                                                                   |
| ----------------------- | -------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Notice.tsx`            | `Notice`, `InfoNotice`, `SuccessNotice`, `WarningNotice`, `DangerNotice`                           | `tone?: "info" \| "success" \| "warning" \| "danger"`; `live?: "off" \| "polite" \| "assertive"`; required `title`; optional action.                                                                                       |
| `StatusLabel.tsx`       | `StatusLabel`                                                                                      | Required `label`; optional `detail`; `state?: "neutral" \| "signal" \| "success" \| "warning" \| "danger"`; `live?: "off" \| "polite"`.                                                                                    |
| `ProgressState.tsx`     | `ProgressState`, `DeterminateProgress`, `IndeterminateProgress`                                    | Discriminated determinate and indeterminate native progress states.                                                                                                                                                        |
| `Skeleton.tsx`          | `Skeleton`, `SkeletonText`, `SkeletonBlock`, `SkeletonCircle`                                      | Decorative and `aria-hidden`; the caller supplies an `aria-busy` status container. Animation becomes static in reduced motion.                                                                                             |
| `EvidenceList.tsx`      | `EvidenceList`                                                                                     | Receives stable keyed evidence items with separate value, status, and detail fields.                                                                                                                                       |
| `ResponsiveRecords.tsx` | `ResponsiveRecords`, `ResponsiveRecordColumn`, `ResponsiveRecordColumns`, `ResponsiveRecordsProps` | Generic rows, a non-empty column tuple, stable `getRowKey`, string headers, cell renderers, and an accessible caption. Below 48rem the same table becomes labelled visual records without changing native table semantics. |

## Sensitive presentation

| Module                      | Exports                                                                          | Contract                                                                                                                                                                           |
| --------------------------- | -------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Dialog.tsx`                | `Dialog`, `DialogProps`                                                          | Controlled native modal dialog with title, optional description/body/actions, Escape and optional backdrop dismissal, initial focus, and return focus.                             |
| `MaskedSecret.tsx`          | `MaskedSecret`, `MaskedSecretProps`                                              | Discriminated `masked`, `pending`, `revealed`, and `error` states. Only `revealed` accepts the full `value`, and it requires `onMask`.                                             |
| `FreshAuthGate.tsx`         | `FreshAuthGate`, `FreshAuthGateProps`                                            | Discriminated `fresh`, `required`, `pending`, and `error` states. Protected `children` are accepted and mounted only in `fresh`.                                                   |
| `SensitiveActionDialog.tsx` | `SensitiveActionDialog`, `DestructiveActionDialog`, `SensitiveActionDialogProps` | Presentation-only confirmation shell. Requires stable keyed consequences, controlled open state, and a caller-owned confirmation callback. The safe action receives initial focus. |

These components do not make freshness, authorisation, licence, or mutation decisions. Keep protected values out of masked-state props, logs, telemetry, URL state, and persistent browser storage.

## Marketing structures

The `marketing/` subtree exports seven distinct composition contracts:

- `SignalAperture`
- `ShortAnswerSlab`
- `OperationalLedger` and `OperationalLedgerStep`
- `CopyLeadingEvidenceChapter`, `MediaLeadingEvidenceChapter`, and `EvidenceChapter`
- `ControlBoundaryMatrix`
- `RequirementsTranscript`
- `ReleaseCTA`

The structures expose content and media slots instead of fixed screenshot geometry. Their content remains visible with JavaScript and motion disabled. Components that own a heading accept a bounded `headingLevel` so the consumer preserves the route outline.

## Commerce presentation

`PricePreview`, `PlanSummary`, `PlanComparison`, and `CheckoutAction` are generic presentation shells for W10. They contain no price source, entitlement, checkout, or vendor logic. Loading, ready, unavailable, and error states are explicit discriminated unions.

## Semantic variables

Core public colour variables:

- `--ipx-color-page`, `--ipx-color-page-raised`
- `--ipx-color-surface`, `--ipx-color-surface-raised`, `--ipx-color-surface-hover`
- `--ipx-color-text`, `--ipx-color-text-muted`, `--ipx-color-text-subtle`
- `--ipx-color-border`, `--ipx-color-border-strong`, `--ipx-color-focus`
- `--ipx-color-signal`, `--ipx-color-selection`, `--ipx-color-atmosphere`
- `--ipx-color-success`, `--ipx-color-warning`, `--ipx-color-danger`

Public type and layout variables:

- `--ipx-font-sans`, `--ipx-font-mono`
- `--ipx-type-display-*`, `--ipx-type-title-*`, `--ipx-type-heading-*`, `--ipx-type-deck-*`
- `--ipx-type-body-*`, `--ipx-type-label-*`, `--ipx-type-telemetry-*`, `--ipx-type-data-*`
- `--ipx-space-0` through `--ipx-space-9`
- `--ipx-radius-control`, `--ipx-radius-group`, `--ipx-radius-panel`, `--ipx-radius-media`, `--ipx-radius-pill`
- `--ipx-gutter`, `--ipx-canvas`, `--ipx-reading`, `--ipx-measure-compact`, `--ipx-control-min`

Typed semantic, component, spacing, layout, shape, motion, and type maps—and their exact variable unions—are exported by `src/styles/tokens.ts`. Together they cover every public variable listed in `src/styles/TOKENS.md`. Raw `--ipx-ink-*`, `--ipx-graphite-*`, and pigment variables are private construction values.

## Catalogue integration

`catalogue/ComponentCatalogue.tsx` exports the route-ready `ComponentCatalogue`. W01 must assign and wire the non-production route, then set `IPXEASE_COMPONENT_CATALOGUE_URL` when running `playwright test --config src/components/ui/catalogue/playwright.config.ts`. The Playwright-only filename and local config keep the browser suite outside Vitest discovery. The browser suite stays skipped until that producer seam exists; a skipped integration check is not a pass.

/** Public semantic CSS variables for typed inline-style and integration seams. */
export const semanticTokens = {
  action: "--ipx-color-action",
  actionHover: "--ipx-color-action-hover",
  actionPressed: "--ipx-color-action-pressed",
  actionRequired: "--ipx-color-action-required",
  activeEdge: "--ipx-color-active-edge",
  activeSurface: "--ipx-color-active-surface",
  activeText: "--ipx-color-active-text",
  atmosphere: "--ipx-color-atmosphere",
  backdrop: "--ipx-color-backdrop",
  border: "--ipx-color-border",
  borderStrong: "--ipx-color-border-strong",
  danger: "--ipx-color-danger",
  dossierElevated: "--ipx-color-dossier-elevated",
  earnedSurface: "--ipx-color-earned-surface",
  evidencePlate: "--ipx-color-evidence-plate",
  evidencePlateMuted: "--ipx-color-evidence-plate-muted",
  evidencePlateRaised: "--ipx-color-evidence-plate-raised",
  evidencePlateText: "--ipx-color-evidence-plate-text",
  fieldAutofill: "--ipx-field-autofill",
  failure: "--ipx-color-failure",
  focus: "--ipx-color-focus",
  frostedEdge: "--ipx-color-frosted-edge",
  frostedSurface: "--ipx-color-frosted-surface",
  frostedSurfaceOpaque: "--ipx-color-frosted-surface-opaque",
  link: "--ipx-color-link",
  mediaActivePath: "--ipx-color-media-active-path",
  mediaSurface: "--ipx-color-media-surface",
  onAction: "--ipx-color-on-action",
  onDanger: "--ipx-color-on-danger",
  onFailure: "--ipx-color-on-failure",
  onPublicationGate: "--ipx-color-on-publication-gate",
  onSceneLight: "--ipx-color-on-scene-light",
  onSceneLightMuted: "--ipx-color-on-scene-light-muted",
  onSceneNearBlack: "--ipx-color-on-scene-near-black",
  onSceneNearBlackMuted: "--ipx-color-on-scene-near-black-muted",
  onSelection: "--ipx-color-on-selection",
  onSignal: "--ipx-color-on-signal",
  page: "--ipx-color-page",
  pageRaised: "--ipx-color-page-raised",
  processIndigo: "--ipx-color-process-indigo",
  publicationGate: "--ipx-color-publication-gate",
  qualified: "--ipx-color-qualified",
  ruleBoundary: "--ipx-color-rule-boundary",
  ruleData: "--ipx-color-rule-data",
  sceneAtmosphere: "--ipx-color-scene-atmosphere",
  sceneLight: "--ipx-color-scene-light",
  sceneNearBlack: "--ipx-color-scene-near-black",
  sceneWhite: "--ipx-color-scene-white",
  selection: "--ipx-color-selection",
  signal: "--ipx-color-signal",
  statusDanger: "--ipx-color-status-danger",
  statusInfo: "--ipx-color-status-info",
  statusObserved: "--ipx-color-status-observed",
  statusSuccess: "--ipx-color-status-success",
  statusWarning: "--ipx-color-status-warning",
  success: "--ipx-color-success",
  surface: "--ipx-color-surface",
  surfaceHover: "--ipx-color-surface-hover",
  surfaceRaised: "--ipx-color-surface-raised",
  surfaceTranslucent: "--ipx-surface-translucent",
  text: "--ipx-color-text",
  textMuted: "--ipx-color-text-muted",
  textSubtle: "--ipx-color-text-subtle",
  currentSignal: "--ipx-color-current-signal",
  warning: "--ipx-color-warning",
} as const;

export const componentTokens = {
  buttonBorder: "--ipx-button-border",
  buttonDangerBackground: "--ipx-button-danger-bg",
  buttonDangerText: "--ipx-button-danger-text",
  buttonPrimaryBackground: "--ipx-button-primary-bg",
  buttonPrimaryText: "--ipx-button-primary-text",
  buttonQuietBackground: "--ipx-button-quiet-bg",
  buttonQuietText: "--ipx-button-quiet-text",
  buttonSecondaryBackground: "--ipx-button-secondary-bg",
  buttonSecondaryText: "--ipx-button-secondary-text",
  fieldBackground: "--ipx-field-bg",
  fieldBorder: "--ipx-field-border",
  fieldError: "--ipx-field-error",
  fieldPlaceholder: "--ipx-field-placeholder",
  fieldText: "--ipx-field-text",
  noticeDanger: "--ipx-notice-danger",
  noticeInfo: "--ipx-notice-info",
  noticeSuccess: "--ipx-notice-success",
  noticeWarning: "--ipx-notice-warning",
} as const;

export const spacingTokens = {
  bandRow: "--ipx-space-band-row",
  sceneCompact: "--ipx-space-scene-compact",
  sceneMajor: "--ipx-space-scene-major",
  space0: "--ipx-space-0",
  space1: "--ipx-space-1",
  space2: "--ipx-space-2",
  space3: "--ipx-space-3",
  space4: "--ipx-space-4",
  space5: "--ipx-space-5",
  space6: "--ipx-space-6",
  space7: "--ipx-space-7",
  space8: "--ipx-space-8",
  space9: "--ipx-space-9",
} as const;

export const layoutTokens = {
  canvas: "--ipx-canvas",
  controlMinimum: "--ipx-control-min",
  evidencePlateMaximum: "--ipx-evidence-plate-max",
  gutter: "--ipx-gutter",
  measureCompact: "--ipx-measure-compact",
  reading: "--ipx-reading",
} as const;

export const shapeTokens = {
  borderEmphasis: "--ipx-border-emphasis",
  borderHairline: "--ipx-border-hairline",
  borderPublicationGate: "--ipx-border-publication-gate",
  radiusControl: "--ipx-radius-control",
  radiusEarnedCard: "--ipx-radius-earned-card",
  radiusEarnedFeature: "--ipx-radius-earned-feature",
  radiusGroup: "--ipx-radius-group",
  radiusMedia: "--ipx-radius-media",
  radiusPanel: "--ipx-radius-panel",
  radiusPill: "--ipx-radius-pill",
  shadowDialog: "--ipx-shadow-dialog",
  shadowEarnedAmbient: "--ipx-shadow-earned-ambient",
  shadowEarnedCard: "--ipx-shadow-earned-card",
  shadowEarnedKey: "--ipx-shadow-earned-key",
  shadowRaised: "--ipx-shadow-raised",
} as const;

export const motionTokens = {
  durationBase: "--ipx-duration-base",
  durationCalm: "--ipx-duration-calm",
  durationInstant: "--ipx-duration-instant",
  durationQuick: "--ipx-duration-quick",
  easeEnter: "--ipx-ease-enter",
  easeExit: "--ipx-ease-exit",
  easeStandard: "--ipx-ease-standard",
} as const;

export const typeTokens = {
  bodyLeading: "--ipx-type-body-leading",
  bodySize: "--ipx-type-body-size",
  bodyTracking: "--ipx-type-body-tracking",
  bodyWeight: "--ipx-type-body-weight",
  dataLeading: "--ipx-type-data-leading",
  dataSize: "--ipx-type-data-size",
  dataTracking: "--ipx-type-data-tracking",
  dataWeight: "--ipx-type-data-weight",
  deckLeading: "--ipx-type-deck-leading",
  deckSize: "--ipx-type-deck-size",
  deckTracking: "--ipx-type-deck-tracking",
  deckWeight: "--ipx-type-deck-weight",
  displayLeading: "--ipx-type-display-leading",
  displaySize: "--ipx-type-display-size",
  displayTracking: "--ipx-type-display-tracking",
  displayWeight: "--ipx-type-display-weight",
  fontMono: "--ipx-font-mono",
  fontSans: "--ipx-font-sans",
  headingLeading: "--ipx-type-heading-leading",
  headingSize: "--ipx-type-heading-size",
  headingTracking: "--ipx-type-heading-tracking",
  headingWeight: "--ipx-type-heading-weight",
  labelLeading: "--ipx-type-label-leading",
  labelSize: "--ipx-type-label-size",
  labelTracking: "--ipx-type-label-tracking",
  labelWeight: "--ipx-type-label-weight",
  telemetryLeading: "--ipx-type-telemetry-leading",
  telemetrySize: "--ipx-type-telemetry-size",
  telemetryTracking: "--ipx-type-telemetry-tracking",
  telemetryWeight: "--ipx-type-telemetry-weight",
  titleLeading: "--ipx-type-title-leading",
  titleSize: "--ipx-type-title-size",
  titleTracking: "--ipx-type-title-tracking",
  titleWeight: "--ipx-type-title-weight",
} as const;

export type SemanticTokenName = keyof typeof semanticTokens;
export type SemanticTokenVariable = (typeof semanticTokens)[SemanticTokenName];
export type ComponentTokenName = keyof typeof componentTokens;
export type ComponentTokenVariable = (typeof componentTokens)[ComponentTokenName];
export type SpacingTokenName = keyof typeof spacingTokens;
export type SpacingTokenVariable = (typeof spacingTokens)[SpacingTokenName];
export type LayoutTokenName = keyof typeof layoutTokens;
export type LayoutTokenVariable = (typeof layoutTokens)[LayoutTokenName];
export type ShapeTokenName = keyof typeof shapeTokens;
export type ShapeTokenVariable = (typeof shapeTokens)[ShapeTokenName];
export type MotionTokenName = keyof typeof motionTokens;
export type MotionTokenVariable = (typeof motionTokens)[MotionTokenName];
export type TypeTokenName = keyof typeof typeTokens;
export type TypeTokenVariable = (typeof typeTokens)[TypeTokenName];

export type PublicTokenVariable =
  | SemanticTokenVariable
  | ComponentTokenVariable
  | SpacingTokenVariable
  | LayoutTokenVariable
  | ShapeTokenVariable
  | MotionTokenVariable
  | TypeTokenVariable;

export const publicTokenVariables = [
  ...Object.values(semanticTokens),
  ...Object.values(componentTokens),
  ...Object.values(spacingTokens),
  ...Object.values(layoutTokens),
  ...Object.values(shapeTokens),
  ...Object.values(motionTokens),
  ...Object.values(typeTokens),
] as const satisfies readonly PublicTokenVariable[];

export function tokenValue(token: PublicTokenVariable): `var(${PublicTokenVariable})` {
  return `var(${token})`;
}

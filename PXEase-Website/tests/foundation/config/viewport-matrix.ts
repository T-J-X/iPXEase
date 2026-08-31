export interface ViewportDefinition {
  readonly id: string;
  readonly label: string;
  readonly width: number;
  readonly height: number;
  readonly className: "phone" | "phone-landscape" | "tablet" | "laptop" | "desktop";
}

/** Complete automated viewport matrix from docs/09. */
export const viewportMatrix = [
  { id: "smallest", label: "smallest supported", width: 320, height: 568, className: "phone" },
  { id: "compact-phone", label: "compact phone", width: 360, height: 800, className: "phone" },
  { id: "modern-phone", label: "modern phone", width: 390, height: 844, className: "phone" },
  { id: "large-phone", label: "large phone", width: 430, height: 932, className: "phone" },
  {
    id: "phone-landscape",
    label: "phone landscape",
    width: 844,
    height: 390,
    className: "phone-landscape",
  },
  { id: "small-tablet", label: "small tablet", width: 768, height: 1024, className: "tablet" },
  {
    id: "tablet-landscape",
    label: "tablet landscape",
    width: 1024,
    height: 768,
    className: "tablet",
  },
  { id: "small-laptop", label: "small laptop", width: 1280, height: 720, className: "laptop" },
  { id: "desktop", label: "standard desktop", width: 1440, height: 900, className: "desktop" },
  { id: "large-desktop", label: "large desktop", width: 1920, height: 1080, className: "desktop" },
  {
    id: "ultrawide",
    label: "ultrawide bound check",
    width: 2560,
    height: 1440,
    className: "desktop",
  },
] as const satisfies readonly ViewportDefinition[];

export const reflowMatrix = [
  { id: "zoom-200", zoomPercent: 200, baseWidth: 1280, effectiveWidth: 640 },
  { id: "zoom-400", zoomPercent: 400, baseWidth: 1280, effectiveWidth: 320 },
] as const;

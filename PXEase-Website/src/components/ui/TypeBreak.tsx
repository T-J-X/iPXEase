export type TypeBreakProps = {
  at: "compact" | "tablet" | "desktop" | "wide";
};

export function TypeBreak({ at }: TypeBreakProps) {
  return <br aria-hidden="true" data-ipx-break={at} />;
}

export function CompactBreak() {
  return <TypeBreak at="compact" />;
}

export function TabletBreak() {
  return <TypeBreak at="tablet" />;
}

export function DesktopBreak() {
  return <TypeBreak at="desktop" />;
}

export function WideBreak() {
  return <TypeBreak at="wide" />;
}

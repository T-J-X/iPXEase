export interface BootSignalRuntimeSnapshot {
  activeAnimations: number;
  clientMarkers: number;
  transientStyles: number;
}

const TRANSIENT_TARGET_SELECTOR = "[data-boot-hardware-context], [data-boot-acquisition-segment]";

function hasTransientInlineStyle(element: HTMLElement): boolean {
  return Boolean(
    element.style.transform ||
    element.style.opacity ||
    element.style.transformOrigin ||
    element.style.willChange,
  );
}

export function inspectBootSignalRuntime(
  root: HTMLElement,
  getActiveAnimationCount: (targets: readonly HTMLElement[]) => number,
): BootSignalRuntimeSnapshot {
  const targets = Array.from(root.querySelectorAll<HTMLElement>(TRANSIENT_TARGET_SELECTOR));

  return {
    activeAnimations: getActiveAnimationCount(targets),
    clientMarkers: root.hasAttribute("data-boot-motion-client") ? 1 : 0,
    transientStyles: targets.filter(hasTransientInlineStyle).length,
  };
}

export function reportBootSignalRuntimeLeaks(
  rootId: string,
  snapshot: BootSignalRuntimeSnapshot,
): void {
  if (
    process.env.NODE_ENV === "production" ||
    (snapshot.activeAnimations === 0 &&
      snapshot.clientMarkers === 0 &&
      snapshot.transientStyles === 0)
  ) {
    return;
  }

  // oxlint-disable-next-line no-console -- Non-production lifecycle diagnostics are required.
  console.warn(
    `[BootSignalNarrative] Runtime cleanup retained state for ${rootId}: ${snapshot.activeAnimations} animation(s), ${snapshot.clientMarkers} marker(s), ${snapshot.transientStyles} styled target(s).`,
  );
}

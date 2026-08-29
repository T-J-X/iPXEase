// cspell:words vars
export interface TriggerDiagnostic {
  vars?: {
    id?: string | number;
  };
}

export function collectBootSignalTriggers<T extends TriggerDiagnostic>(
  triggers: readonly T[],
  triggerId: string,
): T[] {
  return triggers.filter((trigger) => trigger.vars?.id === triggerId);
}

export function findRetainedBootSignalTriggers<T>(
  ownedBeforeCleanup: readonly T[],
  currentTriggers: readonly T[],
): T[] {
  const current = new Set(currentTriggers);
  return ownedBeforeCleanup.filter((trigger) => current.has(trigger));
}

export function reportBootSignalTriggerLeaks<T extends TriggerDiagnostic>(
  triggerId: string,
  ownedBeforeCleanup: readonly T[],
  getCurrentTriggers: () => readonly T[],
): void {
  if (process.env.NODE_ENV === "production" || ownedBeforeCleanup.length === 0) {
    return;
  }

  queueMicrotask(() => {
    const retained = findRetainedBootSignalTriggers(ownedBeforeCleanup, getCurrentTriggers());

    if (retained.length === 0) {
      return;
    }

    // oxlint-disable-next-line no-console -- Non-production leak diagnostics are an explicit W11 requirement.
    console.warn(
      `[BootSignalNarrative] ${retained.length} ScrollTrigger instance(s) retained after cleanup for ${triggerId}.`,
    );
  });
}

export const CLIENT_DIAGNOSTIC_EVENT = "ipxease:client-diagnostic" as const;

const MAX_CLIENT_DIAGNOSTIC_COUNT = 10_000;

interface ClientDiagnosticInput {
  readonly code: "boot_signal_cleanup_leak";
  readonly counts: {
    readonly activeAnimations: number;
    readonly clientMarkers: number;
    readonly transientStyles: number;
  };
}

interface ClientDiagnosticDetail extends ClientDiagnosticInput {
  readonly schemaVersion: 1;
  readonly component: "ui";
  readonly severity: "warning";
}

function clientDiagnosticsEnabled(): boolean {
  try {
    return process.env.NODE_ENV === "development" || process.env.NODE_ENV === "test";
  } catch {
    return false;
  }
}

function isBoundedCount(value: unknown): value is number {
  return (
    typeof value === "number" &&
    Number.isSafeInteger(value) &&
    value >= 0 &&
    value <= MAX_CLIENT_DIAGNOSTIC_COUNT
  );
}

function createClientDiagnosticDetail(
  input: ClientDiagnosticInput,
): Readonly<ClientDiagnosticDetail> | undefined {
  try {
    if (input.code !== "boot_signal_cleanup_leak") return undefined;

    const source = input.counts;
    const activeAnimations = source.activeAnimations;
    const clientMarkers = source.clientMarkers;
    const transientStyles = source.transientStyles;

    if (
      !isBoundedCount(activeAnimations) ||
      !isBoundedCount(clientMarkers) ||
      !isBoundedCount(transientStyles) ||
      (activeAnimations === 0 && clientMarkers === 0 && transientStyles === 0)
    ) {
      return undefined;
    }

    const counts = Object.freeze({
      activeAnimations,
      clientMarkers,
      transientStyles,
    });

    return Object.freeze({
      schemaVersion: 1,
      component: "ui",
      severity: "warning",
      code: "boot_signal_cleanup_leak",
      counts,
    });
  } catch {
    return undefined;
  }
}

/**
 * Reports a fixed, local-only development diagnostic. The browser event is
 * never a production, analytics, persistence, or remote-reporting boundary.
 */
export function reportClientDiagnostic(input: ClientDiagnosticInput): void {
  if (!clientDiagnosticsEnabled()) return;

  try {
    const detail = createClientDiagnosticDetail(input);
    if (!detail || typeof window === "undefined") return;

    const BrowserCustomEvent = window.CustomEvent;
    if (typeof BrowserCustomEvent !== "function") return;

    const event = new BrowserCustomEvent(CLIENT_DIAGNOSTIC_EVENT, {
      bubbles: false,
      cancelable: false,
      composed: false,
      detail,
    });

    window.dispatchEvent(event);
  } catch {
    // Development diagnostics must never affect application cleanup.
  }
}

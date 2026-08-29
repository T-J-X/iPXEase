import type { NormalizedPaddleEvent, ProjectionCursor } from "./types";

function instant(value: string): number {
  const parsed = Date.parse(value);
  if (!Number.isFinite(parsed)) throw new TypeError("Invalid event timestamp");
  return parsed;
}

export function cursorForEvent(event: NormalizedPaddleEvent): ProjectionCursor {
  return {
    occurredAt: event.occurredAt,
    resourceUpdatedAt: event.resource.updatedAt,
    eventId: event.eventId,
  };
}

/**
 * Paddle delivery order is not authoritative. Resource updated_at wins when
 * present, then event occurred_at, then the stable event id breaks exact ties.
 */
export function compareProjectionCursors(
  a: ProjectionCursor,
  b: ProjectionCursor,
): number {
  const aResource =
    a.resourceUpdatedAt === null ? null : instant(a.resourceUpdatedAt);
  const bResource =
    b.resourceUpdatedAt === null ? null : instant(b.resourceUpdatedAt);

  if (aResource !== null || bResource !== null) {
    const aComparable = aResource ?? instant(a.occurredAt);
    const bComparable = bResource ?? instant(b.occurredAt);
    if (aComparable !== bComparable) return aComparable < bComparable ? -1 : 1;
  }

  const aOccurred = instant(a.occurredAt);
  const bOccurred = instant(b.occurredAt);
  if (aOccurred !== bOccurred) return aOccurred < bOccurred ? -1 : 1;
  return a.eventId.localeCompare(b.eventId);
}

export function eventCanAdvanceProjection(
  current: ProjectionCursor | null,
  incoming: NormalizedPaddleEvent,
): boolean {
  return (
    current === null ||
    compareProjectionCursors(current, cursorForEvent(incoming)) < 0
  );
}

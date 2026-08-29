// oxlint-disable-next-line import/no-unassigned-import -- Next.js compile-time server boundary marker.
import "server-only";

export function enforceLicensingServerOnly(): void {
  // Importing this function carries the server-only marker into each module.
}

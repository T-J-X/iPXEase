import "server-only";

export function enforceLicensingServerOnly(): void {
  // Importing this function carries the server-only marker into each module.
}

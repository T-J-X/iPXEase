import "server-only";

import { revalidatePath } from "next/cache";

export function refreshAccountPaths(paths: readonly string[]) {
  for (const path of paths) {
    try {
      revalidatePath(path);
    } catch {
      // The producer success remains authoritative if UI invalidation fails.
    }
  }
}

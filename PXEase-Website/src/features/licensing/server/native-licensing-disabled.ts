// cspell:words nosniff

import { enforceLicensingServerOnly } from "./only";
enforceLicensingServerOnly();

export function disabledNativeLicensingResponse(): Response {
  return new Response(null, {
    status: 404,
    headers: {
      "Cache-Control": "private, no-store, max-age=0",
      "X-Content-Type-Options": "nosniff",
    },
  });
}

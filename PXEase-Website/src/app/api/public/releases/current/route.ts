// cspell:words noarchive

import { getCurrentRelease } from "@/features/releases/public/get-current-release";

const PUBLIC_RELEASE_HEADERS = Object.freeze({
  "Cache-Control": "public, max-age=0, must-revalidate",
  "CDN-Cache-Control": "no-store",
  "Content-Type": "application/json; charset=utf-8",
  "Referrer-Policy": "no-referrer",
  "Vercel-CDN-Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
  "X-Robots-Tag": "noindex, nofollow, noarchive",
} as const);

const DEGRADED_RELEASE_HEADERS = Object.freeze({
  ...PUBLIC_RELEASE_HEADERS,
  "Cache-Control": "private, no-store, max-age=0, must-revalidate",
  "CDN-Cache-Control": "no-store",
  "Vercel-CDN-Cache-Control": "no-store",
} as const);

async function respond(request: Request, head: boolean): Promise<Response> {
  let url: URL;
  try {
    url = new URL(request.url);
  } catch {
    return new Response(head ? null : JSON.stringify({ state: "degraded" }), {
      status: 400,
      headers: DEGRADED_RELEASE_HEADERS,
    });
  }
  if (url.search !== "" || url.username !== "" || url.password !== "") {
    return new Response(head ? null : JSON.stringify({ state: "degraded" }), {
      status: 400,
      headers: DEGRADED_RELEASE_HEADERS,
    });
  }
  let release: Awaited<ReturnType<typeof getCurrentRelease>>;
  try {
    release = await getCurrentRelease();
  } catch {
    release = { state: "degraded" } as const;
  }
  return new Response(head ? null : JSON.stringify(release), {
    status: release.state === "degraded" ? 503 : 200,
    headers: release.state === "degraded" ? DEGRADED_RELEASE_HEADERS : PUBLIC_RELEASE_HEADERS,
  });
}

export function GET(request: Request): Promise<Response> {
  return respond(request, false);
}

export function HEAD(request: Request): Promise<Response> {
  return respond(request, true);
}

// cspell:words noarchive unsatisfiable

import { releaseArtifactEtag, type ReleaseArtifactIdentity } from "../domain/release-manifest";
import { expectedArtifactContentDisposition } from "../storage/release-artifact-access";
import type { ByteRangeDecision } from "./byte-range";

export function buildArtifactDownloadHeaders(
  artifact: ReleaseArtifactIdentity,
  range: Extract<ByteRangeDecision, { state: "full" | "partial" }>,
): Headers {
  const headers = new Headers({
    "Accept-Ranges": "bytes",
    "Cache-Control": "private, no-store, max-age=0, must-revalidate",
    "CDN-Cache-Control": "no-store",
    "Content-Disposition": expectedArtifactContentDisposition(artifact.fileName),
    "Content-Type": artifact.contentType,
    "Cross-Origin-Resource-Policy": "same-origin",
    "Referrer-Policy": "no-referrer",
    "X-Content-Type-Options": "nosniff",
    "X-Robots-Tag": "noindex, nofollow, noarchive, nosnippet",
    ETag: releaseArtifactEtag(artifact.sha256),
    Expires: "0",
    Pragma: "no-cache",
    Vary: "Cookie, Authorization, Range",
    "Vercel-CDN-Cache-Control": "no-store",
  });
  if (range.state === "partial") {
    headers.set("Content-Length", String(range.length));
    headers.set("Content-Range", range.contentRange);
  } else {
    headers.set("Content-Length", String(artifact.sizeBytes));
  }
  return headers;
}

export function buildUnsatisfiableRangeHeaders(totalSize: number): Headers {
  return new Headers({
    "Accept-Ranges": "bytes",
    "Cache-Control": "private, no-store",
    "CDN-Cache-Control": "no-store",
    "Content-Range": `bytes */${totalSize}`,
    "Cross-Origin-Resource-Policy": "same-origin",
    "Referrer-Policy": "no-referrer",
    Vary: "Cookie, Authorization, Range",
    "Vercel-CDN-Cache-Control": "no-store",
    "X-Content-Type-Options": "nosniff",
    "X-Robots-Tag": "noindex, nofollow, noarchive, nosnippet",
  });
}

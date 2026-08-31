import type { Metadata } from "next";

import { getRouteMetadata } from "@/content/seo";
import type { RouteId } from "@/content/routes";

export function createRouteMetadata(routeId: RouteId): Metadata {
  const source = getRouteMetadata(routeId);

  return {
    title: source.title,
    description: source.description,
    ...(source.canonical ? { alternates: { canonical: source.canonical } } : {}),
    robots: {
      index: source.robots.index,
      follow: source.robots.follow,
    },
    openGraph: {
      title: source.openGraph.title,
      description: source.openGraph.description,
      type: source.openGraph.type,
      ...(source.canonical ? { url: source.canonical } : {}),
    },
  };
}

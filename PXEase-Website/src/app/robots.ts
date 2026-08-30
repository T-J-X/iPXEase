import type { MetadataRoute } from "next";

import { robotsSource } from "@/content/seo";

export default function robots(): MetadataRoute.Robots {
  const { allow, disallow, userAgent } = robotsSource;

  return {
    rules: {
      allow,
      disallow,
      userAgent,
    },
  };
}

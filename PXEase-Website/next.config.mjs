import createBundleAnalyzer from "@next/bundle-analyzer";
import createMDX from "@next/mdx";

const withBundleAnalyzer = createBundleAnalyzer({
  enabled: process.env.ANALYZE === "true",
  openAnalyzer: false,
});

const withMDX = createMDX({
  extension: /\.mdx?$/,
});

const cspReportUri = process.env.CSP_REPORT_URI?.trim();

if (cspReportUri && !cspReportUri.startsWith("/")) {
  throw new Error("CSP_REPORT_URI must be a same-origin path beginning with '/'.");
}

const contentSecurityPolicy = [
  "default-src 'self'",
  "base-uri 'none'",
  "child-src 'self'",
  "connect-src 'self'",
  "font-src 'self'",
  "form-action 'self'",
  "frame-ancestors 'none'",
  "frame-src 'none'",
  "img-src 'self' data: blob:",
  "manifest-src 'self'",
  "media-src 'self'",
  "object-src 'none'",
  "script-src 'self'",
  "style-src 'self' 'unsafe-inline'",
  "worker-src 'self' blob:",
  ...(cspReportUri ? [`report-uri ${cspReportUri}`] : []),
].join("; ");

const securityHeaders = [
  {
    key: "Content-Security-Policy-Report-Only",
    value: contentSecurityPolicy,
  },
  {
    key: "Cross-Origin-Opener-Policy",
    value: "same-origin-allow-popups",
  },
  {
    key: "Cross-Origin-Resource-Policy",
    value: "same-origin",
  },
  {
    key: "Origin-Agent-Cluster",
    value: "?1",
  },
  {
    key: "Permissions-Policy",
    value:
      "browsing-topics=(), camera=(), geolocation=(), microphone=(), payment=(self), publickey-credentials-get=(self), usb=()",
  },
  {
    key: "X-Content-Type-Options",
    value: "nosniff",
  },
  {
    key: "X-DNS-Prefetch-Control",
    value: "off",
  },
  {
    key: "X-Frame-Options",
    value: "DENY",
  },
  ...(process.env.IPXEASE_ENABLE_HSTS === "true"
    ? [
        {
          key: "Strict-Transport-Security",
          value: "max-age=31536000; includeSubDomains",
        },
      ]
    : []),
];

const publicReferrerPolicyHeader = {
  key: "Referrer-Policy",
  value: "strict-origin-when-cross-origin",
};

const sensitiveReferrerPolicyHeader = {
  key: "Referrer-Policy",
  value: "no-referrer",
};

// API responses and user-specific browser surfaces must not have a stricter
// route-local policy replaced by the ordinary public-page default.
const sensitiveReferrerRouteSources = Object.freeze([
  "/api/:path*",
  "/account/:path*",
  "/checkout/:path*",
  "/forgot-password/:path*",
  "/login/:path*",
  "/oauth/:path*",
  "/passkey/:path*",
  "/recovery-code/:path*",
  "/register/:path*",
  "/reset-password/:path*",
  "/support/contact/:path*",
  "/two-factor/:path*",
  "/verify-email/:path*",
]);

/** @type {import('next').NextConfig} */
const nextConfig = {
  images: {
    contentDispositionType: "attachment",
    contentSecurityPolicy: "default-src 'self'; script-src 'none'; sandbox;",
    dangerouslyAllowSVG: false,
    formats: ["image/avif", "image/webp"],
    minimumCacheTTL: 60,
    remotePatterns: [],
  },
  pageExtensions: ["js", "jsx", "md", "mdx", "ts", "tsx"],
  poweredByHeader: false,
  productionBrowserSourceMaps: false,
  reactStrictMode: true,
  async headers() {
    return [
      {
        source: "/:path*",
        headers: [...securityHeaders, publicReferrerPolicyHeader],
      },
      ...sensitiveReferrerRouteSources.map((source) => ({
        source,
        headers: [sensitiveReferrerPolicyHeader],
      })),
    ];
  },
};

export default withBundleAnalyzer(withMDX(nextConfig));

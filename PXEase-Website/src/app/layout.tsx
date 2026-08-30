import type { Metadata, Viewport } from "next";
import type { ReactNode } from "react";

import { SiteHeader } from "@/components/site/SiteHeader";
import { env } from "@/env";

import "./globals.css";

export const metadata: Metadata = {
  ...(env.NEXT_PUBLIC_SITE_URL
    ? {
        metadataBase: new URL(env.NEXT_PUBLIC_SITE_URL),
      }
    : {}),
  description: "IPXEase is a native macOS network-boot control room.",
  icons: {
    apple: [
      {
        sizes: "180x180",
        type: "image/png",
        url: "/brand/icons/apple-touch-icon-180.png",
      },
    ],
    icon: [
      { type: "image/svg+xml", url: "/brand/icons/favicon.svg" },
      { sizes: "16x16", type: "image/png", url: "/brand/icons/favicon-16.png" },
      { sizes: "32x32", type: "image/png", url: "/brand/icons/favicon-32.png" },
      { sizes: "48x48", type: "image/png", url: "/brand/icons/favicon-48.png" },
    ],
  },
  title: {
    default: "IPXEase",
    template: "%s — IPXEase",
  },
};

export const viewport: Viewport = {
  colorScheme: "light dark",
  themeColor: [
    { color: "#ffffff", media: "(prefers-color-scheme: light)" },
    { color: "#080b12", media: "(prefers-color-scheme: dark)" },
  ],
  width: "device-width",
};

export default function RootLayout({ children }: Readonly<{ children: ReactNode }>) {
  return (
    <html lang="en-GB">
      <body>
        <a className="skip-link" href="#main-content">
          Skip to content
        </a>
        <SiteHeader />
        {children}
      </body>
    </html>
  );
}

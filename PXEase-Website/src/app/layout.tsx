import type { Metadata, Viewport } from "next";
import type { ReactNode } from "react";

import { env } from "@/env";

import "./globals.css";

export const metadata: Metadata = {
  ...(env.NEXT_PUBLIC_SITE_URL
    ? {
        metadataBase: new URL(env.NEXT_PUBLIC_SITE_URL),
      }
    : {}),
  description: "IPXEase is a native macOS network-boot control room.",
  title: {
    default: "IPXEase",
    template: "%s — IPXEase",
  },
};

export const viewport: Viewport = {
  colorScheme: "dark",
  themeColor: "#080b0f",
  width: "device-width",
};

export default function RootLayout({ children }: Readonly<{ children: ReactNode }>) {
  return (
    <html lang="en-GB">
      <body>
        <a className="skip-link" href="#main-content">
          Skip to content
        </a>
        {children}
      </body>
    </html>
  );
}

import type { Metadata } from "next";
import { notFound } from "next/navigation";

import { ComponentCatalogue } from "@/components/ui/catalogue/ComponentCatalogue";

export const dynamic = "force-dynamic";

export function generateMetadata(): Metadata {
  const robots = {
    follow: false,
    index: false,
  };

  return process.env.NODE_ENV === "production"
    ? { robots }
    : { robots, title: "Component catalogue" };
}

export default function ComponentCataloguePage() {
  if (process.env.NODE_ENV === "production") {
    notFound();
  }

  return <ComponentCatalogue />;
}

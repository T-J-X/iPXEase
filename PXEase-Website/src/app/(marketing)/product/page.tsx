import { productRouteDocument } from "@/components/marketing/product-workflow/content-seams";
import { ProductExperience } from "@/components/marketing/product-workflow/product-experience";
import { StructuredData } from "@/components/marketing/product-workflow/structured-data";

export const metadata = productRouteDocument.metadata;

export default function ProductPage() {
  return (
    <>
      <StructuredData values={productRouteDocument.structuredData} />
      <ProductExperience content={productRouteDocument.content} />
    </>
  );
}

import { productRouteDocument } from "@/components/marketing/product-workflow/content-seams";
import { ProductExperience } from "@/components/marketing/product-workflow/product-experience";
import { RouteLoading } from "@/components/marketing/product-workflow/route-loading";

export default function ProductLoading() {
  return (
    <RouteLoading routeLabel="product">
      <ProductExperience content={productRouteDocument.content} />
    </RouteLoading>
  );
}

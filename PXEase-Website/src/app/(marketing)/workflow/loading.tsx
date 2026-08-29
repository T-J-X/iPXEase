import { RouteLoading } from "@/components/marketing/product-workflow/route-loading";
import { workflowRouteDocument } from "@/components/marketing/product-workflow/content-seams";
import { WorkflowExperience } from "@/components/marketing/product-workflow/workflow-experience";

export default function WorkflowLoading() {
  return (
    <RouteLoading routeLabel="workflow">
      <WorkflowExperience content={workflowRouteDocument.content} />
    </RouteLoading>
  );
}

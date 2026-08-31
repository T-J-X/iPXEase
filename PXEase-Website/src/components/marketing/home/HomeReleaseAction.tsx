import { LinkButton } from "@/components/ui/LinkButton";

import type { HomeAction } from "./home-page-model";

interface HomeReleaseActionProps {
  readonly action: HomeAction;
}

export function HomeReleaseAction({ action }: HomeReleaseActionProps) {
  if (action.disabled || !action.href) {
    return (
      <LinkButton appearance="primary" disabled>
        {action.label}
      </LinkButton>
    );
  }

  return (
    <LinkButton appearance="primary" href={action.href}>
      {action.label}
    </LinkButton>
  );
}

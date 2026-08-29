import { PrimaryLinkButton } from "@/components/ui/LinkButton";

import styles from "./auth-forms.module.css";

type AuthRouteStateProps = {
  actionHref: string;
  actionLabel: string;
  detail: string;
  title: string;
};

export function AuthRouteState({
  actionHref,
  actionLabel,
  detail,
  title,
}: AuthRouteStateProps) {
  return (
    <section className={styles.formStack} aria-labelledby="route-state-title">
      <div className={styles.notice}>
        <h2 className={styles.sectionTitle} id="route-state-title">
          {title}
        </h2>
        <p>{detail}</p>
      </div>
      <PrimaryLinkButton href={actionHref}>{actionLabel}</PrimaryLinkButton>
    </section>
  );
}

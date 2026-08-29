import { AuthShell } from "@/components/auth/AuthShell";

import styles from "@/components/auth/auth-forms.module.css";

export default function AuthLoading() {
  return (
    <AuthShell
      eyebrow="ACCOUNT / SECURE ROUTE"
      introduction="The secure account route is being prepared."
      title="One moment"
    >
      <p className={styles.notice} aria-live="polite">
        Loading account access…
      </p>
    </AuthShell>
  );
}

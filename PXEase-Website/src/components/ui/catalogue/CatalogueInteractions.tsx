"use client";

import { useRef, useState } from "react";

import { PrimaryButton, QuietButton, SecondaryButton } from "../Button";
import { Dialog } from "../Dialog";
import { FreshAuthGate } from "../FreshAuthGate";
import { MaskedSecret } from "../MaskedSecret";
import { SensitiveActionDialog } from "../SensitiveActionDialog";
import { Stack } from "../Stack";
import styles from "./catalogue.module.css";

const syntheticSecret = "ipxe_test_7X4M-19AQ-2KPL-88BZ";

export function CatalogueInteractions() {
  const [dialogOpen, setDialogOpen] = useState(false);
  const [confirmationOpen, setConfirmationOpen] = useState(false);
  const [secretRevealed, setSecretRevealed] = useState(false);
  const dialogTriggerRef = useRef<HTMLButtonElement>(null);
  const confirmationTriggerRef = useRef<HTMLButtonElement>(null);

  return (
    <div className={styles.interactiveGroup}>
      <Stack gap="control">
        <p className={styles.sampleLabel}>MaskedSecret · live composition</p>
        {secretRevealed ? (
          <MaskedSecret
            helpText="Synthetic catalogue value. Production values must only enter the revealed state after fresh authentication."
            label="Recovery licence"
            maskedValue="•••• •••• •••• 88BZ"
            onMask={() => setSecretRevealed(false)}
            state="revealed"
            value={syntheticSecret}
          />
        ) : (
          <MaskedSecret
            helpText="The full value is absent from the masked component props and rendered output."
            label="Recovery licence"
            maskedValue="•••• •••• •••• 88BZ"
            onReveal={() => setSecretRevealed(true)}
            state="masked"
          />
        )}
      </Stack>

      <Stack gap="control">
        <p className={styles.sampleLabel}>MaskedSecret · pending and error</p>
        <MaskedSecret
          helpText="The protected value has not entered this render state."
          label="Download token"
          maskedValue="•••• •••• ••••"
          state="pending"
        />
        <MaskedSecret
          error="The fresh-authentication window expired. No protected value was returned."
          helpText="Retry starts a new authentication step; it does not reuse the failed response."
          label="Download token"
          maskedValue="•••• •••• ••••"
          onRetry={() => undefined}
          state="error"
        />
      </Stack>

      <Stack gap="control">
        <p className={styles.sampleLabel}>FreshAuthGate · all states</p>
        <FreshAuthGate state="fresh">
          <p className={styles.dialogCopy}>
            Protected content is mounted only while the authentication freshness
            contract is satisfied.
          </p>
        </FreshAuthGate>
        <FreshAuthGate
          action={<PrimaryButton>Confirm identity</PrimaryButton>}
          state="required"
        />
        <FreshAuthGate state="pending" />
        <FreshAuthGate
          action={<QuietButton>Try again</QuietButton>}
          state="error"
        />
      </Stack>

      <Stack gap="control">
        <p className={styles.sampleLabel}>
          Native dialog and focus restoration
        </p>
        <SecondaryButton
          onClick={() => setDialogOpen(true)}
          ref={dialogTriggerRef}
        >
          Open account notice
        </SecondaryButton>
        <Dialog
          actions={
            <PrimaryButton onClick={() => setDialogOpen(false)}>
              Acknowledge
            </PrimaryButton>
          }
          description="The native dialog supplies modality, Escape handling, and focus containment."
          onOpenChange={setDialogOpen}
          open={dialogOpen}
          returnFocusRef={dialogTriggerRef}
          title="Session boundary changed"
        >
          <p className={styles.dialogCopy}>
            Sign-in state changed in another tab. Recheck protected operations
            before continuing.
          </p>
        </Dialog>
      </Stack>

      <Stack gap="control">
        <p className={styles.sampleLabel}>Sensitive confirmation shell</p>
        <SecondaryButton
          onClick={() => setConfirmationOpen(true)}
          ref={confirmationTriggerRef}
        >
          Review destructive action
        </SecondaryButton>
        <SensitiveActionDialog
          confirmLabel="Remove this licence"
          consequences={[
            {
              content:
                "The selected device will lose access after its next licence check.",
              id: "device-access",
            },
            {
              content:
                "This confirmation does not delete invoices or audit evidence.",
              id: "retained-records",
            },
          ]}
          description="This shell provides presentation and safe focus order; the caller owns policy and mutation."
          onConfirm={() => setConfirmationOpen(false)}
          onOpenChange={setConfirmationOpen}
          open={confirmationOpen}
          returnFocusRef={confirmationTriggerRef}
          title="Remove the licence assignment?"
        />
      </Stack>
    </div>
  );
}

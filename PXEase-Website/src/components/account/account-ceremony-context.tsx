"use client";

import { createContext, useCallback, useContext, useMemo, useState } from "react";
import type { ReactNode } from "react";

import type { RecoveryCodesRevealHandoffDto } from "@/features/auth/public/recovery-codes.client";

type RecoveryCodesCeremonyStatus =
  | Readonly<{ state: "clear" }>
  | Readonly<{
      state: "pending" | "outcome_unknown";
      requestId: string;
      handoff: RecoveryCodesRevealHandoffDto;
    }>;

interface AccountCeremonyContextValue {
  readonly recoveryCodes: RecoveryCodesCeremonyStatus;
  readonly beginRecoveryCodesReveal: (
    requestId: string,
    handoff: RecoveryCodesRevealHandoffDto,
  ) => void;
  readonly clearRecoveryCodesReveal: () => void;
  readonly markRecoveryCodesOutcomeUnknown: (
    requestId?: string,
    handoff?: RecoveryCodesRevealHandoffDto,
  ) => void;
}

const CLEAR_RECOVERY_CODES_STATUS = Object.freeze({ state: "clear" as const });

const AccountCeremonyContext = createContext<AccountCeremonyContextValue>({
  beginRecoveryCodesReveal: () => undefined,
  clearRecoveryCodesReveal: () => undefined,
  markRecoveryCodesOutcomeUnknown: () => undefined,
  recoveryCodes: CLEAR_RECOVERY_CODES_STATUS,
});

export function AccountCeremonyProvider({ children }: Readonly<{ children: ReactNode }>) {
  const [recoveryCodes, setRecoveryCodes] = useState<RecoveryCodesCeremonyStatus>(
    CLEAR_RECOVERY_CODES_STATUS,
  );

  const beginRecoveryCodesReveal = useCallback(
    (requestId: string, handoff: RecoveryCodesRevealHandoffDto) => {
      setRecoveryCodes({ handoff, requestId, state: "pending" });
    },
    [],
  );

  const clearRecoveryCodesReveal = useCallback(() => {
    setRecoveryCodes(CLEAR_RECOVERY_CODES_STATUS);
  }, []);

  const markRecoveryCodesOutcomeUnknown = useCallback(
    (requestId?: string, handoff?: RecoveryCodesRevealHandoffDto) => {
      setRecoveryCodes((current) => {
        const reference = requestId ?? (current.state === "clear" ? undefined : current.requestId);
        const retainedHandoff =
          handoff ?? (current.state === "clear" ? undefined : current.handoff);
        return reference === undefined || retainedHandoff === undefined
          ? current
          : { handoff: retainedHandoff, requestId: reference, state: "outcome_unknown" };
      });
    },
    [],
  );

  const value = useMemo<AccountCeremonyContextValue>(
    () => ({
      beginRecoveryCodesReveal,
      clearRecoveryCodesReveal,
      markRecoveryCodesOutcomeUnknown,
      recoveryCodes,
    }),
    [
      beginRecoveryCodesReveal,
      clearRecoveryCodesReveal,
      markRecoveryCodesOutcomeUnknown,
      recoveryCodes,
    ],
  );

  return (
    <AccountCeremonyContext.Provider value={value}>{children}</AccountCeremonyContext.Provider>
  );
}

export function useAccountCeremony() {
  return useContext(AccountCeremonyContext);
}

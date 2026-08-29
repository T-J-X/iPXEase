"use client";

import { createContext, useCallback, useContext, useMemo, useState } from "react";
import type { ReactNode } from "react";

type RecoveryCodesCeremonyStatus =
  | Readonly<{ state: "clear" }>
  | Readonly<{ state: "pending" | "outcome_unknown"; requestId: string }>;

interface AccountCeremonyContextValue {
  readonly recoveryCodes: RecoveryCodesCeremonyStatus;
  readonly beginRecoveryCodesReveal: (requestId: string) => void;
  readonly clearRecoveryCodesReveal: () => void;
  readonly markRecoveryCodesOutcomeUnknown: (requestId?: string) => void;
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

  const beginRecoveryCodesReveal = useCallback((requestId: string) => {
    setRecoveryCodes({ requestId, state: "pending" });
  }, []);

  const clearRecoveryCodesReveal = useCallback(() => {
    setRecoveryCodes(CLEAR_RECOVERY_CODES_STATUS);
  }, []);

  const markRecoveryCodesOutcomeUnknown = useCallback((requestId?: string) => {
    setRecoveryCodes((current) => {
      const reference = requestId ?? (current.state === "clear" ? undefined : current.requestId);
      return reference === undefined ? current : { requestId: reference, state: "outcome_unknown" };
    });
  }, []);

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

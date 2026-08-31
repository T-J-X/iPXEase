import {
  isExactHandoff,
  type RecoveryCodesRevealHandoffDto,
} from "@/features/auth/public/recovery-codes.client";

import { readAuthSuccessData } from "./auth-result-data";

export function readTotpRecoveryHandoff(value: unknown): RecoveryCodesRevealHandoffDto | undefined {
  const data = readAuthSuccessData(value);
  return data?.purpose === "totp_enrolment" && isExactHandoff(data) ? data : undefined;
}

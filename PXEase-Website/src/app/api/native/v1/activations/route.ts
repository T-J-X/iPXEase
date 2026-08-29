import { disabledNativeLicensingResponse } from "@/features/licensing/server/native-licensing-disabled";

export const dynamic = "force-dynamic";

export function POST(): Response {
  return disabledNativeLicensingResponse();
}

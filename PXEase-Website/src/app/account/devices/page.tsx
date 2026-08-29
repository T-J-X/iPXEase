import type { Metadata } from "next";

import { AccountAccessStateView } from "@/components/account/access-state";
import { AccountDevices } from "@/components/account/devices-view";
import { deactivateAccountDeviceAction } from "@/components/account/server/licensing-actions";
import { toDevicesPageModel } from "@/components/account/server/licensing-presentation";
import { getMaskedLicenceSummary } from "@/features/licensing/public/get-masked-licence-summary";
import { listLicenceDevices } from "@/features/licensing/public/list-licence-devices";

export const metadata: Metadata = {
  title: "Devices · Account",
};

export default async function AccountDevicesPage() {
  const [summary, devices] = await Promise.all([
    getMaskedLicenceSummary(),
    listLicenceDevices(),
  ]);
  const result = toDevicesPageModel(summary, devices, "/account/devices");

  if (result.state === "access") {
    return <AccountAccessStateView state={result.access} />;
  }

  return (
    <AccountDevices
      deactivateDeviceAction={deactivateAccountDeviceAction}
      model={result.model}
    />
  );
}

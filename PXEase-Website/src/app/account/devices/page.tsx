import type { Metadata } from "next";

import { AccountAccessStateView } from "@/components/account/access-state";
import { AccountDevices } from "@/components/account/devices-view";
import {
  readLicenceDevices,
  readMaskedLicenceSummary,
} from "@/components/account/server/dependency-reads";
import { deactivateAccountDeviceAction } from "@/components/account/server/licensing-actions";
import { toDevicesPageModel } from "@/components/account/server/licensing-presentation";

export const metadata: Metadata = {
  title: "Devices · Account",
};

export default async function AccountDevicesPage() {
  const [summary, devices] = await Promise.all([readMaskedLicenceSummary(), readLicenceDevices()]);
  const result = toDevicesPageModel(summary, devices, "/account/devices");

  if (result.state === "access") {
    return <AccountAccessStateView state={result.access} />;
  }

  return (
    <AccountDevices deactivateDeviceAction={deactivateAccountDeviceAction} model={result.model} />
  );
}

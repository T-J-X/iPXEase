import styles from "./account.module.css";
import { AccountActionForm } from "./account-action-form";
import {
  AccountDefinitionList,
  AccountNotice,
  AccountPageHeader,
  AccountSection,
  AccountStatus,
  SafeProblemNotice,
} from "./account-frame";
import { formatAccountDateTime } from "./presentation";
import type {
  AccountFormAction,
  DevicesViewModel,
  DeviceViewModel,
} from "./types";

export interface AccountDevicesProps {
  readonly model: DevicesViewModel;
  readonly deactivateDeviceAction: AccountFormAction;
}

export function AccountDevices({
  model,
  deactivateDeviceAction,
}: AccountDevicesProps) {
  return (
    <>
      <AccountPageHeader
        eyebrow="Activation records"
        title="Devices"
        description="Review customer-labelled activation records without exposing raw serial numbers, MAC addresses or hardware fingerprints."
      />

      {model.problem ? <SafeProblemNotice problem={model.problem} /> : null}

      {model.availability !== "ready" ? (
        <AccountNotice title="Device changes are paused" role="alert">
          <p>
            Live activation authority is unavailable. Existing records may be
            shown for context, but no deactivation will be submitted.
          </p>
        </AccountNotice>
      ) : null}

      <AccountSection title="Activation use">
        <div className={styles.surface}>
          <AccountDefinitionList
            items={[
              { label: "Active devices", value: model.activeCount },
              { label: "Activation limit", value: model.activationLimit },
              {
                label: "Remaining",
                value: Math.max(model.activationLimit - model.activeCount, 0),
              },
            ]}
          />
          <p className={styles.muted}>
            The licensing authority resolves concurrent activation-limit races;
            this page does not infer or reserve a slot in the browser.
          </p>
        </div>
      </AccountSection>

      <AccountSection
        title="Authorised devices"
        description="Last seen is the latest projected validation time, not live tracking."
      >
        {model.devices.length === 0 ? (
          <AccountNotice title="No device activations">
            <p>
              The trial does not start until the first successful activation.
            </p>
          </AccountNotice>
        ) : (
          <ul className={styles.recordList}>
            {model.devices.map((device) => (
              <DeviceRecord
                deactivateDeviceAction={deactivateDeviceAction}
                device={device}
                key={device.id}
                mutationsAvailable={model.availability === "ready"}
              />
            ))}
          </ul>
        )}
      </AccountSection>
    </>
  );
}

function DeviceRecord({
  deactivateDeviceAction,
  device,
  mutationsAvailable,
}: {
  readonly deactivateDeviceAction: AccountFormAction;
  readonly device: DeviceViewModel;
  readonly mutationsAvailable: boolean;
}) {
  return (
    <li className={styles.record}>
      <div className={styles.recordHeader}>
        <h3 className={styles.recordTitle}>{device.label}</h3>
        <DeviceStatus state={device.state} />
      </div>

      <AccountDefinitionList
        items={[
          {
            label: "Platform",
            value: `${device.platform} · ${device.architecture}`,
          },
          {
            label: "Activated",
            value: formatAccountDateTime(device.activatedAt),
          },
          {
            label: "Last seen",
            value: formatAccountDateTime(device.lastSeenAt),
          },
          {
            label: "This device",
            value:
              device.isCurrentDevice === null
                ? "Not available"
                : device.isCurrentDevice
                  ? "Yes"
                  : "No",
          },
        ]}
      />

      {device.canDeactivate &&
      device.state === "active" &&
      mutationsAvailable ? (
        <details>
          <summary className={styles.summary}>Review deactivation</summary>
          <div className={styles.detailsBody}>
            <AccountNotice title={`Deactivate ${device.label}?`}>
              <p>
                IPXEase on this device may lose access. Fresh authentication is
                required, MFA must be complete, and the server rechecks
                ownership before changing the activation.
              </p>
            </AccountNotice>
            <AccountActionForm
              action={deactivateDeviceAction}
              pendingLabel="Deactivating…"
              returnPath="/account/devices"
              submitLabel={`Deactivate ${device.label}`}
              successMessage={`${device.label} was deactivated.`}
              variant="danger"
            >
              {/* ASVS 8.2.2: opaque input selects a record; it never grants access. */}
              <input name="deviceId" type="hidden" value={device.id} />
              <input
                name="requestKey"
                type="hidden"
                value={device.requestKey}
              />
            </AccountActionForm>
          </div>
        </details>
      ) : null}
    </li>
  );
}

function DeviceStatus({ state }: { readonly state: DeviceViewModel["state"] }) {
  const presentation = {
    active: [
      "Active",
      "positive",
      "This activation currently counts towards the limit.",
    ],
    deactivating: [
      "Deactivation pending",
      "warning",
      "The licensing authority is still reconciling this deactivation.",
    ],
    deactivated: [
      "Deactivated",
      "neutral",
      "This record no longer counts as an active device.",
    ],
    blocked: [
      "Blocked",
      "danger",
      "This activation cannot currently validate the licence.",
    ],
    unknown: [
      "State unavailable",
      "warning",
      "The activation state could not be confirmed.",
    ],
  } as const;
  const [label, tone, summary] = presentation[state];

  return (
    <AccountStatus label={label} tone={tone}>
      <span className={styles.visuallyHidden}>{summary}</span>
    </AccountStatus>
  );
}

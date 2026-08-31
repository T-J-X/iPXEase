/** Compile-only W17 consequence preview double. Never imported by production code. */
export interface OrganisationMemberLicensingImpact {
  readonly revision: string;
  readonly assignedLicences: number;
  readonly assignedDevices: number;
  readonly consequence: "release_assignments_and_queue_device_deactivations";
}

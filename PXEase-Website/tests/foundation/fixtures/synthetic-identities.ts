/*
 * integration-seam: W05 owns the canonical DTOs under @/contracts/*.
 * These transport-neutral identities are synthetic test-only placeholders and
 * must be replaced with, or proven assignable to, W05 contracts at C1.
 */

export const syntheticUsers = {
  ada: {
    id: "00000000-0000-7000-8000-000000000001",
    email: "ada@customer.test.invalid",
    displayName: "Ada Synthetic",
  },
  grace: {
    id: "00000000-0000-7000-8000-000000000002",
    email: "grace@unrelated.test.invalid",
    displayName: "Grace Synthetic",
  },
} as const;

export const syntheticOrganisations = {
  topologyWorks: {
    id: "00000000-0000-7000-8000-000000000101",
    name: "Topology Works (Synthetic)",
  },
  packetLab: {
    id: "00000000-0000-7000-8000-000000000102",
    name: "Packet Lab (Synthetic)",
  },
} as const;

export const syntheticLicenceProjection = {
  id: "00000000-0000-7000-8000-000000000201",
  ownerUserId: syntheticUsers.ada.id,
  ownerOrganisationId: null,
  status: "active",
  maskedKey: "IPXEASE-••••-••••-7K4M",
  activationLimit: 3,
} as const;

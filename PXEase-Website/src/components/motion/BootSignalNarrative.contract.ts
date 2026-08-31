export const BOOT_SIGNAL_STAGE_IDS = ["discover", "prepare", "publish", "observe"] as const;

export type BootSignalStageId = (typeof BOOT_SIGNAL_STAGE_IDS)[number];
